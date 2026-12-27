import AppKit
import FileIndex
import PathbarCore

/// Which version of a file the right side is about, and how it is looked at.
struct VersionQuestion: Equatable, Sendable {
    let reader: GitReader
    let state: GitState
    let file: String
    let history: GitHistory
    let row: VersionRow
    let title: String
    let look: VersionLook

    static func == (one: Self, other: Self) -> Bool {
        one.row == other.row && one.look == other.look && one.file == other.file && one.title == other.title && one.state.root == other.state.root && one.history == other.history
    }

    /// The same version, maybe looked at in another way.
    func isAbout(_ other: Self) -> Bool { row == other.row && file == other.file && title == other.title }

    /// Whether there are several ways to look at it. What is not known yet is said later.
    var hasLooks: Bool {
        guard let version = row.version, version.content != nil else { return false }
        return version.added != nil || PreviewKind.of(version.name) == .text
    }
}

/// What the right side shows of a version.
struct VersionShown {
    enum Body {
        /// It is read.
        case waiting
        case lines(NSAttributedString, signs: [GitDiff.Line.Kind?])
        /// `added` are the lines that came with it, counted from 0, and `first` is where it begins.
        case whole(NSAttributedString, lineStarts: [Int], added: [Int], first: Int?, wraps: Bool)
        /// In place of lines.
        case words(String)
        case pictures([Picture])
        /// Neither text nor a picture.
        case none

        /// There is nothing else to look at.
        var isFinal: Bool { if case .words(let words) = self { words.hasPrefix("Kept with") } else { false } }
    }

    struct Picture {
        var image: CGImage
        var words: String
    }

    var sheet: VersionSheet
    var look: VersionLook
    var hasLooks: Bool
    var body: Body
}

extension PreviewModel {
    /// The last versions of the file shown, when it was ever committed.
    var fileHistory: GitHistory? {
        guard let row, !row.isFolder, let found = history, found.path == row.path, !found.value.versions.isEmpty else { return nil }
        if case .space = content { return nil }
        return found.value
    }

    /// The last commits of the folder or project shown.
    var folderLog: GitLog? {
        guard let row, row.isFolder, let found = log, found.path == row.path, !found.value.steps.isEmpty else { return nil }
        if case .space = content { return nil }
        return found.value
    }

    /// Nil until it was looked for.
    func hasHistory(_ row: LauncherRow) -> Bool? {
        // Seen as a change, so that the button follows.
        _ = (history?.path, log?.path)
        return row.isFolder ? knownLogs[row.path].map { !$0.steps.isEmpty } : known[row.path].map { !$0.versions.isEmpty }
    }

    /// Looked for once the file itself is shown. Only the last one asked for is read.
    func askHistory(of row: LauncherRow) {
        historyStop?.withLock { $0 = true }
        historyStop = nil
        guard var reader = git.reader else { return }
        let stopped = Flag()
        historyStop = stopped
        reader.isStopped = { stopped.withLock { $0 } }
        let state = git.state(for: row.path)
        if row.isFolder {
            let job = CommitJob(reader: reader, path: row.path, home: home, hasAccess: hasAccess)
            return look(stopped, { job.log(state) }) { $0.learn($1, of: row.path) }
        }
        let job = HistoryJob(reader: reader, path: row.path, home: home, hasAccess: hasAccess)
        look(stopped, { job.versions(state) }) { $0.learn($1, of: row.path) }
    }

    private func look<T: Sendable>(_ stopped: Flag, _ find: @escaping @Sendable () -> T, _ take: @escaping @MainActor (PreviewModel, T) -> Void) {
        Self.histories.async { [weak self] in
            if stopped.withLock({ $0 }) { return }
            let found = find()
            DispatchQueue.main.async {
                guard let self, self.historyStop === stopped else { return }
                self.historyStop = nil
                take(self, found)
            }
        }
    }

    /// One after the other: going down a list must not start one for every file.
    private static let histories = DispatchQueue(label: "com.zawalid.pathbar.histories", qos: .userInitiated)
}

/// Reads one version, away from the main thread. It only reads, and downloads nothing.
struct VersionReader: @unchecked Sendable {
    let question: VersionQuestion

    func read() -> VersionShown.Body { withDownloads(allowed: false) { body() } }

    private var reader: GitReader { question.reader }
    private var state: GitState { question.state }

    private func body() -> VersionShown.Body {
        let name = question.row.version?.name ?? (question.file as NSString).lastPathComponent
        let kind = PreviewKind.of(name), hasLines = question.row.added != nil
        guard let version = question.row.version else {
            if question.row.change == .new { return new(name, kind) }
            // In a list of several files, nobody looked for its versions before.
            if kind == .picture, !hasLines { return pictures(question.row.file == nil ? question.history.versions.first : reader.history(state, path: question.file, most: 1)?.versions.first) }
            return reader.diff(state, path: question.file).map { lines($0, name) } ?? (question.row.change == .deleted ? .words("It is no longer here") : .none)
        }
        if version.isProject { return .words("A project of its own, with its own history") }
        // Large files can be kept elsewhere, with a few lines in their place that say nothing to anyone.
        if hasLines, let start = reader.content(state, version, limit: 1024), GitVersion.isElsewhere(start.data) { return .words("Kept with Git LFS, not on this Mac") }
        if !hasLines, kind == .picture { return pictures(version) }
        guard hasLines || kind == .text else { return .none }
        let look = version.content == nil ? .changes : question.look
        switch look {
        case .changes:
            if let diff = reader.changes(state, version) { return diff.parts.isEmpty ? .words("The file was empty") : lines(diff, name) }
            if version.former != nil, version.former == version.content {
                if case .renamed = version.kind { return .words("Only its name changed") }
                return .words("No lines changed")
            }
            // Such as a settings file that is not written as text.
            let isThere = hasLines || version.content == nil || reader.content(state, version, limit: 1) != nil
            return .words(isThere ? "No lines to show" : unreadable)
        case .since:
            guard let facts = ItemFacts.read(question.file) else { return .words("There is no file with this name any more") }
            if facts.isCloudOnly { return .words("The file is only in the cloud") }
            return switch reader.since(state, version, path: question.file) {
            case .nothing: .words("Nothing has changed since then")
            case .lines(let diff): lines(diff, name)
            case .other: .words("There are no lines to compare")
            case nil: .words(unreadable)
            }
        case .whole:
            guard let found = reader.content(state, version, limit: 2 << 20) else { return .words(unreadable) }
            if found.data.isEmpty { return .words("The file was empty") }
            guard let file = TextFile(found.data, isCut: found.isCut) else { return .words("It was not text") }
            let (text, starts, wraps) = PreviewReader.text(file, name: name)
            // Where all of it is new, colour would say nothing.
            let diff = version.kind == .made ? nil : reader.changes(state, version)
            return .whole(text, lineStarts: starts, added: diff?.addedLines.map { $0 - 1 } ?? [], first: diff?.firstChange.map { $0 - 1 }, wraps: wraps)
        }
    }

    /// It was never committed, so all of it is new.
    private func new(_ name: String, _ kind: PreviewKind) -> VersionShown.Body {
        guard let facts = ItemFacts.read(question.file) else { return .words("It is no longer there") }
        if facts.isFolder { return .words("A new folder, with nothing committed yet") }
        if facts.isCloudOnly { return .words("The file is only in the cloud") }
        if kind == .picture { return pictures(nil) }
        let most = 2 << 20
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: question.file)) == nil, let handle = FileHandle(forReadingAtPath: question.file) else { return .none }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: most) ?? Data() else { return .none }
        if data.isEmpty { return .words("The file is empty") }
        guard let file = TextFile(data, isCut: facts.size > most) else { return .none }
        return lines(GitDiff(all: file, .added), name)
    }

    private var unreadable: String { "Git cannot read this version" }

    private func lines(_ diff: GitDiff, _ name: String) -> VersionShown.Body {
        let (text, signs) = PreviewReader.lines(diff, name: name)
        return .lines(text, signs: signs)
    }

    /// As it was, and as it is now unless that is the same.
    private func pictures(_ version: GitVersion?) -> VersionShown.Body {
        var all: [VersionShown.Picture] = []
        if let version, version.content != nil {
            guard let found = reader.content(state, version, limit: 64 << 20) else { return .words(unreadable) }
            if GitVersion.isElsewhere(found.data) { return .words("Kept with Git LFS, not on this Mac") }
            if !found.isCut, let image = image(found.data) { all.append(.init(image: image, words: "\(DateGroups.day(version.date)), \(PreviewReader.size(Int64(found.data.count)))")) }
            if question.row.version != nil, reader.since(state, version, path: question.file) == .nothing { return all.isEmpty ? .none : .pictures(all) }
        }
        if let facts = ItemFacts.read(question.file), !facts.isCloudOnly, facts.size < 64 << 20, let data = try? Data(contentsOf: URL(filePath: question.file)), let image = image(data) {
            all.append(.init(image: image, words: "Now, \(PreviewReader.size(facts.size))"))
        }
        return all.isEmpty ? .none : .pictures(all)
    }

    private func image(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 520,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
    }
}
