import FileIndex
import Foundation

/// The start of a text file, ready to be shown.
public struct TextFile: Equatable, Sendable {
    public var text: String
    /// How many lines `text` has.
    public var lines: Int
    /// There is more in the file.
    public var isCut: Bool
    /// Lines too long to be laid out quickly were shortened.
    public var isShortened: Bool

    static let lineLimit = 5000

    init(text: String, lines: Int, isCut: Bool, isShortened: Bool) { (self.text, self.lines, self.isCut, self.isShortened) = (text, lines, isCut, isShortened) }

    /// Nil when it cannot be read or is not text. Never downloads a file kept in the cloud.
    public static func read(_ path: String, limit: Int = 2 << 20) -> TextFile? {
        guard var data = bytes(path, limit + 1) else { return nil }
        let isCut = data.count > limit
        if isCut { data.removeLast(data.count - limit) }
        return TextFile(data, isCut: isCut)
    }

    /// Nil when it is not text.
    public init?(_ data: Data, isCut: Bool) {
        guard let text = Self.decode(data, isCut: isCut) else { return nil }
        let (short, isShortened) = Self.shortened(text)
        let breaks = short.utf8.count { $0 == 0x0A }
        self.init(text: short, lines: short.isEmpty ? 0 : breaks + (short.utf8.last == 0x0A ? 0 : 1), isCut: isCut, isShortened: isShortened)
    }

    /// All of a text file as it is. Nil when it is longer than `limit` bytes.
    public static func whole(_ path: String, limit: Int) -> String? {
        guard let data = bytes(path, limit + 1), data.count <= limit else { return nil }
        return decode(data, isCut: false)
    }

    /// All of it, as it is. Nil when it is not text.
    public static func string(_ data: Data) -> String? { decode(data, isCut: false) }

    private static func bytes(_ path: String, _ count: Int) -> Data? {
        withDownloads(allowed: false) {
            // A pipe would wait for someone to write to it.
            let file = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
            guard file >= 0 else { return nil }
            defer { Darwin.close(file) }
            var info = stat()
            guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            var data = Data(count: min(count, Int(max(info.st_size, 0)) + 1))
            var done = 0
            let isRead = data.withUnsafeMutableBytes { buffer in
                while done < buffer.count {
                    let got = Darwin.read(file, buffer.baseAddress! + done, buffer.count - done)
                    if got < 0, errno == EINTR { continue }
                    if got < 0 { return false }
                    if got == 0 { break }
                    done += got
                }
                return true
            }
            return isRead ? data.prefix(done) : nil
        }
    }

    private static func decode(_ data: Data, isCut: Bool) -> String? {
        func from(_ skipped: Int, _ encoding: String.Encoding) -> String? {
            var rest = data.dropFirst(skipped)
            if !rest.count.isMultiple(of: 2) { rest.removeLast() }
            return String(data: Data(rest), encoding: encoding)
        }
        let start = Array(data.prefix(3))
        if start.starts(with: [0xFF, 0xFE]) { return from(2, .utf16LittleEndian) }
        if start.starts(with: [0xFE, 0xFF]) { return from(2, .utf16BigEndian) }
        var body = start == [0xEF, 0xBB, 0xBF] ? Data(data.dropFirst(3)) : Data(data)
        let sample = body.prefix(64 * 1024)
        if sample.contains(0) { return nil }
        let odd = sample.count { $0 < 0x20 && !(0x09...0x0D).contains($0) && $0 != 0x1B || $0 == 0x7F }
        if odd * 20 > sample.count { return nil }
        if isCut { trimLastLetter(&body) }
        return String(data: body, encoding: .utf8) ?? String(data: body, encoding: .windowsCP1252) ?? String(data: body, encoding: .isoLatin1)
    }

    /// Leaves out a letter whose bytes were cut in two.
    private static func trimLastLetter(_ body: inout Data) {
        let tail = Array(body.suffix(4))
        guard let lead = tail.lastIndex(where: { $0 & 0xC0 != 0x80 }) else { return }
        let wanted = switch tail[lead] {
        case 0xC0...0xDF: 2
        case 0xE0...0xEF: 3
        case 0xF0...0xF7: 4
        default: 1
        }
        if tail.count - lead < wanted { body.removeLast(tail.count - lead) }
    }

    private static func shortened(_ text: String) -> (String, Bool) {
        var (longest, current) = (0, 0)
        for byte in text.utf8 {
            current = byte == 0x0A ? 0 : current + 1
            longest = max(longest, current)
        }
        guard longest > lineLimit else { return (text, false) }
        var isShortened = false
        let lines = text.utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map { line -> Substring in
            let line = Substring(line)
            guard line.utf8.count > lineLimit, let end = line.index(line.startIndex, offsetBy: lineLimit, limitedBy: line.endIndex), end < line.endIndex else { return line }
            isShortened = true
            return line[..<end] + "\u{2026}"
        }
        return (lines.joined(separator: "\n"), isShortened)
    }
}
