import Foundation

/// The ways a path is shown and copied.
public enum PathForms {
    /// `~/...` for anything inside the home folder.
    public static func display(_ path: String, home: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// Single quoted, safe to paste in any POSIX shell.
    public static func shellQuoted(_ path: String) -> String {
        // One by one: a quote with an accent on it is another letter to Swift, but still a quote to the shell.
        var quoted = String.UnicodeScalarView("'".unicodeScalars)
        for scalar in path.unicodeScalars { if scalar == "'" { quoted.append(contentsOf: "'\\''".unicodeScalars) } else { quoted.append(scalar) } }
        quoted.append("'")
        return String(quoted)
    }

    /// Relative to the nearest folder with `.git`; nil when there is none.
    public static func projectRelative(_ path: String, hasGit: (String) -> Bool) -> String? {
        var root: String? = path
        while let candidate = root {
            if hasGit(candidate) {
                if candidate == path { return "." }
                return String(path.dropFirst(candidate == "/" ? 1 : candidate.count + 1))
            }
            root = parent(candidate)
        }
        return nil
    }

    /// The whole path, or the one from the project; outside a project, from home.
    public static func copied(_ path: String, fromProject: Bool, home: String, hasGit: (String) -> Bool) -> String {
        fromProject ? projectRelative(path, hasGit: hasGit) ?? display(path, home: home) : path
    }

    public static func parent(_ path: String) -> String? {
        guard path != "/" else { return nil }
        return (path as NSString).deletingLastPathComponent
    }
}
