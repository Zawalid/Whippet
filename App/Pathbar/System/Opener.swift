import AppKit
import PathbarCore

struct OpenError: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

@MainActor
enum Opener {
    static func appName(_ bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return url.deletingPathExtension().lastPathComponent
    }

    static func open(_ path: String, with app: URL? = nil) async throws {
        let url = URL(filePath: path)
        if let app {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func run(_ command: Command, path: String, isFolder: Bool) async throws {
        switch command.target {
        case .warp:
            let folder = isFolder ? path : PathForms.parent(path) ?? "/"
            guard let link = WarpLink.newTab(path: folder), NSWorkspace.shared.urlForApplication(toOpen: link) != nil else {
                throw OpenError("Warp is not installed.")
            }
            NSWorkspace.shared.open(link)
        case .app(let bundleID):
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                throw OpenError("That app is not installed.")
            }
            try await open(path, with: app)
        }
    }
}
