import AppKit
import PathbarCore

@MainActor
enum Opener {
    static func appName(_ bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return url.deletingPathExtension().lastPathComponent
    }

    /// Returns why it could not, or nil.
    static func run(_ command: Command, folder: String) -> String? {
        switch command.target {
        case .warp:
            guard let link = WarpLink.newTab(path: folder), NSWorkspace.shared.urlForApplication(toOpen: link) != nil else {
                return "Warp is not installed."
            }
            NSWorkspace.shared.open(link)
        case .app(let bundleID):
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return "That editor is not installed."
            }
            NSWorkspace.shared.open(
                [URL(filePath: folder, directoryHint: .isDirectory)], withApplicationAt: app,
                configuration: NSWorkspace.OpenConfiguration())
        }
        return nil
    }
}
