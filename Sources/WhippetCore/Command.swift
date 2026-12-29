import Foundation

/// A word typed inside a folder that acts on that folder.
public struct Command: Equatable, Sendable {
    public enum Target: Codable, Equatable, Sendable {
        case warp
        case app(bundleID: String)
        /// A command line, run in Warp.
        case shell(String)
    }

    public var word: String
    public var title: String
    public var target: Target

    public init(word: String, title: String, target: Target) {
        (self.word, self.title, self.target) = (word, title, target)
    }
}

/// A command as the owner wrote it in settings, finished or not.
public struct SavedCommand: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var word: String
    public var target: Command.Target

    public init(word: String, target: Command.Target) {
        (self.word, self.target) = (word, target)
    }
}

/// `name` returns an app's name, or nil when it is not installed.
public enum CommandList {
    public static let warp = Command(word: "warp", title: "Open in Warp", target: .warp)

    /// Editors with a short word of their own.
    public static let editors: [(bundleID: String, word: String)] = [
        ("com.microsoft.VSCode", "code"),
        ("dev.zed.Zed", "zed"),
        ("com.todesktop.230313mzl4w4u92", "cursor"),
        ("com.apple.dt.Xcode", "xcode"),
        ("com.sublimetext.4", "subl"),
    ]

    /// The list to begin with: `warp`, the editors chosen earlier with the first as `code`, and `claude`.
    public static func first(editors chosen: [String], name: (String) -> String?) -> [SavedCommand] {
        var list = [SavedCommand(word: warp.word, target: .warp)]
        for bundleID in chosen {
            guard let app = name(bundleID) else { continue }
            let word = list.count == 1 ? "code" : self.word(for: bundleID, named: app, in: list)
            list.append(SavedCommand(word: word, target: .app(bundleID: bundleID)))
        }
        if !list.contains(where: { $0.word == "claude" }) { list.append(SavedCommand(word: "claude", target: .shell("claude"))) }
        return list
    }

    /// A free word for an app: its usual one, or its name without spaces.
    public static func word(for bundleID: String, named app: String, in list: [SavedCommand]) -> String {
        let own = app.lowercased().filter { !$0.isWhitespace && $0 != "/" }
        let usual = editors.first { $0.bundleID == bundleID }?.word ?? own
        let taken = Set(list.map { clean($0.word) })
        return !taken.contains(usual) ? usual : !taken.contains(own) ? own : (2...).lazy.map { own + String($0) }.first { !taken.contains($0) }!
    }

    /// The ones that can be offered, in the owner's order.
    public static func commands(_ saved: [SavedCommand], name: (String) -> String?) -> [Command] {
        saved.filter { problem(with: $0, in: saved, name: name) == nil }.map { command in
            Command(word: command.word.trimmingCharacters(in: .whitespaces), title: title(of: command, name: name), target: command.target)
        }
    }

    public static func title(of command: SavedCommand, name: (String) -> String?) -> String {
        let word = command.word.trimmingCharacters(in: .whitespaces)
        return switch command.target {
        case .warp: warp.title
        case .app(let bundleID): "Open in \(name(bundleID) ?? word)"
        case .shell(let line): "Run \(line.count <= 24 ? line : word) in Warp"
        }
    }

    /// Why a command is not offered, for settings.
    public static func problem(with command: SavedCommand, in list: [SavedCommand], name: (String) -> String?) -> String? {
        let word = clean(command.word)
        if word.isEmpty { return "Give it a word." }
        if word.contains(where: { $0.isWhitespace || $0 == "/" }) || word.hasPrefix("~") || word.hasPrefix(".") {
            return "Use one word, without a slash, and not starting with ~ or a dot."
        }
        if word == NewFile.word { return "The word new makes files." }
        if let first = list.first(where: { clean($0.word) == word }), first.id != command.id { return "\(word) is already used above." }
        switch command.target {
        case .warp: return nil
        case .app(let bundleID): return name(bundleID) == nil ? "This app is not installed." : nil
        case .shell(let line):
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return "Type what to run." }
            return line.contains("{{") ? "Warp asks what to put where {{ is. Run a script that has this line instead." : nil
        }
    }

    private static func clean(_ word: String) -> String { word.trimmingCharacters(in: .whitespaces).lowercased() }
}
