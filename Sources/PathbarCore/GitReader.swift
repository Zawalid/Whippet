import FileIndex
import Foundation
import Synchronization

/// Asks Git about projects. It only reads: nothing in a project is changed, nothing is fetched, and no program named in a
/// project's own settings is run. Never on the main thread.
public struct GitReader: Sendable {
    let program: String
    /// Nobody waits longer than this for one answer.
    let patience: Double
    /// Nobody waits for the answer any more. Asked now and then.
    public var isStopped: @Sendable () -> Bool = { false }
    /// What this app was started with.
    var own = ProcessInfo.processInfo.environment

    /// The real programs. `/usr/bin/git` only passes on to one of them, and offers to install tools when there is none.
    public static let places = [
        "/opt/homebrew/bin/git", "/usr/local/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
    ]

    /// Nil without Git on this Mac.
    public static func find(in places: [String] = places) -> GitReader? {
        places.first { access($0, X_OK) == 0 }.map { GitReader(program: $0, patience: 15) }
    }

    // MARK: Finding projects

    /// Whether a folder is a project. Other drives may not answer, and the home folder is not one project.
    public static func isProject(_ folder: String, home: String) -> Bool {
        guard folder != home, folder != "/", !folder.hasPrefix("/Volumes/") else { return false }
        var info = stat()
        return lstat(folder + "/.git", &info) == 0
    }

    /// The project that something is in, or is.
    public static func root(of path: String, home: String) -> String? {
        var folder = path
        while folder != "/", folder != home, !folder.isEmpty {
            if isProject(folder, home: home) { return folder }
            folder = PathForms.parent(folder) ?? "/"
        }
        return nil
    }

    /// Whether reading a project would make macOS ask, without Full Disk Access. Its data can be somewhere else than its files.
    public static func asksPermission(_ root: String, home: String) -> Bool {
        let data = root + "/.git"
        if ProtectedPlaces.asksPermission(root, home: home) || ProtectedPlaces.asksPermission(data, home: home) { return true }
        guard ItemFacts.read(data)?.isFolder == false, let line = TextFile.read(data, limit: 4096)?.text.split(whereSeparator: \.isNewline).first, line.hasPrefix("gitdir: ") else { return false }
        let place = String(line.dropFirst(8))
        return ProtectedPlaces.asksPermission(URL(filePath: place, relativeTo: URL(filePath: root, directoryHint: .isDirectory)).standardizedFileURL.path(percentEncoded: false), home: home)
    }

    // MARK: Asking

    func settings(of root: String) -> GitSettings? {
        // Without any of them it says so with a 1.
        guard let found = run(["config", "--show-scope", "-z", "--get-regexp", GitSettings.pattern], in: root), found.code == 0 || found.code == 1 else { return nil }
        let settings = GitSettings(found.data)
        return settings.isSafe ? settings : nil
    }

    public func state(of root: String) -> GitState? { state(of: root, only: nil) }

    /// Only what changed in one file, which is much sooner known. One that has another name since the last commit looks new.
    public func state(of root: String, for path: String) -> GitState? { state(of: root, only: path) }

    private func state(of root: String, only path: String?) -> GitState? {
        guard let settings = settings(of: root) else { return nil }
        let names = path.map { ["--"] + GitState(root: root, branch: nil).spellings(of: $0) } ?? []
        guard let status = run(["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=normal", "--ignore-submodules=dirty"] + names, in: root, settings),
            status.code == 0, var state = GitState(root: root, status: status.data) else { return nil }
        state.settings = settings
        // A branch that follows no other: what none of the remotes has.
        if path == nil, state.upstream == nil, state.hasCommits, !settings.remotes.isEmpty,
            let count = run(["rev-list", "--count", "HEAD", "--not", "--remotes"], in: root, settings), count.code == 0 {
            state.ahead = Int(String(decoding: count.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        }
        return state
    }

    /// The folders a project leaves out of Git, such as what it makes when it is built. Whole paths.
    public func ignoredFolders(in root: String) -> [String] {
        leftOutByGit(in: root).filter { $0.hasSuffix("/") }.map { String($0.dropLast()) }
    }

    /// Everything a project leaves out: whole paths, and a folder ends with a slash.
    public func leftOutByGit(in root: String) -> [String] {
        guard let settings = settings(of: root),
            let answer = run(["ls-files", "--others", "--ignored", "--exclude-standard", "--directory", "-z"], in: root, settings), answer.code == 0 else { return [] }
        return answer.data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "./" }.map { root + "/" + $0 }
    }

    /// Which of these folders their projects leave out. `skips` is for projects that may not be read.
    public func leftOut(_ paths: [String], home: String, skipping skips: (String) -> Bool = { _ in false }) -> [String] {
        let projects = Dictionary(grouping: paths) { Self.root(of: PathForms.parent($0) ?? "/", home: home) ?? "" }.filter { !$0.key.isEmpty && !skips($0.key) }.map { $0 }
        let found = Mutex<[String]>([])
        // Several at once, but not so many that the Mac is busy with it.
        DispatchQueue.concurrentPerform(iterations: min(projects.count, 4)) { lane in
            for index in stride(from: lane, to: projects.count, by: 4) {
                let (root, folders) = projects[index], ignored = Set(ignoredFolders(in: root))
                let left = folders.filter { folder in
                    var up = folder
                    while up.count > root.count {
                        if ignored.contains(up) { return true }
                        up = PathForms.parent(up) ?? "/"
                    }
                    return false
                }
                found.withLock { $0 += left }
            }
        }
        return found.withLock(\.self).sorted()
    }

    /// The last commit, of the project or of one thing in it.
    public func commit(_ state: GitState, path: String? = nil) -> GitCommit? {
        guard state.hasCommits else { return nil }
        var words = ["log", "-1", "--no-show-signature", "--format=%s%x00%at%x00%an%x00%ae"]
        if let path, let inside = state.inside(path), !inside.isEmpty { words += ["--", state.change(at: path)?.from ?? inside] }
        guard let answer = run(words, in: state.root, state.settings), answer.code == 0 else { return nil }
        let parts = answer.data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .newlines) }
        guard parts.count == 4, let time = Double(parts[1]) else { return nil }
        return GitCommit(subject: parts[0], date: Date(timeIntervalSince1970: time), author: parts[2], isYours: state.settings.emails.contains(parts[3].lowercased()))
    }

    /// Enough to ask about commits, without looking at any file.
    public func quickState(of root: String) -> GitState? {
        guard let settings = settings(of: root) else { return nil }
        var state = GitState(root: root, branch: nil)
        state.settings = settings
        return state
    }

    /// What changed in a file since the last commit, committed soon or not.
    public func diff(_ state: GitState, path: String) -> GitDiff? {
        guard state.hasCommits, let change = state.change(at: path) else { return nil }
        let words = ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-relative", "--submodule=short", "--ignore-submodules=dirty", "--unified=2", "-M", "HEAD", "--"]
        guard let answer = run(words + [change.from, change.path].compactMap(\.self), in: state.root, state.settings.onlyReading, limit: 2 << 20), answer.code == 0 || answer.isCut else { return nil }
        return GitDiff(answer.data, isCut: answer.isCut).flatMap { $0.isElsewhere ? nil : $0 }
    }

    /// Its page on GitHub, on the first branch there that has it. Nil when none does, as this Mac last heard.
    public func page(_ state: GitState, path: String, isFolder: Bool) -> URL? {
        guard let github = state.github else { return nil }
        for place in state.pushed {
            for name in state.spellings(of: path) where run(["cat-file", "-e", name.isEmpty ? place.reference : "\(place.reference):\(name)"], in: state.root, state.settings)?.code == 0 {
                return github.page(branch: place.branch, path: name, isFolder: isFolder)
            }
        }
        return state.inside(path)?.isEmpty == true ? github.page(branch: nil, path: "", isFolder: true) : nil
    }

    /// When something in it last changed: the newest of its changed files, or else its last commit.
    public func project(_ state: GitState) -> GitProject {
        let dates = state.changes.prefix(200).compactMap { ItemFacts.read(state.root + "/" + $0.path)?.changed }
        return GitProject(state: state, touched: dates.max() ?? commit(state)?.date ?? .distantPast)
    }

    // MARK: Running

    struct Answer {
        var code: Int32
        var data: Data
        /// It had more to say.
        var isCut = false
    }

    func run(_ words: [String], in root: String, _ settings: GitSettings = GitSettings(), limit: Int = 32 << 20, isLiteral: Bool = true) -> Answer? {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = ["--no-pager"] + (isLiteral ? ["--literal-pathspecs"] : []) + ["-C", root, "--work-tree=" + root] + words
        process.environment = environment(root, settings)
        // Its own folder may be gone, and none of it is needed.
        process.currentDirectoryURL = URL(filePath: "/")
        let pipe = Pipe()
        (process.standardOutput, process.standardError, process.standardInput) = (pipe, FileHandle.nullDevice, FileHandle.nullDevice)
        let isDone = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in isDone.signal() }
        do { try process.run() } catch { return nil }
        try? pipe.fileHandleForWriting.close()
        let end = Date.now.addingTimeInterval(patience)
        let read = read(pipe.fileHandleForReading.fileDescriptor, until: end, limit: limit)
        if read?.isCut != false { process.terminate() }
        if isDone.wait(timeout: .now() + (read == nil ? 0.2 : max(end.timeIntervalSinceNow, 0.2))) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
            return nil
        }
        return read.map { Answer(code: process.terminationReason == .exit ? process.terminationStatus : -1, data: $0.data, isCut: $0.isCut) }
    }

    /// Nil when it took too long.
    private func read(_ file: Int32, until end: Date, limit: Int) -> (data: Data, isCut: Bool)? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            var wanted = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
            let ready = poll(&wanted, 1, Int32(min(max(end.timeIntervalSinceNow * 1000, 0), 50)))
            if ready < 0, errno == EINTR { continue }
            if isStopped() { return nil }
            if ready == 0, end.timeIntervalSinceNow > 0 { continue }
            guard ready > 0 else { return nil }
            let got = Darwin.read(file, &buffer, buffer.count)
            if got < 0, errno == EINTR { continue }
            if got <= 0 { return (data, false) }
            data.append(contentsOf: buffer[..<got])
            if data.count > limit { return (data.prefix(limit), true) }
        }
    }

    /// Settings given this way win over the project's own.
    private func environment(_ root: String, _ settings: GitSettings) -> [String: String] {
        var environment = [
            "HOME": own["HOME"] ?? NSHomeDirectory(), "PATH": "\((program as NSString).deletingLastPathComponent):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
            "LC_ALL": "C", "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1",
            // A project that is broken is not part of the one around it.
            "GIT_CEILING_DIRECTORIES": PathForms.parent(root) ?? "/",
        ]
        environment["XDG_CONFIG_HOME"] = own["XDG_CONFIG_HOME"]
        var values = [("core.fsmonitor", "false"), ("core.hooksPath", "/dev/null"), ("log.showSignature", "false")]
        // Without the first, comparing files would write in the project. The second changes how blank lines are told.
        values += [("diff.autoRefreshIndex", "false"), ("diff.suppressBlankEmpty", "false")]
        for name in settings.ownFilters.sorted() {
            values += [("filter.\(name).clean", ""), ("filter.\(name).smudge", ""), ("filter.\(name).process", ""), ("filter.\(name).required", "false")]
        }
        environment["GIT_CONFIG_COUNT"] = String(values.count)
        for (index, (key, value)) in values.enumerated() { (environment["GIT_CONFIG_KEY_\(index)"], environment["GIT_CONFIG_VALUE_\(index)"]) = (key, value) }
        return environment
    }
}
