import FileIndex
import UniformTypeIdentifiers

/// How a file is shown beside the list, by its name alone.
public enum PreviewKind: Equatable, Sendable {
    case picture, pdf
    /// To be read as text, and shown by its icon when it turns out not to be.
    case text
    case quickLook, icon
    /// What is in it is listed.
    case archive

    public static func of(_ name: String) -> PreviewKind {
        if Archive.isArchive(name) { return .archive }
        if IndexRules.isPackage(name) {
            // Some documents are folders, such as those of Pages and Keynote.
            let ending = (name as NSString).pathExtension.lowercased()
            return ["rtfd", "pages", "key", "numbers"].contains(ending) ? .quickLook : .icon
        }
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension.lowercased()), !type.isDynamic else { return .text }
        func isOne(of types: [UTType]) -> Bool { types.contains { type.conforms(to: $0) } }
        if type.conforms(to: .pdf) { return .pdf }
        if isOne(of: [.svg, .rtf, .rtfd, .flatRTFD]) { return .quickLook }
        if type.conforms(to: .image) { return .picture }
        if isOne(of: [.text, .sourceCode, .script, .json, .propertyList]) { return .text }
        // A TypeScript file has the ending of a kind of video.
        if ["ts", "mts"].contains((name as NSString).pathExtension.lowercased()) { return .text }
        if isOne(of: [.audiovisualContent, .font, .presentation, .spreadsheet, .compositeContent, .threeDContent, .emailMessage, .contact, .epub]) { return .quickLook }
        if isOne(of: [.archive, .diskImage, .executable, .application, .bundle]) { return .icon }
        return .text
    }

    /// What kind of file it is, in words.
    public static func words(_ name: String) -> String {
        let ending = (name as NSString).pathExtension.lowercased()
        if ["ts", "mts", "tsx"].contains(ending) { return "TypeScript source" }
        guard !ending.isEmpty else { return "File" }
        guard let type = UTType(filenameExtension: ending), !type.isDynamic, let words = type.localizedDescription, !words.isEmpty else { return ending.uppercased() + " file" }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
