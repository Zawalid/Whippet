import FileIndex
import Foundation

/// Finds what a project can run by reading its files. It never runs anything of the project, not even to ask what there is.
public struct ScriptFinder: Sendable {
    public struct Found: Equatable, Sendable {
        public var project: String
        /// Nearest first.
        public var scripts: [Script]
        /// Everything below was looked at, not only what is near.
        public var isWhole: Bool

        public init(project: String, scripts: [Script], isWhole: Bool) { (self.project, self.scripts, self.isWhole) = (project, scripts, isWhole) }
    }

    /// What is this many folders down is listed at once.
    public static let near = 2
    private static let deepest = 6
    private static let mostFolders = 6000
    /// Enough for the comment at the top.
    private static let head = 8192
    private static let endings: Set<String> = ["sh", "bash", "zsh", "fish", "command", "py", "rb", "pl"]
    /// What others wrote and only lies there.
    public static let foreign: Set<String> = ["vendor", "venv", "bower_components", "__pycache__", "site-packages", "Carthage"]
    private static let wrappers: Set<String> = ["gradlew", "mvnw"]
    /// In the order make looks for them.
    private static let makefiles = ["GNUmakefile", "makefile", "Makefile"]

    public let home: String
    let rules: IndexRules
    let git: GitReader?
    let hasAccess: Bool

    public init(home: String, rules: IndexRules, git: GitReader?, hasAccess: Bool) { (self.home, self.rules, self.git, self.hasAccess) = (home, rules, git, hasAccess) }

    // MARK: Projects

    /// Whether it is likely that something can be run here, from what is right in the folder.
    public static func isProject(_ folder: String, home: String) -> Bool {
        guard folder != home, folder != "/", !folder.hasPrefix("/Volumes/") else { return false }
        return GitReader.isProject(folder, home: home) || (["package.json", "composer.json"] + makefiles).contains { access(folder + "/" + $0, F_OK) == 0 }
    }

    /// The top of the project that something is in, or is.
    public func project(of path: String) -> String? {
        if !hasAccess, ProtectedPlaces.asksPermission(path, home: home) { return nil }
        if let root = GitReader.root(of: path, home: home) { return root }
        var folder = path
        while folder != "/", folder != home, !folder.isEmpty, !folder.hasPrefix("/Volumes/") {
            if Self.isProject(folder, home: home) { return folder }
            folder = PathForms.parent(folder) ?? "/"
        }
        return nil
    }

    /// The top of the project something belongs to, counting a folder that only has script files right in it as one.
    public func top(of path: String, isFolder: Bool) -> String? {
        guard !path.hasPrefix("/Volumes/") else { return nil }
        if let project = project(of: path) { return project }
        if isFolder, hasScripts(path) { return path }
        return PathForms.parent(path).flatMap { hasScripts($0) ? $0 : nil }
    }

    /// Whether a folder is the top folder of a project.
    public func isTop(_ folder: String) -> Bool { top(of: folder, isFolder: true) == folder }

    /// Whether a folder that is no project has scripts right in it.
    public func hasScripts(_ folder: String) -> Bool {
        guard folder != home, folder != "/", hasAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return false }
        return withDownloads(allowed: false) { Self.entries(of: folder).contains { !$0.isFolder && self.file($0.name, in: folder, project: folder, isListing: true) != nil } }
    }

    /// Whether there is something to run from this folder. Git is not asked, so it may be only what the project leaves out.
    public func canRun(in folder: String, isStopped: () -> Bool = { false }) -> Bool {
        guard let project = project(of: folder) else { return hasScripts(folder) }
        let quick = ScriptFinder(home: home, rules: rules, git: nil, hasAccess: hasAccess)
        return [false, true].contains { !quick.find(in: project, here: folder, isWhole: $0, isStopped: isStopped).scripts.isEmpty }
    }

    /// The same as a guess for any file or folder, from nothing but which files are there.
    public func isLikely(_ path: String) -> Bool {
        guard let project = project(of: path) else { return false }
        if path == project { return true }
        var folder = path
        while folder != project, let above = PathForms.parent(folder), above.count >= project.count {
            folder = above
            if (["package.json", "composer.json"] + Self.makefiles).contains(where: { access(folder + "/" + $0, F_OK) == 0 }) { return true }
        }
        return false
    }

    // MARK: Finding

    /// `here` is the folder the person is in, which counts as near however deep it is.
    public func find(in project: String, here: String? = nil, isWhole: Bool, isStopped: () -> Bool = { false }) -> Found {
        guard hasAccess || !ProtectedPlaces.asksPermission(project, home: home) else { return Found(project: project, scripts: [], isWhole: true) }
        var all = withDownloads(allowed: false) { () -> [Script] in
            var (all, level, depth, count) = ([Script](), [project], 0, 0)
            var runners = Runners(top: project)
            // The folder the person is in may be one that is not gone into.
            var isMissing = here.map { $0.hasPrefix(project + "/") && (hasAccess || !ProtectedPlaces.asksPermission($0, home: home)) } ?? false
            while !level.isEmpty, depth <= (isWhole ? Self.deepest : Self.near) {
                var next: [String] = []
                for folder in level {
                    count += 1
                    if count > Self.mostFolders || isStopped() { return all }
                    if folder == here { isMissing = false }
                    let entries = Self.entries(of: folder)
                    all += scripts(entries.filter { !$0.isFolder }.map(\.name), in: folder, project: project, depth: depth, &runners)
                    next += entries.filter { $0.isFolder && enters($0.name, in: folder) }.map { folder + "/" + $0.name }
                }
                (level, depth) = (next, depth + 1)
            }
            if isMissing, let here {
                all += scripts(Self.entries(of: here).filter { !$0.isFolder }.map(\.name), in: here, project: project, depth: here.dropFirst(project.count + 1).split(separator: "/").count, &runners)
            }
            return all
        }
        if isStopped() { return Found(project: project, scripts: all, isWhole: false) }
        if let git, !all.isEmpty, GitReader.isProject(project, home: home), hasAccess || !GitReader.asksPermission(project, home: home) {
            let ignored = git.ignored(Array(Set(all.map(\.key.file))).sorted(), in: project)
            all.removeAll { ignored.contains($0.key.file) }
        }
        return Found(project: project, scripts: all, isWhole: isWhole)
    }

    /// One of them again, as it is now. Nil when it is gone.
    public func script(_ key: Script.Key, project: String) -> Script? {
        let folder = PathForms.parent(key.file) ?? "/"
        guard hasAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return nil }
        var runners = Runners(top: project)
        let depth = folder == project ? 0 : folder.dropFirst(project.count + 1).split(separator: "/").count
        return withDownloads(allowed: false) { scripts([(key.file as NSString).lastPathComponent], in: folder, project: project, depth: depth, &runners).first { $0.key == key } }
    }

    private func enters(_ name: String, in folder: String) -> Bool {
        if name.hasPrefix(".") || rules.skips(name) || Self.foreign.contains(name) || IndexRules.isPackage(name) { return false }
        // A project inside is another one. What Python made is not the person's own either.
        let path = folder + "/" + name
        return access(path + "/.git", F_OK) != 0 && access(path + "/pyvenv.cfg", F_OK) != 0 && (hasAccess || !ProtectedPlaces.asksPermission(path, home: home))
    }

    /// Links are left out: they lead to what is listed where it really is, or out of the project.
    private static func entries(of folder: String) -> [(name: String, isFolder: Bool)] {
        guard let stream = opendir(folder) else { return [] }
        defer { closedir(stream) }
        var all: [(name: String, isFolder: Bool)] = []
        while let entry = readdir(stream) {
            guard let name = withUnsafePointer(to: &entry.pointee.d_name, { $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(validatingCString: $0) } }),
                name != ".", name != "..", Shown.isPlain(name) else { continue }
            var kind = entry.pointee.d_type
            if kind == DT_UNKNOWN {
                var info = stat()
                guard lstat(folder + "/" + name, &info) == 0 else { continue }
                kind = info.st_mode & S_IFMT == S_IFDIR ? UInt8(DT_DIR) : info.st_mode & S_IFMT == S_IFREG ? UInt8(DT_REG) : UInt8(DT_LNK)
            }
            if kind == DT_DIR || kind == DT_REG { all.append((name, kind == DT_DIR)) }
        }
        return all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Reading

    private func scripts(_ names: [String], in folder: String, project: String, depth: Int, _ runners: inout Runners) -> [Script] {
        let inside = folder == project ? "" : String(folder.dropFirst(project.count + 1))
        func at(_ file: String) -> String { inside.isEmpty ? file : file.lowercased().hasSuffix("makefile") ? inside + "/" + file : inside }
        var all: [Script] = []
        if names.contains("package.json") {
            let file = folder + "/package.json"
            all += ManifestScripts.package(file).map { found in
                var script = Script(.init(.package, file: file, name: found.name), project: project, folder: folder, place: at("package.json"), depth: depth)
                (script.line, script.stands, script.runner) = (found.line, found.command, runners.runner(in: folder))
                (script.before, script.after) = (found.before, found.after)
                return script
            }
        }
        if names.contains("composer.json") {
            let file = folder + "/composer.json"
            all += ManifestScripts.composer(file).map { found in
                var script = Script(.init(.composer, file: file, name: found.name), project: project, folder: folder, place: at("composer.json"), depth: depth)
                (script.line, script.stands, script.about) = (found.line, found.command, found.about)
                return script
            }
        }
        if let name = Self.makefiles.first(where: names.contains), let text = TextFile.whole(folder + "/" + name, limit: 1 << 18) {
            all += MakeTargets.find(in: text).map { target in
                var script = Script(.init(.make, file: folder + "/" + name, name: target.name), project: project, folder: folder, place: at(name), depth: depth)
                (script.line, script.about, script.warning) = (target.line, target.comment.about, target.comment.warning)
                (script.ways, script.explainsDryRun, script.more) = (target.comment.ways, target.comment.explainsDryRun, target.comment.more)
                return script
            }
        }
        for name in names {
            guard var script = file(name, in: folder, project: project) else { continue }
            (script.place, script.depth) = (inside.isEmpty ? (project as NSString).lastPathComponent : inside, depth)
            all.append(script)
        }
        return all
    }

    /// A file whose first line says what runs it. With `isListing` nothing more is read than that.
    private func file(_ name: String, in folder: String, project: String, isListing: Bool = false) -> Script? {
        let path = folder + "/" + name, isProgram = access(path, X_OK) == 0
        guard isProgram || Self.endings.contains((name as NSString).pathExtension.lowercased()), !name.hasPrefix("."), !Self.wrappers.contains(name) else { return nil }
        guard let text = TextFile.read(path, limit: isListing ? 256 : Self.head)?.text, text.hasPrefix("#!"), let first = text.split(whereSeparator: \.isNewline).first else { return nil }
        var script = Script(.init(.file, file: path, name: name), project: project, folder: project, place: "")
        if isListing { return script }
        if !isProgram {
            script.program = Self.program(String(first.dropFirst(2)))
            if script.program.isEmpty || !script.program.allSatisfy(Shown.isPlain) { return nil }
        }
        let comment = ScriptComment(ScriptComment.top(of: text), name: name)
        (script.about, script.warning, script.ways, script.explainsDryRun) = (comment.about, comment.warning, comment.ways, comment.explainsDryRun)
        script.more = comment.more
        // It says itself from which folder, when that is not the top of the project.
        if let used = comment.usedPath, path.hasSuffix("/" + used), case let own = String(path.dropLast(used.count + 1)), own.hasPrefix(project + "/") { script.folder = own }
        script.changed = ItemFacts.read(path)?.changed
        return script
    }

    /// `/usr/bin/env -S python3 -u` is `python3 -u`.
    static func program(_ line: String) -> [String] {
        var words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return [] }
        words[0] = (first as NSString).lastPathComponent
        if words[0] == "env" { words = Array(words.dropFirst().drop { $0.hasPrefix("-") || $0.contains("=") }) }
        return words
    }
}

/// Which of npm, pnpm, yarn and bun a folder uses.
private struct Runners {
    private static let locks: [(file: String, name: String)] = [
        ("package-lock.json", "npm"), ("npm-shrinkwrap.json", "npm"), ("pnpm-lock.yaml", "pnpm"), ("yarn.lock", "yarn"), ("bun.lock", "bun"), ("bun.lockb", "bun"),
    ]
    let top: String
    private var known: [String: Script.Runner] = [:]

    init(top: String) { self.top = top }

    mutating func runner(in folder: String) -> Script.Runner {
        if let runner = known[folder] { return runner }
        let runner = look(folder)
        known[folder] = runner
        return runner
    }

    private func look(_ folder: String) -> Script.Runner {
        var folders = [folder]
        while let last = folders.last, last != top, last.hasPrefix(top + "/") { folders.append(PathForms.parent(last) ?? top) }
        for folder in folders {
            let named = ManifestScripts.object(folder + "/package.json")?["packageManager"] as? String
            if let name = named?.split(separator: "@").first.map(String.init), Self.locks.contains(where: { $0.name == name }) {
                return Script.Runner(name: name, why: folder == folders[0] ? "named in package.json" : "named in the project's package.json")
            }
        }
        for folder in folders {
            let found = Self.locks.compactMap { lock in ItemFacts.read(folder + "/" + lock.file).map { (lock, $0.changed) } }.sorted { $0.1 > $1.1 }
            guard let newest = found.first else { continue }
            let isMixed = found.contains { $0.0.name != newest.0.name }
            return Script.Runner(name: newest.0.name, why: "from \(newest.0.file)" + (isMixed ? ", the newer lock file" : ""))
        }
        return Script.Runner(name: "npm", why: "no lock file here")
    }
}

/// The scripts that `package.json` and `composer.json` name.
enum ManifestScripts {
    struct Found: Equatable {
        var name: String
        var command: String
        var line: Int?
        var about = ""
        var before: String?
        var after: String?
    }

    static func object(_ file: String) -> [String: Any]? {
        TextFile.whole(file, limit: 1 << 20).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    private static func isUsable(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("//") && !name.hasPrefix("-") && Shown.isPlain(name)
    }

    private static func sorted(_ found: [Found]) -> [Found] { found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    static func package(_ file: String) -> [Found] {
        guard let text = TextFile.whole(file, limit: 1 << 20), let all = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["scripts"] as? [String: Any] else { return [] }
        let lines = lines(of: "scripts", in: text)
        return sorted(all.compactMap { name, command in
            // What runs before and after another one runs by itself.
            let isPart = ["pre", "post"].contains { name.hasPrefix($0) && all[String(name.dropFirst($0.count))] != nil }
            guard isUsable(name), !isPart, let command = command as? String, !command.isEmpty else { return nil }
            func part(_ when: String) -> String? { (all[when + name] as? String).map(Shown.text) }
            return Found(name: name, command: Shown.text(command), line: lines[name], before: part("pre"), after: part("post"))
        })
    }

    static func composer(_ file: String) -> [Found] {
        guard let text = TextFile.whole(file, limit: 1 << 20), let whole = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], let all = whole["scripts"] as? [String: Any] else { return [] }
        let (lines, words) = (lines(of: "scripts", in: text), whole["scripts-descriptions"] as? [String: String] ?? [:])
        return sorted(all.compactMap { name, command in
            // Composer calls these itself.
            guard isUsable(name), name.wholeMatch(of: /(pre|post)-.*|init|command/) == nil else { return nil }
            let command = (command as? String) ?? (command as? [Any])?.compactMap { $0 as? String }.joined(separator: " && ") ?? ""
            return command.isEmpty ? nil : Found(name: name, command: Shown.text(command), line: lines[name], about: Shown.text(words[name] ?? ""))
        })
    }

    /// The line of each name in one of the objects at the top.
    static func lines(of object: String, in text: String) -> [String: Int] {
        var (found, line, depth, isIn) = ([String: Int](), 1, 0, false)
        var (string, isOpen, start, isName) = ([UInt8](), false, 0, true)
        var isEscaped = false
        for byte in text.utf8 {
            if byte == 0x0A { line += 1 }
            if isOpen {
                if isEscaped || byte != 0x22 {
                    isEscaped = !isEscaped && byte == 0x5C
                    string.append(byte)
                    continue
                }
                isOpen = false
                guard isName, let name = (try? JSONSerialization.jsonObject(with: Data([0x22] + string + [0x22]), options: .fragmentsAllowed)) as? String else { continue }
                if depth == 1 { isIn = name == object } else if depth == 2, isIn { found[name] = start }
                continue
            }
            switch byte {
            case 0x22: (string, isOpen, start, isEscaped) = ([], true, line, false)
            case UInt8(ascii: "{"), UInt8(ascii: "["): (depth, isName) = (depth + 1, byte == UInt8(ascii: "{"))
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
            case UInt8(ascii: ":"): isName = false
            case UInt8(ascii: ","): isName = true
            default: break
            }
        }
        return found
    }
}

/// The targets of a Makefile that are there to be called.
enum MakeTargets {
    struct Target: Equatable {
        var name: String
        var line: Int
        var comment: ScriptComment
    }

    static func find(in text: String) -> [Target] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let named = Set(lines.compactMap { $0.hasPrefix(".PHONY") ? $0.wholeMatch(of: Forms.phony)?.output.1 : nil }.flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) })
        var (targets, places, above) = ([Target](), [String: Int](), [String]())
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("#") {
                above.append(ScriptComment.without(line, sign: line.hasPrefix("##") ? "##" : "#"))
                continue
            }
            if line.hasPrefix(".PHONY") { continue }
            defer { above = [] }
            // Looking for the end of many spaces takes long, and they say nothing here.
            let line = Shown.line(line).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            // `NAME := value` and `target: NAME = value` make nothing.
            guard let first = line.first, first.isLetter || first.isNumber || first == "_", line.contains(":"), let match = line.wholeMatch(of: Forms.target) else { continue }
            let said = match.output.3.map { [String($0)] } ?? above.suffix(100)
            for name in match.output.1.split(separator: " ").map(String.init) where name.wholeMatch(of: Forms.targetName) != nil && (!name.contains(".") || named.contains(name)) {
                let comment = ScriptComment(said, name: name, isMake: true)
                if let place = places[name] {
                    if targets[place].comment.about.isEmpty, !comment.about.isEmpty { targets[place].comment = comment }
                    continue
                }
                places[name] = targets.count
                targets.append(Target(name: name, line: index + 1, comment: comment))
            }
        }
        return targets
    }
}

extension GitReader {
    /// Which of these files the project leaves out. None when Git does not say.
    func ignored(_ paths: [String], in root: String) -> Set<String> {
        guard let settings = settings(of: root) else { return [] }
        var found: Set<String> = []
        for start in stride(from: 0, to: paths.count, by: 400) {
            let part = paths[start..<min(start + 400, paths.count)].map { String($0.dropFirst(root.count + 1)) }
            guard let answer = run(["ls-files", "--others", "--ignored", "--exclude-standard", "-z", "--"] + part, in: root, settings), answer.code == 0 else { continue }
            found.formUnion(answer.data.split(separator: 0).map { root + "/" + String(decoding: $0, as: UTF8.self) })
        }
        return found
    }
}
