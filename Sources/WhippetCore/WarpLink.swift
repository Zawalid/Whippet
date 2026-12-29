import Foundation

public enum WarpLink {
    public static let bundleID = "dev.warp.Warp-Stable"

    /// Warp's documented link for a new tab in a folder.
    public static func newTab(path: String) -> URL? {
        // Only unreserved characters and slashes stay, so `&`, `#`, `+` and `?` in names survive.
        var allowed = CharacterSet(charactersIn: "-._~/")
        allowed.formUnion(CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"))
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "warp://action/new_tab?path=" + encoded)
    }

    /// A Warp tab config, which opens a folder and runs a command there; Warp's links cannot do that themselves.
    /// Nil when Warp would read part of the folder's path as a blank to fill in.
    public static func tab(folder: String, command: String, title: String) -> String? {
        if folder.contains("{{") { return nil }
        return """
            name = \(quoted(title))

            [[panes]]
            id = "main"
            type = "terminal"
            directory = \(quoted(folder))
            commands = [\(quoted(command))]

            """
    }

    public static func openTab(named name: String) -> URL? { URL(string: "warp://tab_config/" + name) }

    /// A TOML string.
    private static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"", "\\": result += "\\" + String(scalar)
            case _ where scalar.value < 0x20 || scalar.value == 0x7F: result += String(format: "\\u%04X", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
