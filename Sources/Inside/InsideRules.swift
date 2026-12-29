import Foundation
import WhippetCore

/// What is left out when looking inside files everywhere. In its own folder all of it can still be searched.
public struct InsideRules: Sendable {
    public let home: String
    /// Where macOS saves screenshots.
    public let screenshots: String?
    /// Folders that the projects themselves leave out of Git.
    public var ignored: Set<String> = []

    public init(home: String, screenshots: String? = nil) { (self.home, self.screenshots) = (home, screenshots) }

    public func kind(_ path: String) -> InsideKind? { InsideKind(path, isScreenshot: isScreenshot(path)) }

    /// A picture in their folder. On the desktop there are others too, and macOS says which ones it took.
    private func isScreenshot(_ path: String) -> Bool {
        guard let screenshots, path.hasPrefix(screenshots + "/"), !path.dropFirst(screenshots.count + 1).contains("/") else { return false }
        return screenshots != home + "/Desktop" || getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    private static let others: Set<String> = ["vendor", "venv", "__pycache__", "site-packages", "bower_components", "third_party", "Carthage", "OrbStack", "miniconda3", "anaconda3"]

    /// Folders with what other people wrote, by name alone.
    public static func isOthers(_ folder: String, home: String) -> Bool {
        let name = folder[(folder.lastIndex(of: "/").map(folder.index(after:)) ?? folder.startIndex)...]
        return others.contains(String(name)) || folder == home + "/go/pkg"
    }

    /// A second folder of a project whose files are searched already.
    static func isSecondCopy(_ folder: String) -> Bool {
        var info = stat()
        guard lstat(folder + "/.git", &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return false }
        return TextFile.whole(folder + "/.git", limit: 4096)?.contains("/worktrees/") == true
    }

    /// A private key can be in any text.
    static func holdsKey(_ text: String) -> Bool { text.contains("PRIVATE KEY-----") || text.contains("PRIVATE KEY BLOCK-----") }

    /// Whether it lies in a folder that is left out, or is one.
    public func leavesOut(_ path: String) -> Bool {
        var folder = path
        while folder.count > home.count {
            if omits(folder) { return true }
            folder = PathForms.parent(folder) ?? "/"
        }
        return false
    }

    /// For a folder alone, not for what it is in.
    public func omits(_ folder: String) -> Bool { Self.isOthers(folder, home: home) || ignored.contains(folder) || Self.isSecondCopy(folder) }

    /// Files that commonly hold passwords or keys are never written down anywhere else.
    public static func isSecret(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        let ending = (name as NSString).pathExtension
        // In the source of a program these are only words.
        let isData = InsideKind.plain.contains(ending) || InsideKind.packed.contains(ending) || ["json", "jsonc", "yml", "yaml", "toml", "xml", "ini", "conf", "cfg", "plist"].contains(ending)
        guard isData else { return false }
        let plain = String(name.map { $0 == "-" || $0 == "_" || $0 == "." ? " " : $0 })
        return ["password", "passwort", "mot de passe", "mots de passe", "passcode", "secret", "credential", "recovery code", "recovery key", "private key", "service account", "id rsa", "id ed25519", "api key", "seed phrase",
            // What password managers save.
            "bitwarden", "lastpass", "1password", "keepass", "dashlane", "keychain", "nordpass", "proton pass", "protonpass", "enpass", "roboform"]
            .contains { plain.contains($0) } || name.hasPrefix("env.") || path.split(separator: "/").dropLast().contains { vaults.contains($0.lowercased()) }
    }

    private static let vaults: Set<String> = ["passwords", "password", "passwörter", "mots de passe", "secrets", "credentials", "private keys", "recovery codes"]
}
