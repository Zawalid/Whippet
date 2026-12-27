import AppKit
import PathbarCore
import UniformTypeIdentifiers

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

    private nonisolated static func editor(of path: String) -> (id: String, url: URL)? {
        guard let url = NSWorkspace.shared.urlForApplication(toOpen: URL(filePath: path)), let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        return (id, url)
    }

    nonisolated static func goesToLine(_ path: String) -> Bool { editor(of: path).map { EditorLine.command($0.id, app: "", file: path, line: 1) != nil } ?? false }

    /// A script often belongs to a terminal, which would run it. So it is only an app that is known to be an editor, or
    /// the one for plain text.
    nonisolated static func editor(ofScript path: String) -> (name: String, url: URL)? {
        let own = editor(of: path).flatMap { EditorLine.command($0.id, app: "", file: "/", line: 1) == nil ? nil : $0.url }
        return (own ?? NSWorkspace.shared.urlForApplication(toOpen: .plainText)).map { ($0.deletingPathExtension().lastPathComponent, $0) }
    }

    static func edit(_ path: String, line: Int?, with app: URL) async throws {
        try await open(path, with: app)
        if let line, let id = Bundle(url: app)?.bundleIdentifier { go(to: line, in: path, (id, app)) }
    }

    /// The app opens the file as always, and is then told the line. When that fails the file is still open.
    static func open(_ path: String, at line: Int) async throws {
        guard let editor = editor(of: path) else { return try await open(path) }
        try await open(path, with: editor.url)
        go(to: line, in: path, editor)
    }

    private static func go(to line: Int, in path: String, _ editor: (id: String, url: URL)) {
        guard let command = EditorLine.command(editor.id, app: editor.url.path(percentEncoded: false).replacing(/\/$/, with: ""), file: path, line: line) else { return }
        let process = Process()
        (process.executableURL, process.arguments) = (URL(filePath: command.program), command.words)
        let own = ProcessInfo.processInfo.environment
        process.environment = own.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "SHELL", "LANG"].contains($0.key) }.merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try? process.run()
    }

    static func open(_ paths: [String], bundleID: String) async throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw OpenError("That app is not installed.")
        }
        _ = try await NSWorkspace.shared.open(paths.map { URL(filePath: $0) }, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func run(_ command: Command, path: String, isFolder: Bool) async throws {
        switch command.target {
        case .warp:
            let folder = isFolder ? path : PathForms.parent(path) ?? "/"
            guard let link = WarpLink.newTab(path: folder), NSWorkspace.shared.urlForApplication(toOpen: link) != nil else {
                throw OpenError("Warp is not installed.")
            }
            NSWorkspace.shared.open(link)
        case .shell(let line):
            try runInWarp(line, folder: isFolder ? path : PathForms.parent(path) ?? "/", title: command.word)
        case .app(let bundleID):
            try await open([path], bundleID: bundleID)
        }
    }

    /// Each run has a file of its own: with a shared one, a slow Warp could run the command in the folder asked for before.
    static func runInWarp(_ line: String, folder: String, title: String) throws {
        let configs = URL.homeDirectory.appending(path: ".warp/tab_configs")
        let name = "pathbar-" + UUID().uuidString.prefix(8).lowercased()
        guard let link = WarpLink.openTab(named: name), NSWorkspace.shared.urlForApplication(toOpen: link) != nil else {
            throw OpenError("Warp is not installed.")
        }
        guard let text = WarpLink.tab(folder: folder, command: line, title: title) else {
            throw OpenError("Warp cannot run a command in a folder with {{ in its path.")
        }
        let file = configs.appending(path: name + ".toml")
        try FileManager.default.createDirectory(at: configs, withIntermediateDirectories: true)
        removeOldTabs(in: configs)
        try text.write(to: file, atomically: true, encoding: .utf8)
        guard NSWorkspace.shared.open(link) else {
            try? FileManager.default.removeItem(at: file)
            throw OpenError("Warp did not open.")
        }
        // Long enough for Warp to start. Until then it is in Warp's menu of tabs.
        Task {
            try? await Task.sleep(for: .seconds(30))
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Those left when Pathbar was quit within the half minute.
    private static func removeOldTabs(in configs: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: configs, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.lastPathComponent.wholeMatch(of: /pathbar-[0-9a-f]{8}\.toml/) != nil {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date.timeIntervalSinceNow < -60 { try? FileManager.default.removeItem(at: file) }
        }
    }
}
