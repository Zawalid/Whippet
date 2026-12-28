import FileIndex
import Foundation

/// A running program, as far as finding its terminals needs it.
public struct FrontProcess: Equatable, Sendable {
    public var pid: Int32
    public var parent: Int32
    /// The terminal it has, or nil.
    public var terminal: Int32?
    public var name: String

    public init(pid: Int32, parent: Int32, terminal: Int32? = nil, name: String) { (self.pid, self.parent, self.terminal, self.name) = (pid, parent, terminal, name) }
}

/// Finds which projects are open in one app: the folders its editor keeps, then those of the shells in its terminals.
/// It only reads, starts nothing and remembers nothing. Never on the main thread.
public struct FrontProjects: Sendable {
    /// What is asked of the Mac.
    public struct Facts: Sendable {
        public var processes: @Sendable () -> [FrontProcess]
        /// The current folder of a process. Nil when it is gone or is someone else's.
        public var folder: @Sendable (Int32) -> String?
        /// When something was last typed in a terminal. Nil when it is gone.
        public var typed: @Sendable (Int32) -> Date?
        /// Where apps keep their data: `~/Library/Application Support`.
        public var support: String

        public init(
            processes: @escaping @Sendable () -> [FrontProcess], folder: @escaping @Sendable (Int32) -> String?,
            typed: @escaping @Sendable (Int32) -> Date?, support: String
        ) { (self.processes, self.folder, self.typed, self.support) = (processes, folder, typed, support) }
    }

    public static let most = 3
    private static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "dash", "ksh", "csh", "tcsh", "nu", "xonsh", "elvish", "pwsh"]
    /// Editors built on VS Code, and where each keeps its folders.
    private static let codes = ["com.microsoft.VSCode": "Code", "com.todesktop.230313mzl4w4u92": "Cursor", "com.exafunction.windsurf": "Windsurf"]
    private static let zed = "dev.zed.Zed"

    let home: String
    let hasAccess: Bool
    let facts: Facts
    private let finder: ScriptFinder

    public init(home: String, rules: IndexRules, hasAccess: Bool, facts: Facts) {
        (self.home, self.hasAccess, self.facts) = (home, hasAccess, facts)
        finder = ScriptFinder(home: home, rules: rules, git: nil, hasAccess: hasAccess)
    }

    /// Most likely first.
    public func find(app pid: Int32, bundleID: String?) -> [FrontProject] {
        var found: [FrontProject] = [], seen: [[UInt64]] = []
        /// True when there is room for no more.
        func add(_ folder: String) -> Bool {
            var info = stat()
            guard let project = project(of: folder), stat(project.path, &info) == 0 else { return false }
            // The same folder, however its name is written.
            let same = [UInt64(bitPattern: Int64(info.st_dev)), info.st_ino]
            if !seen.contains(same) {
                seen.append(same)
                found.append(project)
            }
            return found.count == Self.most
        }
        if let bundleID, let name = Self.codes[bundleID] {
            _ = codeFolders(name, add: add)
        } else if bundleID == Self.zed {
            _ = zedFolders().contains(where: add)
        }
        if found.count < Self.most { _ = terminalFolders(of: pid).contains(where: add) }
        return found
    }

    /// Never the home folder or what it is in, nor a folder that is gone or that macOS would ask about.
    public func project(of folder: String) -> FrontProject? {
        var folder = folder
        while folder.count > 1, folder.hasSuffix("/") { folder.removeLast() }
        guard folder.hasPrefix("/"), folder != "/", folder != home, !home.hasPrefix(folder + "/"), !ProtectedPlaces.isTrash(folder, home: home),
            hasAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return nil }
        var info = stat()
        guard stat(folder, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        if let project = finder.project(of: folder) { return FrontProject(path: project) }
        return FrontProject(path: folder, isProject: false)
    }

    // MARK: Terminals

    /// The folder of the shell in each terminal below the app, the one typed in last first.
    private func terminalFolders(of app: Int32) -> [String] {
        let all = facts.processes()
        let children = Dictionary(grouping: all, by: \.parent)
        // Level by level, so the shell the person is at comes before one it started. A process is looked at once.
        var seen: Set<Int32> = [app], level = [app], terminals: [Int32: [FrontProcess]] = [:]
        while !level.isEmpty {
            var next: [Int32] = []
            for child in level.flatMap({ (children[$0] ?? []).sorted { $0.pid < $1.pid } }) where seen.insert(child.pid).inserted {
                next.append(child.pid)
                if let terminal = child.terminal, Self.shells.contains(String(child.name.drop { $0 == "-" })) { terminals[terminal, default: []].append(child) }
            }
            level = next
        }
        return terminals.map { (terminal: $0.key, shells: $0.value, typed: facts.typed($0.key) ?? .distantPast) }
            .sorted { ($1.typed, $0.terminal) < ($0.typed, $1.terminal) }
            .compactMap { one in one.shells.lazy.compactMap { facts.folder($0.pid) }.first }
    }

    // MARK: Editors

    /// The folders whose state changed last. Each is read only when it is wanted.
    private func codeFolders(_ name: String, add: (String) -> Bool) -> Bool {
        let storage = facts.support + "/" + name + "/User/workspaceStorage"
        let changed = ((try? FileManager.default.contentsOfDirectory(atPath: storage)) ?? []).compactMap { entry -> (String, Double)? in
            var info = stat()
            guard stat(storage + "/" + entry + "/state.vscdb", &info) == 0 else { return nil }
            return (entry, Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
        }
        for (entry, _) in changed.sorted(by: { ($1.1, $0.0) < ($0.1, $1.0) }) {
            if let folder = Self.folder(inWorkspace: storage + "/" + entry + "/workspace.json"), add(folder) { return true }
        }
        return false
    }

    /// Nil for a remote one, one without a folder, and what cannot be read.
    private static func folder(inWorkspace path: String) -> String? {
        guard let data = TextFile.whole(path, limit: 1 << 16)?.data(using: .utf8),
            let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = all["folder"] as? String,
            let url = URL(string: text), url.isFileURL, ["", "localhost"].contains(url.host() ?? "") else { return nil }
        return url.path(percentEncoded: false)
    }

    private func zedFolders() -> [String] {
        ZedDatabase.folders(facts.support + "/Zed/db/0-stable/db.sqlite")
    }
}
