/// A word typed in the bar that acts on the folder the window shows.
public struct Command: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case warp
        case app(bundleID: String)
    }

    public var word: String
    public var title: String
    public var detail: String
    public var target: Target

    public init(word: String, title: String, detail: String, target: Target) {
        self.word = word
        self.title = title
        self.detail = detail
        self.target = target
    }
}

/// The editors Pathbar knows a short word for, and the command list built from the chosen ones.
public enum Editors {
    public static let known: [(bundleID: String, word: String)] = [
        ("com.microsoft.VSCode", "code"),
        ("dev.zed.Zed", "zed"),
        ("com.todesktop.230313mzl4w4u92", "cursor"),
        ("com.apple.dt.Xcode", "xcode"),
        ("com.sublimetext.4", "subl"),
    ]

    public static let warp = Command(word: "warp", title: "Open Warp here", detail: "Open Warp in this folder", target: .warp)

    /// `warp` first, then one command per chosen editor that is installed. The first editor is always `code`.
    /// `name` returns the app's name, or nil when it is not installed.
    public static func commands(_ chosen: [String], name: (String) -> String?) -> [Command] {
        var result = [warp]
        for bundleID in chosen {
            guard let app = name(bundleID) else { continue }
            var word = result.count == 1
                ? "code"
                : known.first { $0.bundleID == bundleID }?.word ?? app.lowercased().filter { !$0.isWhitespace }
            if result.contains(where: { $0.word == word }) { word = app.lowercased().filter { !$0.isWhitespace } }
            guard !result.contains(where: { $0.word == word }) else { continue }
            result.append(Command(word: word, title: "Open in \(app)", detail: "Open this folder in \(app)", target: .app(bundleID: bundleID)))
        }
        return result
    }
}
