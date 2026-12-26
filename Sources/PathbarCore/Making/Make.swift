import Foundation

/// A new file made from others. The originals always stay as they are.
public enum Make: Hashable, Sendable {
    public enum Smaller: CaseIterable, Sendable {
        /// Small enough to send, and large enough to read.
        case message
        case half, megabyte
    }

    public enum Format: CaseIterable, Sendable {
        case jpeg, png, heic, pdf

        /// What a file with this name already is.
        public init?(_ name: String) {
            switch (name as NSString).pathExtension.lowercased() {
            case "jpg", "jpeg": self = .jpeg
            case "png": self = .png
            case "heic", "heif": self = .heic
            case "pdf": self = .pdf
            default: return nil
            }
        }

        public var word: String {
            switch self {
            case .jpeg: "JPEG"
            case .png: "PNG"
            case .heic: "HEIC"
            case .pdf: "PDF"
            }
        }

        var ending: String { self == .jpeg ? "jpg" : word.lowercased() }
    }

    /// What its progress counts.
    public enum Unit: Sendable { case bytes, pictures }

    case smaller(Smaller), convert(Format)
    case join, zip, unzip

    public var unit: Unit {
        switch self {
        case .smaller, .convert: .pictures
        case .join, .zip, .unzip: .bytes
        }
    }

    /// On the page with the others of its sort.
    public func title(count: Int) -> String {
        switch self {
        case .smaller(.message): "For a message"
        case .smaller(.half): "Half the size"
        case .smaller(.megabyte): count > 1 ? "Each under 1 MB" : "Under 1 MB"
        case .convert(.pdf): count > 1 ? "One PDF" : "PDF"
        case .convert(let format): format.word
        case .join: "Join PDFs"
        case .zip: "Zip"
        case .unzip: "Unzip"
        }
    }

    /// Among all the other actions, where it is found by typing.
    public func fullTitle(count: Int) -> String {
        switch self {
        case .smaller(.message): "Make smaller for a message"
        case .smaller(.half): "Make half the size"
        case .smaller(.megabyte): count > 1 ? "Make smaller, each under 1 MB" : "Make smaller, under 1 MB"
        case .convert(.pdf): count > 1 ? "Convert to one PDF" : "Convert to PDF"
        case .convert(let format): "Convert to \(format.word)"
        case .join, .zip, .unzip: title(count: count)
        }
    }

    /// While it is being made. `name` is the file, or how many there are.
    public func doing(_ name: String) -> String {
        switch self {
        case .smaller: "Making \(name) smaller"
        case .convert(let format): "Converting \(name) to \(format.word)"
        case .join: "Joining \(name)"
        case .zip: "Zipping \(name)"
        case .unzip: "Unzipping \(name)"
        }
    }

    // MARK: What suits which files

    /// By the names alone: nothing is read to open the list. `canZip` is false for places such as the whole disk.
    static func actions(for rows: [LauncherRow], canZip: Bool) -> [ItemAction] {
        guard !rows.isEmpty, rows.allSatisfy({ $0.exists && !$0.isCommand }) else { return [] }
        var list: [ItemAction] = []
        // Many files have few endings, and what an ending means has to be looked up.
        let names = rows.contains(where: \.isFolder) ? [] : Array(Dictionary(rows.map { (($0.name as NSString).pathExtension.lowercased(), $0.name) }) { first, _ in first }.values)
        if !names.isEmpty, names.allSatisfy({ PreviewKind.of($0) == .picture }) {
            // One that moves would stand still.
            if !names.contains(where: { ($0 as NSString).pathExtension.lowercased() == "gif" }) { list.append(.smaller) }
            list.append(.convert)
        }
        if rows.count > 1, !names.isEmpty, names.allSatisfy({ Format($0) == .pdf }) { list.append(.join) }
        if !rows.contains(where: \.isFolder), rows.allSatisfy({ Archive.isArchive($0.name) }) { list.append(.make(.unzip)) } else if canZip { list.append(.make(.zip)) }
        return list
    }

    /// The kinds there are, without the one all of them already are.
    public static func formats(for names: [String]) -> [Make] {
        Format.allCases.filter { format in !names.allSatisfy { Format($0) == format } }.map(Make.convert)
    }

    public static let sizes = Smaller.allCases.map(Make.smaller)
}

extension LauncherRow {
    var isCommand: Bool { if case .command = kind { true } else { false } }
}
