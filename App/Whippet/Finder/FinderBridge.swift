import AppKit
import WhippetCore

struct FinderContext: Equatable, Sendable {
    /// Nil when there is no Finder window, so the Desktop is in front.
    var windowID: Int?
    /// Nil when the window does not show a folder (Recents, search results, AirDrop).
    var folder: String?
    var selection: String?
}

enum FinderError: Error {
    case notAllowed
    case failed(String)
}

/// Talks to Finder on its own queue, because an answer can take a while and typing must never wait for it.
enum FinderBridge {
    private static let queue = DispatchQueue(label: "com.zawalid.whippet.finder", qos: .userInteractive)

    @MainActor static var isInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }

    static func context() async throws -> FinderContext {
        try await onQueue {
            let result = try run(FinderScript.read(candidates: FinderWindows.onScreen()))
            let id = Int(result.atIndex(1)?.int32Value ?? 0)
            let path = trimmed(result.atIndex(2)?.stringValue ?? "")
            var isDirectory: ObjCBool = false
            // Trash is not a place to open things in or copy from.
            let folder = !path.isEmpty && !ProtectedPlaces.isTrash(path, home: NSHomeDirectory())
                && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue ? path : nil
            var selected: [String] = []
            if let list = result.atIndex(3), list.numberOfItems > 0 {
                selected = (1...list.numberOfItems).compactMap { list.atIndex($0)?.stringValue }
            }
            return FinderContext(
                windowID: id == 0 ? nil : id, folder: folder, selection: folder.flatMap { actingSelection(selected, folder: $0) })
        }
    }

    static func go(to folder: String, windowID: Int?) async throws {
        try await onQueue { _ = try run(FinderScript.go(windowID: windowID, path: folder)) }
    }

    static func reveal(_ path: String, windowID: Int?) async throws {
        try await onQueue { _ = try run(FinderScript.reveal(windowID: windowID, path: path)) }
    }

    private static func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    private static func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func run(_ source: String) throws -> NSAppleEventDescriptor {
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
