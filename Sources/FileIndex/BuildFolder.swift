import Foundation

/// What the files in a folder say about the project there.
struct ProjectSigns: OptionSet {
    let rawValue: UInt32
    static let git = ProjectSigns(rawValue: 1 << 0)
    static let node = ProjectSigns(rawValue: 1 << 1)
    static let npm = ProjectSigns(rawValue: 1 << 2)
    static let pnpm = ProjectSigns(rawValue: 1 << 3)
    static let yarn = ProjectSigns(rawValue: 1 << 4)
    static let bun = ProjectSigns(rawValue: 1 << 5)
    static let xcode = ProjectSigns(rawValue: 1 << 6)
    static let swift = ProjectSigns(rawValue: 1 << 7)
    static let rust = ProjectSigns(rawValue: 1 << 8)
    static let maven = ProjectSigns(rawValue: 1 << 9)
    static let gradle = ProjectSigns(rawValue: 1 << 10)
    static let cmake = ProjectSigns(rawValue: 1 << 11)
    static let pods = ProjectSigns(rawValue: 1 << 12)
    static let python = ProjectSigns(rawValue: 1 << 13)
    static let uv = ProjectSigns(rawValue: 1 << 14)
    static let poetry = ProjectSigns(rawValue: 1 << 15)
    static let requirements = ProjectSigns(rawValue: 1 << 16)
    /// The folder is one that Xcode builds in, whatever it is called.
    static let xcodeMade = ProjectSigns(rawValue: 1 << 17)

    /// Which of the tools for JavaScript a project uses.
    static let locks: ProjectSigns = [.npm, .pnpm, .yarn, .bun]

    private static let files: [String: ProjectSigns] = [
        ".git": .git, "package.json": .node, "package-lock.json": .npm, "pnpm-lock.yaml": .pnpm, "yarn.lock": .yarn, "bun.lock": .bun, "bun.lockb": .bun,
        "project.yml": .xcode, "Project.swift": .xcode, "Package.swift": .swift, "Cargo.toml": .rust, "pom.xml": .maven, "build.gradle": .gradle, "build.gradle.kts": .gradle,
        "CMakeLists.txt": .cmake, "Podfile": .pods, "pyproject.toml": .python, "setup.py": .python, "uv.lock": [.uv, .python], "poetry.lock": [.poetry, .python],
        "requirements.txt": [.requirements, .python],
    ]
    private static let starts = Set(files.keys.map { $0.utf8.first! })

    /// Called for every file on the disk, so most are told by their first letter and length.
    static func of(file letters: UnsafeRawBufferPointer) -> ProjectSigns {
        guard let first = letters.first, letters.count <= 17, starts.contains(first) else { return [] }
        return files[String(decoding: letters, as: UTF8.self)] ?? []
    }

    static func of(folder name: String) -> ProjectSigns {
        if name == ".git" { return .git }
        if name == "ModuleCache.noindex" { return .xcodeMade }
        return name.hasSuffix(".xcodeproj") || name.hasSuffix(".xcworkspace") ? .xcode : []
    }

    /// What the folders around this one say, up to the top of its project. Nothing when it is in none.
    static func around(_ path: String) -> ProjectSigns {
        var (signs, folder) = (ProjectSigns(), (path as NSString).deletingLastPathComponent)
        for _ in 0..<12 where folder.count > 1 {
            for (name, sign) in files where access(folder + "/" + name, F_OK) == 0 { signs.formUnion(sign) }
            if signs.contains(.git) { return signs }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return []
    }
}

/// Folders that builds and installs leave behind, and how they are made again.
public struct BuildFolder: Equatable, Sendable {
    public var path: String
    public var weight: SpaceWeigher.Weight
    /// The folder of the project it belongs to.
    public var project: String
    /// "npm install". Nil when it also holds what no tool makes.
    public var madeBy: String?
    /// "Not in Git, and next to an Xcode project".
    public var reason: String
    /// When something else in its project last changed.
    public var projectChanged: Date?

    static let names: Set<String> = ["node_modules", ".build", "build", "dist", "target", "DerivedData", "Pods", ".next", ".venv", "venv"]

    /// What has to be beside a folder of this name for it to be a build folder.
    static func tools(_ name: String, isXcodeMade: Bool) -> ProjectSigns {
        if isXcodeMade { return [.xcode, .swift] }
        return switch name {
        case "node_modules", ".next": .node
        case ".build": .swift
        case "build": [.xcode, .gradle, .cmake, .node, .python]
        case "dist": [.node, .python]
        case "target": [.rust, .maven]
        case "DerivedData": .xcode
        case "Pods": .pods
        case ".venv", "venv": .python
        default: []
        }
    }

    /// How it is made again, when everything in it is what that tool makes. `around` is what the folders above say too.
    static func madeBy(_ name: String, _ contents: [String], beside: ProjectSigns, around: ProjectSigns, project: String) -> String? {
        let all = contents.filter { $0 != ".DS_Store" }
        func has(_ names: String...) -> Bool { names.contains(where: all.contains) }
        func only(_ known: Set<String>, _ endings: [String] = []) -> Bool { all.allSatisfy { one in known.contains(one) || endings.contains { one.hasSuffix($0) } } }
        let locks = beside.isDisjoint(with: .locks) ? around : beside
        let packages = locks.contains(.pnpm) ? "pnpm" : locks.contains(.yarn) ? "yarn" : locks.contains(.bun) ? "bun" : "npm"
        // By what is in it, since these have any name.
        let xcode: Set<String> = ["Build", "Logs", "SourcePackages", "TestResults", "Index", "info.plist", "scm.plist", "SDKExplicitPrecompiledModules", "SwiftExplicitPrecompiledModules", "ExplicitPrecompiledModules"]
        // Anyone can name a folder so that Spotlight leaves it out, so only those that Xcode has.
        let kept = Set(["ModuleCache", "Intermediates", "SDKStatCaches", "CompilationCache", "Index", "SymbolCache"].map { $0 + ".noindex" })
        if has("ModuleCache.noindex"), only(xcode.union(kept)) { return "Building \(project) in Xcode" }
        switch name {
        case "node_modules" where beside.contains(.node):
            return has(".package-lock.json", ".modules.yaml", ".pnpm", ".yarn-integrity", ".yarn-state.yml", ".bun", ".bin") ? packages + " install" : nil
        case ".next" where beside.contains(.node):
            return has("cache", "server", "static") && only(["cache", "server", "static", "types", "BUILD_ID", "trace", "trace-build", "diagnostics", "dev", "build", "standalone", "turbopack", "lock"], [".json", ".js"]) ? "next build" : nil
        case ".build" where beside.contains(.swift):
            return has("workspace-state.json", "debug", "release") && only(["checkouts", "artifacts", "repositories", "registry", "prebuilts", "plugins", "debug", "release", "index-build", ".lock", "CACHEDIR.TAG", "manifest.pif", "out", ".buildSystem_debug", ".buildSystem_release"], [".json", ".yaml", ".db", "-macosx", "-linux-gnu", "-ios", ".lock"]) ? "swift build" : nil
        case "build" where beside.contains(.xcode) && has("Intermediates.noindex", "Products", "XCBuildData"):
            return only(kept.union(["Products", "XCBuildData"]), [".build"]) ? "Building \(project) in Xcode" : nil
        case "build" where beside.contains(.gradle):
            return has("intermediates", "classes", "libs", "outputs", "tmp") && only(["intermediates", "classes", "libs", "outputs", "tmp", "generated", "kotlin", "resources", "reports", "test-results", "distributions", "scripts", "cache", "caches"]) ? "gradle build" : nil
        case "target" where beside.contains(.rust):
            return has("CACHEDIR.TAG", ".rustc_info.json") && only(["CACHEDIR.TAG", ".rustc_info.json", "debug", "release", "doc", "tmp", "package", "flycheck0"], ["-darwin", "-gnu", "-musl", "-msvc", "-ios", "-ios-sim", "-unknown"]) ? "cargo build" : nil
        case "target" where beside.contains(.maven):
            return has("classes", "maven-status") && only(["classes", "test-classes", "maven-status", "maven-archiver", "generated-sources", "generated-test-sources", "surefire-reports", "site"], [".jar", ".war", ".jar.original"]) ? "mvn package" : nil
        case "Pods" where beside.contains(.pods): return has("Manifest.lock") ? "pod install" : nil
        case ".venv", "venv":
            guard has("pyvenv.cfg"), only(["pyvenv.cfg", "bin", "lib", "lib64", "include", "share", "etc", ".gitignore", ".lock", "CACHEDIR.TAG"]) else { return nil }
            return beside.contains(.uv) ? "uv sync" : beside.contains(.poetry) ? "poetry install" : beside.contains(.requirements) ? "pip install -r requirements.txt" : nil
        // Not of a dist folder, where older versions stay that nothing makes again, nor of one of CMake, whose settings are only in it.
        default: return nil
        }
    }

    static func reason(beside: ProjectSigns, isIgnored: Bool) -> String {
        let names: [(ProjectSigns, String)] = [
            (.xcode, "an Xcode project"), (.swift, "a Swift package"), (.node, "a package.json"), (.rust, "a Rust project"), (.maven, "a Maven project"), (.gradle, "a Gradle project"),
            (.cmake, "a CMake project"), (.pods, "a Podfile"), (.python, "a Python project"),
        ]
        let place = names.first { beside.contains($0.0) }?.1
        guard isIgnored else { return place.map { "Next to " + $0 } ?? "" }
        return place.map { "Not in Git, and next to " + $0 } ?? "Not in Git"
    }
}

extension SpaceWeigher {
    /// Folders that only Git can tell are left behind, with the folder of their project when that is in here.
    public func unsureOfGit() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return candidates.keys.filter { isThere($0) && isInGit($0) && !asked.contains($0) && judge($0).madeBy == nil }.map(path)
    }

    /// These of them the project's Git leaves out. It is not asked about any of them again.
    public func leftOut(_ paths: some Sequence<String>, of asked: some Sequence<String> = []) {
        lock.lock()
        defer { lock.unlock() }
        ignored.formUnion(paths.compactMap(find))
        self.asked.formUnion(ignored)
        self.asked.formUnion(asked.compactMap(find))
    }

    private func isInGit(_ index: Int32) -> Bool {
        var up = nodes[Int(index)].parent
        while up >= 0 {
            if nodes[Int(up)].signs.contains(.git) { return true }
            up = nodes[Int(up)].parent
        }
        return around.contains(.git)
    }

    private func judge(_ index: Int32) -> (madeBy: String?, reason: String, isListed: Bool) {
        let node = nodes[Int(index)]
        let isXcodeMade = node.signs.contains(.xcodeMade)
        let parent = node.parent
        let (signs, project) = parent < 0 ? (ProjectSigns(), "") : (nodes[Int(parent)].signs, parent == 0 ? (root as NSString).lastPathComponent : nodes[Int(parent)].name)
        // The nearest folder that says how packages are installed.
        var (above, up) = (signs, parent)
        while up > 0, above.isDisjoint(with: .locks), !nodes[Int(up)].signs.contains(.git) {
            up = nodes[Int(up)].parent
            above.formUnion(nodes[Int(up)].signs)
        }
        if up == 0, above.isDisjoint(with: .locks), !nodes[0].signs.contains(.git) { above.formUnion(around) }
        let beside = signs.intersection(BuildFolder.tools(node.name, isXcodeMade: isXcodeMade))
        let isIgnored = ignored.contains(index)
        let madeBy = BuildFolder.madeBy(node.name, candidates[index] ?? [], beside: signs, around: above, project: project)
        // In a project with Git, a folder that no tool can be told from may well be someone's own work.
        let isListed = isIgnored || !beside.isEmpty && (madeBy != nil || !isInGit(index))
        return (madeBy, BuildFolder.reason(beside: beside, isIgnored: isIgnored), isListed)
    }

    /// Parts of an app, of what an app installed for itself or of an installed package are not a project's.
    private func isAnApps(_ index: Int32) -> Bool {
        var up = nodes[Int(index)].parent
        let isInGit = isInGit(index)
        while up > 0 {
            let name = nodes[Int(up)].name
            if IndexRules.isPackage(name) || !isInGit && (name.hasPrefix(".") || name == "Library") { return true }
            up = nodes[Int(up)].parent
        }
        return root.split(separator: "/").contains { $0 == "node_modules" || IndexRules.isPackage(String($0)) || !isInGit && ($0.hasPrefix(".") || $0 == "Library") }
    }

    /// Every one below a folder, the largest first. One in another is part of that.
    public func buildFolders(in folder: String) -> [BuildFolder]? {
        lock.lock()
        defer { lock.unlock() }
        guard let top = find(folder) else { return nil }
        let sums = known
        var listed: [Int32: (madeBy: String?, reason: String)] = [:]
        for index in candidates.keys where isThere(index) && !isAnApps(index) {
            let (madeBy, reason, isListed) = judge(index)
            if isListed { listed[index] = (madeBy, reason) }
        }
        return listed.compactMap { index, found in
            guard index != top, isIn(top, index) else { return nil }
            var up = nodes[Int(index)].parent
            while up >= 0 {
                if listed[up] != nil, up != top, isIn(top, up) { return nil }
                up = nodes[Int(up)].parent
            }
            let parent = nodes[Int(index)].parent
            return BuildFolder(path: path(index), weight: weight(index, sums), project: path(parent), madeBy: found.madeBy, reason: found.reason, projectChanged: weight(parent, sums).changed)
        }.filter { $0.weight.bytes > 0 || !$0.weight.isDone }.sorted { ($1.weight.bytes, $0.path) < ($0.weight.bytes, $1.path) }
    }
}
