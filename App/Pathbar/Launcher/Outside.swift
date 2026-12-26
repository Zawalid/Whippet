import AppKit
import PathbarCore

/// Everything the launcher does to the world outside its panel.
@MainActor
struct Outside {
    enum Copied { case text(String), item(String) }

    var open: (_ path: String, _ app: URL?) async throws -> Void = { path, app in try await Opener.open(path, with: app) }
    var run: (_ command: Command, _ path: String, _ isFolder: Bool) async throws -> Void = { command, path, isFolder in
        try await Opener.run(command, path: path, isFolder: isFolder)
    }
    var showInFinder: (_ path: String, _ isFolder: Bool, _ finder: FinderContext?) async throws -> Void = { path, isFolder, finder in
        let url = URL(filePath: path)
        switch (finder, isFolder) {
        case (let finder?, true): try await FinderBridge.go(to: path, windowID: finder.windowID)
        case (let finder?, false): try await FinderBridge.reveal(path, windowID: finder.windowID)
        case (nil, true): try await Opener.open(path)
        case (nil, false): NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
    var copy: (Copied) -> Void = { copied in
        NSPasteboard.general.clearContents()
        switch copied {
        case .text(let text): NSPasteboard.general.setString(text, forType: .string)
        case .item(let path): NSPasteboard.general.writeObjects([URL(filePath: path) as NSURL])
        }
    }
    /// Never on the main thread.
    var make: @Sendable (_ path: String, _ template: NewFile.Template?) throws(NewFile.Failure) -> Void = { path, template throws(NewFile.Failure) in
        try NewFile.make(path, from: template)
    }
    /// Makes a file with a free name and returns its path. Never on the main thread.
    var makeUntitled: @Sendable (_ folder: String, _ ending: String, _ template: NewFile.Template?) throws(NewFile.Failure) -> String = {
        folder, ending, template throws(NewFile.Failure) in try NewFile.makeUntitled(in: folder, ending: ending, from: template)
    }
    /// Selects an item in the Finder window that shows it.
    var select: (_ path: String) -> Void = { path in NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)]) }
    var openAll: (_ paths: [String], _ bundleID: String) async throws -> Void = { paths, bundleID in try await Opener.open(paths, bundleID: bundleID) }
    var trash: (_ path: String) async throws -> Void = { path in
        try await Task.detached { try FileManager.default.trashItem(at: URL(filePath: path), resultingItemURL: nil) }.value
    }
}
