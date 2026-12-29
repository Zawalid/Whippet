import AppKit
import WhippetCore

/// Everything about the clipboard. The checks put their own in its place, so they never touch the real one.
///
/// macOS shows an alert when an app reads what was copied without the person asking. So `count`, `types`, `files` and
/// `isLink` only ask what kind of thing is there, and the rest is for after a key, a click or a choice.
@MainActor
struct Clipboard {
    /// Goes up whenever something else is copied.
    var count: () -> Int = { NSPasteboard.general.changeCount }
    /// The kinds there are, in the order the app that copied gave them.
    var types: () -> [String] = { (NSPasteboard.general.pasteboardItems ?? []).flatMap { $0.types.map(\.rawValue) } }
    /// How many files were copied, in Finder or here.
    var files: () -> Int = { NSPasteboard.general.pasteboardItems?.count { $0.types.contains(.fileURL) } ?? 0 }
    /// Whether the text is probably a web link, as far as macOS tells without showing it.
    var isLink: () async -> Bool = {
        (try? await NSPasteboard.general.detectedPatterns(for: [\.probableWebURL]))?.contains(\.probableWebURL) == true
    }

    var paths: () -> [String] = {
        let found = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (found ?? []).compactMap { ($0 as? NSURL)?.filePathURL?.path(percentEncoded: false) }.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
    }
    var picture: (_ type: String) -> Data? = { type in NSPasteboard.general.data(forType: NSPasteboard.PasteboardType(type)) }
    var text: () -> String? = { NSPasteboard.general.string(forType: .string) }

    var write: (Outside.Copied) -> Void = { copied in
        NSPasteboard.general.clearContents()
        switch copied {
        case .text(let text):
            NSPasteboard.general.setString(text, forType: .string)
            NSPasteboard.general.setData(Data(), forType: NSPasteboard.PasteboardType(Pasted.ours))
        case .items(let paths): NSPasteboard.general.writeObjects(paths.map { URL(filePath: $0) as NSURL })
        case .item(let path): NSPasteboard.general.writeObjects([URL(filePath: path) as NSURL])
        }
    }
}
