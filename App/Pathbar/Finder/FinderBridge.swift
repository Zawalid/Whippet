import AppKit
import PathbarCore

struct FinderContext: Equatable {
    /// Nil when there is no Finder window, so the Desktop is in front.
    var windowID: Int?
    /// Nil when the window does not show a folder (Recents, search results, AirDrop).
    var folder: String?
    var selection: String?
    /// The window's frame in AppKit screen coordinates.
    var frame: CGRect?
}

enum FinderError: Error {
    case notAllowed
    case failed(String)
}

@MainActor
struct FinderBridge {
    func context() throws -> FinderContext {
        let screen = FinderWindows.onScreen()
        let result = try run(FinderScript.read(candidates: screen.candidates))
        let id = Int(result.atIndex(1)?.int32Value ?? 0)
        let path = trimmed(result.atIndex(2)?.stringValue ?? "")
        var isDirectory: ObjCBool = false
        // Trash is not a place to open things in or copy from.
        let folder = !path.isEmpty && !Completion.isTrash(path, home: NSHomeDirectory()) && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            ? path : nil
        var selected: [String] = []
        if let list = result.atIndex(3), list.numberOfItems > 0 {
            selected = (1...list.numberOfItems).compactMap { list.atIndex($0)?.stringValue }
        }
        var frame = id == 0 ? nil : screen.frames[id]
        if let found = frame, let top = NSScreen.screens.first?.frame.maxY {
            frame = CGRect(x: found.minX, y: top - found.maxY, width: found.width, height: found.height)
        }
        return FinderContext(
            windowID: id == 0 ? nil : id, folder: folder,
            selection: folder.flatMap { actingSelection(selected, folder: $0) }, frame: frame)
    }

    @discardableResult
    func go(to folder: String, windowID: Int?, activate: Bool = true) throws -> Int {
        Int(try run(FinderScript.go(windowID: windowID, path: folder, activate: activate)).int32Value)
    }

    func reveal(_ path: String, windowID: Int?) throws {
        _ = try run(FinderScript.reveal(windowID: windowID, path: path))
    }

    private func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private func run(_ source: String) throws -> NSAppleEventDescriptor {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { throw FinderError.failed("Finder did not answer.") }
        let result = script.executeAndReturnError(&error)
        if let error {
            if error[NSAppleScript.errorNumber] as? Int == -1743 { throw FinderError.notAllowed }
            throw FinderError.failed(error[NSAppleScript.errorMessage] as? String ?? "Finder did not answer.")
        }
        return result
    }
}
