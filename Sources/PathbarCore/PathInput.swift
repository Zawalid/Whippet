import Foundation

public enum ParsedInput: Equatable, Sendable {
    case empty
    /// Absolute and standardised.
    case path(String)
    case command(Command)
    /// Text to match against child folders.
    case query(String)
}

/// Decides what the text in the bar means.
public enum PathInput {
    public static func parse(_ raw: String, folder: String?, home: String, commands: [Command]) -> ParsedInput {
        let text = clean(raw)
        if text.isEmpty { return .empty }
        if let command = commands.first(where: { $0.word.caseInsensitiveCompare(text) == .orderedSame }) {
            return .command(command)
        }
        guard isPath(text) else { return .query(text) }
        guard let absolute = absolute(text, folder: folder, home: home) else { return .query(text) }
        return .path(absolute)
    }

    public static func isPath(_ text: String) -> Bool {
        text.hasPrefix("~") || text.contains("/") || text == "." || text == ".."
    }

    /// Accepts what people paste: a trailing newline, surrounding quotes, shell escapes and file URLs.
    public static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, let first = text.first, first == "'" || first == "\"", text.last == first {
            text = String(text.dropFirst().dropLast())
            if first == "'" { text = text.replacingOccurrences(of: "'\\''", with: "'") }
        } else if text.contains("\\ ") {
            var unescaped = ""
            var escaped = false
            for character in text {
                if !escaped, character == "\\" {
                    escaped = true
                    continue
                }
                unescaped.append(character)
                escaped = false
            }
            text = unescaped
        }
        if text.lowercased().hasPrefix("file://"), let url = URL(string: text), url.isFileURL {
            text = url.path(percentEncoded: false)
        }
        return text
    }

    /// Nil when a relative path has no folder to start from.
    public static func absolute(_ text: String, folder: String?, home: String) -> String? {
        var path = text
        if path == "~" || path.hasPrefix("~/") {
            path = home + path.dropFirst()
        } else if !path.hasPrefix("/") {
            guard let folder else { return nil }
            path = folder + "/" + path
        }
        return standardise(path)
    }

    /// Removes `.`, `..` and doubled or trailing slashes without touching the file system.
    static func standardise(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }
}
