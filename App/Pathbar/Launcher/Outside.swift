import AppKit
import FileIndex
import PathbarCore

/// Everything the launcher does to the world outside its panel.
@MainActor
struct Outside {
    enum Copied { case text(String), item(String), items([String]) }

    var open: (_ path: String, _ app: URL?) async throws -> Void = { path, app in try await Opener.open(path, with: app) }
    var openAt: (_ path: String, _ line: Int) async throws -> Void = { path, line in try await Opener.open(path, at: line) }
    /// Whether the app that opens it can go to a line.
    var goesToLine: @Sendable (_ path: String) -> Bool = { path in Opener.goesToLine(path) }
    var run: (_ command: Command, _ path: String, _ isFolder: Bool) async throws -> Void = { command, path, isFolder in
        try await Opener.run(command, path: path, isFolder: isFolder)
    }
    /// Types this line in a new tab of Warp, in that folder.
    var runScript: (_ line: String, _ folder: String, _ title: String) async throws -> Void = { line, folder, title in try Opener.runInWarp(line, folder: folder, title: title) }
    /// The app that shows a script. Never one that would run it.
    var editor: @Sendable (_ path: String) -> (name: String, url: URL)? = { path in Opener.editor(ofScript: path) }
    var edit: (_ path: String, _ line: Int?, _ app: URL) async throws -> Void = { path, line, app in try await Opener.edit(path, line: line, with: app) }
    var showInFinder: (_ path: String, _ isFolder: Bool, _ finder: FinderContext?) async throws -> Void = { path, isFolder, finder in
        let url = URL(filePath: path)
        switch (finder, isFolder) {
        case (let finder?, true): try await FinderBridge.go(to: path, windowID: finder.windowID)
        case (let finder?, false): try await FinderBridge.reveal(path, windowID: finder.windowID)
        case (nil, true): try await Opener.open(path)
        case (nil, false): NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
    var clipboard = Clipboard()
    func copy(_ copied: Copied) { clipboard.write(copied) }
    /// The time a pasted file is named after.
    var now: () -> Date = { Date() }
    /// What was copied, as a new file. Never on the main thread.
    var paste: @Sendable (
        _ copied: Pasted.Copied, _ folder: String, _ date: Date, _ progress: @escaping @Sendable (Int64, Int64) -> Void, _ isStopped: @escaping @Sendable () -> Bool
    ) -> Result<Pasted.Made, Pasted.Failure> = { copied, folder, date, progress, isStopped in
        do throws(Pasted.Failure) { return .success(try Pasted.make(copied, in: folder, at: date, progress: progress, isStopped: isStopped)) } catch { return .failure(error) }
    }
    /// Opens a Finder window with everything macOS finds for this.
    var searchInFinder: (_ words: String) -> Void = { words in NSWorkspace.shared.showSearchResults(forQueryString: words) }
    var browse: (_ page: URL) -> Void = { page in NSWorkspace.shared.open(page) }
    var openAccessSettings: () -> Void = { FullDiskAccess.openSettings() }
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
    /// Selects them in Finder, in as many windows as they need.
    var showAll: (_ paths: [String]) -> Void = { paths in NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(filePath: $0) }) }

    /// Which places take all of these.
    var places: (_ paths: [String]) -> [Sharing.Place] = { ShareDesk.places($0) }
    /// Opens the window of that place, where the person presses Send. False when it does not take these. `ended` comes
    /// once, with what went wrong if anything did.
    var share: (_ place: Sharing.Place, _ paths: [String], _ ended: @escaping @MainActor ((any Error)?) -> Void) -> Bool = { place, paths, ended in
        ShareDesk.shared.share(place, paths, ended: ended)
    }
    /// The picker of macOS, over the panel. `chosen` says whether something was picked in it.
    var pick: (_ paths: [String], _ chosen: @escaping @MainActor (Bool) -> Void, _ ended: @escaping @MainActor ((any Error)?) -> Void) -> Void = { paths, chosen, ended in
        ShareDesk.shared.pick(paths, chosen: chosen, ended: ended)
    }
    /// Whether opening it would download it.
    var isCloudOnly: @Sendable (_ path: String) -> Bool = { ItemFacts.read($0)?.isCloudOnly == true }

    // Never on the main thread.
    var rename: @Sendable (_ path: String, _ name: String) -> Result<FileWork.Done, FileWork.Problem> = { path, name in
        do throws(FileWork.Problem) { return .success(try FileWork.rename(path, to: name)) } catch { return .failure(error) }
    }
    var renameAll: @Sendable (_ wanted: [(path: String, name: String)], _ isStopped: @escaping @Sendable () -> Bool) -> FileWork.Renamed = { wanted, isStopped in
        FileWork.renameAll(wanted, isStopped: isStopped)
    }
    var undoRenames: @Sendable (_ done: [FileWork.Done]) -> (renamed: FileWork.Renamed, left: [String]) = { FileWork.undoRenames($0) }
    var transfer: @Sendable (
        _ paths: [String], _ folder: String, _ isCopy: Bool, _ progress: @escaping @Sendable (Int64, Int64) -> Void, _ isStopped: @escaping @Sendable () -> Bool
    ) -> FileWork.Result = { paths, folder, isCopy, progress, isStopped in
        isCopy ? FileWork.copy(paths, into: folder, progress: progress, isStopped: isStopped)
            : FileWork.move(paths, into: folder, trash: Self.trashed, progress: progress, isStopped: isStopped)
    }
    /// Puts a copy of an old version in a folder, and says what it is called there.
    var save: @Sendable (_ path: String, _ folder: String, _ isProgram: Bool) -> Result<String, FileWork.Problem> = { path, folder, isProgram in
        do throws(FileWork.Problem) { return .success(try FileWork.save(path, into: folder, isProgram: isProgram)) } catch { return .failure(error) }
    }
    var undo: @Sendable (_ done: [FileWork.Done]) -> FileWork.Result = { FileWork.undo($0, trash: Self.trashed) }

    /// New files from these, each beside its original.
    var produce: @Sendable (
        _ make: Make, _ paths: [String], _ progress: @escaping @Sendable (Int64, Int64) -> Void, _ isStopped: @escaping @Sendable () -> Bool
    ) -> Making.Result = { make, paths, progress, isStopped in Making.run(make, paths, progress: progress, isStopped: isStopped) }
    var unmake: @Sendable (_ made: [FileWork.Made]) -> FileWork.Result = { FileWork.unmake($0, trash: Self.trashed) }

    /// Puts something in the Trash and says where it is now.
    nonisolated static let trashed: @Sendable (String) throws -> String = { path in
        var place: NSURL?
        try FileManager.default.trashItem(at: URL(filePath: path), resultingItemURL: &place)
        guard let new = place?.path else { throw CocoaError(.fileNoSuchFile) }
        return new
    }

    var trash: @Sendable (_ paths: [String]) -> FileWork.Result = { FileWork.trash($0, trash: Self.trashed) }
    /// Out of the Trash again.
    var putBack: @Sendable (_ done: [FileWork.Done]) -> FileWork.Result = { FileWork.putBack($0) }
}
