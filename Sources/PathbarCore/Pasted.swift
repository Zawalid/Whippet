import FileIndex
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A new file out of what was copied. What there is to offer is told from the kinds on the clipboard alone, since
/// macOS shows an alert when an app reads what is there without the person asking.
public enum Pasted {
    /// The most that is written.
    public static let limit = 200_000_000

    public enum Kind: Equatable, Sendable {
        case files, picture, text, link

        /// What the button and the lists call it. Nil for files, which are copied as they are.
        public var title: String? {
            switch self {
            case .files: nil
            case .picture: "Paste picture as a file"
            case .text: "Paste text as a file"
            case .link: "Paste the link as a file"
            }
        }
    }

    public struct Offer: Equatable, Sendable {
        public var kind: Kind
        /// There is text too, which Command-V goes on putting in the field.
        public var hasWords: Bool
        /// Pathbar copied it itself, such as a path, which is hardly ever meant to become a file.
        public var isOurs: Bool

        public init(_ kind: Kind, hasWords: Bool, isOurs: Bool = false) { (self.kind, self.hasWords, self.isOurs) = (kind, hasWords, isOurs) }
    }

    /// What Pathbar puts beside the text it copies.
    public static let ours = "com.zawalid.pathbar.copied"
    /// What a password manager puts beside a password.
    private static let marks: Set = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
    private static let words: Set = ["public.utf8-plain-text", "public.utf16-external-plain-text", "public.utf16-plain-text"]
    private static let rich: Set = ["public.rtf", "com.apple.flat-rtfd", "com.apple.rtfd"]
    /// Kept as they are.
    private static let pictures = ["public.png": "png", "public.jpeg": "jpg", "public.heic": "heic", "com.compuserve.gif": "gif", "com.adobe.pdf": "pdf"]
    private static let tiff = "public.tiff"

    public static func isPrivate(_ types: [String]) -> Bool { types.contains(where: marks.contains) }

    /// The one of the copied kinds a picture is read as: the first there is, and TIFF only when there is no other.
    public static func pictureType(_ types: [String]) -> String? {
        types.first { pictures[$0] != nil } ?? types.first { $0 == tiff }
    }

    /// `types` are in the order the app that copied gave them. `isLink` is macOS saying the text is probably a web link.
    public static func offer(_ types: [String], isLink: Bool) -> Offer? {
        let hasWords = types.contains(where: words.contains)
        if types.contains("public.file-url") { return Offer(.files, hasWords: hasWords) }
        if isPrivate(types) { return nil }
        // Words from a writing app or a table come with a picture of themselves, and are still words.
        if pictureType(types) != nil, !(hasWords && types.contains(where: rich.contains)) { return Offer(.picture, hasWords: hasWords) }
        guard hasWords else { return nil }
        return Offer(isLink || types.contains("public.url") ? .link : .text, hasWords: true, isOurs: types.contains(ours))
    }

    // MARK: What is made

    public enum Copied: Sendable {
        case picture(Data, type: String)
        case text(String)
    }

    public struct File: Equatable, Sendable {
        public var data: Data
        public var stem: String
        public var ending: String
    }

    public enum Failure: Error, Equatable, Sendable {
        case empty, onlySpaces, tooLarge, unreadable
        case disk(FileWork.Problem)

        public var words: String {
            switch self {
            case .empty: "What was copied is empty. Nothing was made."
            case .onlySpaces: "What was copied is only spaces. Nothing was made."
            case .tooLarge: "What was copied is over 200 MB. Nothing was made."
            case .unreadable: "What was copied could not be read."
            case .disk(.notAllowed): "This folder cannot be written to. Nothing was made."
            case .disk(.full): "The disk is full. Nothing was made."
            case .disk(.gone), .disk(.folderGone): "This folder is no longer there."
            case .disk(.stopped): "Stopped. Nothing was made."
            case .disk(let problem): problem.words("The new file")
            }
        }
    }

    /// The bytes of the file and its name, before any number. Large ones take a while, so never on the main thread.
    public static func file(_ copied: Copied, at date: Date, timeZone: TimeZone = .current, limit: Int = Pasted.limit) throws(Failure) -> File {
        switch copied {
        case .picture(let data, let type):
            if data.isEmpty { throw .empty }
            if data.count > limit { throw .tooLarge }
            let stem = "Picture " + stamp(date, timeZone)
            if let ending = pictures[type] { return File(data: data, stem: stem, ending: ending) }
            guard type == tiff, let png = png(data) else { throw .unreadable }
            return File(data: png, stem: stem, ending: "png")
        case .text(let text):
            if text.isEmpty { throw .empty }
            if text.utf8.count > limit { throw .tooLarge }
            if text.allSatisfy(\.isWhitespace) { throw .onlySpaces }
            let other = "Text " + stamp(date, timeZone)
            if let link = link(text), let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0) {
                var host = link.host() ?? ""
                if host.hasPrefix("www.") { host.removeFirst(4) }
                let last = link.pathComponents.count > 1 ? link.lastPathComponent : ""
                return File(data: data, stem: name(host + " " + last) ?? other, ending: "webloc")
            }
            let data = Data(text.utf8)
            let isData = isJSON(text, data)
            let start = text.prefix(4000)
            // In data the marks around the words are no part of a name.
            let line = isData ? start.split { !$0.isLetter && !$0.isNumber }.prefix(20).joined(separator: " ")
                : start.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }.map(String.init) ?? ""
            return File(data: data, stem: name(line) ?? other, ending: isData ? "json" : "txt")
        }
    }

    /// A web address and nothing else, but for spaces around it.
    static func link(_ text: String) -> URL? {
        guard text.utf8.count < 20_000 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed, encodingInvalidCharacters: true),
            ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false
        else { return nil }
        return url
    }

    /// A whole object or list, and valid.
    private static func isJSON(_ text: String, _ data: Data) -> Bool {
        guard let first = text.first(where: { !$0.isWhitespace }), first == "{" || first == "[" else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    /// The first words, fit for a file name and about 40 letters at most. Nil when nothing of a name is left.
    static func name(_ text: String) -> String? {
        var clean = String.UnicodeScalarView()
        for scalar in text.prefix(400).unicodeScalars {
            switch scalar {
            case "/", ":", "\\", "\t", "\n", "\r": clean.append(" ")
            // Marks that turn the direction of writing around could make an ending read as another.
            case "\u{202A}"..."\u{202E}", "\u{2066}"..."\u{2069}": continue
            default: if scalar.properties.generalCategory != .control { clean.append(scalar) }
            }
        }
        var name = String(clean).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        name = String(name.drop { $0 == "." || $0 == " " })
        if name.count > 40 {
            let cut = name.prefix(41)
            // Between two words, unless that leaves next to nothing.
            if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= 15 { name = String(cut[..<space]) } else { name = String(cut.prefix(40)) }
        }
        // A letter with many marks on it takes many bytes, and the disk counts those.
        while name.utf8.count > 180 { name.removeLast() }
        while let last = name.last, " .,;-".contains(last) { name.removeLast() }
        let says = name.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) || $0.properties.isEmojiPresentation }
        return says ? name : nil
    }

    private static func stamp(_ date: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d at %02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Nothing is lost on the way from TIFF to PNG, and the latter is far smaller.
    private static func png(_ tiff: Data) -> Data? {
        let out = NSMutableData()
        guard let source = CGImageSourceCreateWithData(tiff as CFData, nil), CGImageSourceGetCount(source) > 0,
            let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }

    // MARK: Writing

    public struct Made: Sendable {
        public var file: FileWork.Made
        public var bytes: Int64
    }

    /// Under a hidden name until it is whole, then the first free one. Never on the main thread.
    public static func make(
        _ copied: Copied, in folder: String, at date: Date, progress: @Sendable (Int64, Int64) -> Void = { _, _ in }, isStopped: @Sendable () -> Bool = { false }
    ) throws(Failure) -> Made {
        let file = try file(copied, at: date)
        let held = FileWork.held(in: folder)
        do throws(FileWork.Problem) {
            let out = try FileWork.create(held)
            var reason: Int32 = 0
            var done = 0
            file.data.withUnsafeBytes { bytes in
                while done < bytes.count, reason == 0, !isStopped() {
                    let count = min(bytes.count - done, 4 << 20)
                    reason = FileWork.write(UnsafeRawBufferPointer(rebasing: bytes[done..<done + count]), to: out)
                    done += count
                    progress(Int64(done), Int64(bytes.count))
                }
            }
            // Some disks only say now that they are full.
            if Darwin.close(out) != 0, reason == 0 { reason = errno }
            if reason != 0 { throw FileWork.problem(reason, held) }
            if isStopped() { throw .stopped }
            let made = try FileWork.keep(held, in: folder, as: file.stem, ending: file.ending)
            return Made(file: made, bytes: Int64(file.data.count))
        } catch {
            unlink(held)
            throw .disk(error)
        }
    }
}
