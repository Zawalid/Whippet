import AppKit
import Compression
import FileIndex
import PDFKit
import WhippetCore
import Vision

/// What a file says, as text. Never on the main thread, and never downloads anything.
public enum FileText {
    /// Between the pages of a PDF.
    static let page: Character = "\u{0C}"

    /// Leaves out the rest of a long document once `isOver`.
    public static func read(_ path: String, isOver: () -> Bool = { false }) -> String? {
        let ending = (path as NSString).pathExtension.lowercased()
        if InsideKind.packed.contains(ending) { return withDownloads(allowed: false) { packed(path, ending, isOver) } }
        if InsideKind.pictures.contains(ending) { return withDownloads(allowed: false) { picture(path) } }
        return TextFile.whole(path, limit: InsideKind.largest)
    }

    private static func packed(_ path: String, _ ending: String, _ isOver: () -> Bool) -> String? {
        // Longer ones are data, or would take minutes.
        guard let size = ItemFacts.read(path)?.size, size > 0, size < 200 << 20 else { return nil }
        let text: String? = autoreleasepool {
            switch ending {
            case "pdf":
                guard let document = PDFDocument(url: URL(filePath: path)), !document.isLocked else { return nil }
                var pages: [String] = []
                while pages.count < min(document.pageCount, 3000), !isOver() { autoreleasepool { pages.append(document.page(at: pages.count)?.string ?? "") } }
                return pages.joined(separator: "\n\(page)")
            case "docx": return OfficeText.read(path, isOver: isOver, parts: { $0 == "word/document.xml" || $0.hasPrefix("word/footnotes") || $0.hasPrefix("word/header") || $0.hasPrefix("word/footer") })
            case "pptx": return OfficeText.read(path, isOver: isOver, parts: { $0.hasPrefix("ppt/slides/slide") || $0.hasPrefix("ppt/notesSlides/notesSlide") })
            case "xlsx": return OfficeText.read(path, isOver: isOver, parts: { $0 == "xl/sharedStrings.xml" || $0.hasPrefix("xl/worksheets/sheet") })
            case "odt": return OfficeText.read(path, isOver: isOver, parts: { $0 == "content.xml" })
            default: return (try? NSAttributedString(url: URL(filePath: path), options: [.documentType: ending == "doc" ? NSAttributedString.DocumentType.docFormat : .rtf], documentAttributes: nil))?.string
            }
        }
        guard let text, text.utf8.count < 20 << 20, text.contains(where: { !$0.isWhitespace }) else { return nil }
        return text
    }

    // MARK: Pictures

    /// The text in a picture, read by macOS on this Mac, line by line.
    private static func picture(_ path: String) -> String? {
        let text = lines(in: path).map(\.string).joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    /// Where a picture says it: from the lower left, each side from 0 to 1.
    public static func places(of query: InsideQuery, inPicture path: String) -> [CGRect] {
        PictureWords(path).places(of: query)
    }

    fileprivate static func lines(in path: String) -> [VNRecognizedText] {
        autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(url: URL(filePath: path)).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first }
        }
    }
}

/// The text of Word, Excel, PowerPoint and OpenDocument files: XML packed as a ZIP file.
enum OfficeText {
    private static let mostUnpacked = 24 << 20

    static func read(_ path: String, isOver: () -> Bool = { false }, parts: (String) -> Bool) -> String? {
        guard let data = try? Data(contentsOf: URL(filePath: path), options: (ItemFacts.read(path)?.size ?? 0) > 20 << 20 ? .mappedIfSafe : []) else { return nil }
        let found = entries(data).filter { parts($0.name) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !found.isEmpty else { return nil }
        var text = ""
        for entry in found where !isOver() {
            guard text.utf8.count < mostUnpacked, let xml = unpack(entry, data) else { continue }
            let reader = Reader()
            let parser = XMLParser(data: xml)
            parser.shouldResolveExternalEntities = false
            parser.delegate = reader
            parser.parse()
            text += reader.text + "\n"
        }
        return text
    }

    struct Entry {
        var name: String
        var method: Int
        var packed: Int
        var size: Int
        var start: Int
    }

    private static func number(_ data: Data, _ at: Int, _ bytes: Int) -> Int? {
        guard at >= 0, at + bytes <= data.count else { return nil }
        return (0..<bytes).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) }
    }

    /// From the list at the end of the file.
    static func entries(_ data: Data) -> [Entry] {
        var end = data.count - 22
        while end >= max(0, data.count - 66_000), number(data, end, 4) != 0x0605_4B50 { end -= 1 }
        guard end >= 0, number(data, end, 4) == 0x0605_4B50, let count = number(data, end + 10, 2), var at = number(data, end + 16, 4) else { return [] }
        var entries: [Entry] = []
        for _ in 0..<count {
            guard number(data, at, 4) == 0x0201_4B50, let method = number(data, at + 10, 2), let packed = number(data, at + 20, 4), let size = number(data, at + 24, 4),
                let name = number(data, at + 28, 2), let extra = number(data, at + 30, 2), let note = number(data, at + 32, 2), let start = number(data, at + 42, 4),
                at + 46 + name <= data.count else { break }
            let first = data.startIndex + at + 46
            entries.append(Entry(name: String(decoding: data[first..<first + name], as: UTF8.self), method: method, packed: packed, size: size, start: start))
            at += 46 + name + extra + note
        }
        return entries
    }

    static func unpack(_ entry: Entry, _ data: Data) -> Data? {
        guard number(data, entry.start, 4) == 0x0403_4B50, let name = number(data, entry.start + 26, 2), let extra = number(data, entry.start + 28, 2) else { return nil }
        let first = entry.start + 30 + name + extra
        guard entry.size > 0, entry.size <= mostUnpacked, entry.packed > 0, first + entry.packed <= data.count else { return nil }
        let packed = data[(data.startIndex + first)..<(data.startIndex + first + entry.packed)]
        if entry.method == 0 { return Data(packed) }
        guard entry.method == 8 else { return nil }
        var result = Data(count: entry.size)
        let got = result.withUnsafeMutableBytes { to in
            packed.withUnsafeBytes { from in
                compression_decode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, entry.size, from.bindMemory(to: UInt8.self).baseAddress!, entry.packed, nil, COMPRESSION_ZLIB)
            }
        }
        return got > 0 ? result.prefix(got) : nil
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var text = ""
        private var isText = 0

        private func name(_ element: String) -> Substring { element.split(separator: ":").last ?? "" }
        /// Everything in a paragraph is text in OpenDocument; the others have an element of its own for it.
        private func holdsText(_ element: String) -> Bool { ["text:p", "text:h"].contains(element) || ["t", "v"].contains(name(element)) }
        /// A number in a sheet that stands for a text kept elsewhere.
        private var isReference = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name(element) == "c" { isReference = attributes["t"] == "s" }
            if holdsText(element), !(name(element) == "v" && isReference) { isText += 1 }
            if name(element) == "tab" || element == "text:s" { text += " " }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            if holdsText(element) { isText = max(isText - 1, 0) }
            switch name(element) {
            case "p", "h", "si", "row", "br": text += "\n"
            case "c", "tc": text += " "
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if isText > 0 { text += string } }
    }
}

/// The words read in a picture, kept so that looking for others in it takes no time.
public final class PictureWords: @unchecked Sendable {
    /// Only read once it is made.
    private let lines: [VNRecognizedText]

    /// Takes a tenth of a second or more. Never on the main thread.
    public init(_ path: String) { lines = withDownloads(allowed: false) { FileText.lines(in: path) } }

    /// From the lower left, each side from 0 to 1.
    public func places(of query: InsideQuery) -> [CGRect] {
        lines.flatMap { line in
            query.places(in: line.string).compactMap { place in Range(place, in: line.string).flatMap { try? line.boundingBox(for: $0)?.boundingBox } }
        }
    }
}
