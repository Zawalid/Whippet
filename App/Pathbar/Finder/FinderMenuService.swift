import AppKit
import FileIndex
import FinderLink
import PathbarCore
import Synchronization

/// Pathbar's part of Finder's right-click menu: the extension asks what to offer, and says what was chosen.
@MainActor
final class FinderMenuService {
    let desk: MenuDesk
    private let launcher: LauncherController
    private var server: LinkServer?

    init(launcher: LauncherController, templatesFolder: String) {
        self.launcher = launcher
        desk = MenuDesk(home: launcher.model.home, templatesFolder: templatesFolder)
        desk.perform.withLock { $0 = { [weak self] in self?.perform($0) } }
    }

    /// The name is in the Info.plist of the app and of the extension. An earlier Pathbar may still be quitting.
    func start() {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "PathbarPort") as? String else { return }
        Task {
            while server == nil {
                server = LinkServer(name: name) { [desk] in desk.answer($0) }
                if server == nil { try? await Task.sleep(for: .seconds(2)) }
            }
        }
    }

    func use(commands: [Command], parts: FinderMenu.Parts) {
        desk.state.withLock { ($0.commands, $0.parts) = (commands, parts) }
        let desk = desk
        Task.detached(priority: .utility) { desk.drawIcons(for: commands) }
    }

    private func perform(_ action: FinderMenu.Action) {
        let model = launcher.model, outside = model.outside
        func record(_ path: String, isFolder: Bool) {
            model.usage.value.record(path, isFolder: isFolder, opened: true, typed: "")
            model.usage.save()
        }
        switch action {
        case .copy(let text): outside.copy(.text(text))
        case .new(let folder, let template, let ending):
            Task {
                let make = outside.makeUntitled
                let result = await Task.detached { () -> Result<String, NewFile.Failure> in
                    do throws(NewFile.Failure) { return .success(try make(folder, ending, template)) } catch { return .failure(error) }
                }.value
                switch result {
                case .success(let path):
                    record(path, isFolder: false)
                    outside.select(path)
                case .failure(let failure): say(Notice(text: LauncherModel.reason(failure, "The file")))
                }
            }
        case .run(let command, let items):
            Task {
                do {
                    if items.count > 1, case .app(let bundleID) = command.target {
                        try await outside.openAll(items.map(\.path), bundleID)
                    } else if let item = items.first {
                        try await outside.run(command, item.path, item.isFolder)
                    }
                    for item in items { record(item.path, isFolder: item.isFolder) }
                } catch {
                    say(Notice(text: error.localizedDescription))
                }
            }
        }
    }

    /// Finder's menu is gone by now, so what went wrong is said in the panel.
    private func say(_ notice: Notice) {
        launcher.open(overFinder: false)
        launcher.model.setNotice(notice)
    }
}

/// Answers on the channel's own queue, never on the main thread, so a busy Pathbar does not hold up Finder.
final class MenuDesk: Sendable {
    struct State: Sendable {
        var commands: [Command] = []
        var parts = FinderMenu.Parts.all
        /// By the app's bundle id, drawn ahead so that no menu waits for one.
        var icons: [String: Data] = [:]
        /// The last few menus. A choice is good for one of these, once.
        var offered: [(menu: String, actions: [FinderMenu.Action])] = []
    }

    let state = Mutex(State())
    let perform = Mutex<@MainActor @Sendable (FinderMenu.Action) -> Void>({ _ in })
    private let home: String
    private let templatesFolder: String

    init(home: String, templatesFolder: String) {
        (self.home, self.templatesFolder) = (home, templatesFolder)
    }

    func drawIcons(for commands: [Command]) {
        let apps = commands.map { command in if case .app(let bundleID) = command.target { bundleID } else { WarpLink.bundleID } }
        for app in Set(apps) where state.withLock({ $0.icons[app] == nil }) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app),
                let icon = MenuImage.icon(NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))) else { continue }
            state.withLock { $0.icons[app] = icon }
        }
    }

    func answer(_ data: Data) -> Data? {
        switch try? JSONDecoder().decode(MenuMessage.self, from: data) {
        case .ask(let question): return offer(question).flatMap { try? JSONEncoder().encode($0) }
        case .choose(let menu, let choice):
            let action = state.withLock { state -> FinderMenu.Action? in
                guard let index = state.offered.firstIndex(where: { $0.menu == menu }) else { return nil }
                let actions = state.offered.remove(at: index).actions
                return actions.indices.contains(choice) ? actions[choice] : nil
            }
            if let action {
                let perform = perform.withLock { $0 }
                DispatchQueue.main.async { perform(action) }
            }
            return nil
        case nil: return nil
        }
    }

    /// Nil when the disk does not answer in time.
    private func offer(_ question: MenuQuestion) -> MenuAnswer? {
        let done = DispatchSemaphore(value: 0), result = Shared<FinderMenu?>(nil)
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            let menu = menu(for: question)
            result.value.withLock { $0 = menu }
            done.signal()
        }
        guard done.wait(timeout: .now() + 0.2) == .success, let menu = result.value.withLock({ $0 }), !menu.entries.isEmpty else { return nil }
        let id = UUID().uuidString
        let icons = state.withLock {
            $0.offered.append((id, menu.actions))
            if $0.offered.count > 8 { $0.offered.removeFirst() }
            return $0.icons
        }
        func drawn(_ entry: MenuEntry) -> MenuEntry {
            var entry = entry
            if case .app(let bundleID) = entry.icon { entry.icon = icons[bundleID].map(MenuEntry.Icon.picture) }
            entry.entries = entry.entries.map(drawn)
            return entry
        }
        return MenuAnswer(menu: id, entries: menu.entries.map(drawn))
    }

    private func menu(for question: MenuQuestion) -> FinderMenu {
        let (commands, parts) = state.withLock { ($0.commands, $0.parts) }
        func plain(_ path: String) -> String { path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path }
        func isDirectory(_ path: String) -> Bool {
            var info = stat()
            return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
        }
        let items = question.items.map { item in
            let path = plain(item)
            return FinderMenu.Item(path: path, isFolder: isDirectory(path) && !IndexRules.isPackage((path as NSString).lastPathComponent))
        }
        // Many items are mostly in the same few folders.
        var git: [String: Bool] = [:]
        func hasGit(_ folder: String) -> Bool {
            if let known = git[folder] { return known }
            git[folder] = exists(folder + "/.git")
            return git[folder]!
        }
        return FinderMenu(
            // A window can also show a saved search, which is a file.
            folder: question.folder.map(plain).flatMap { isDirectory($0) ? $0 : nil }, items: items, isBackground: question.isBackground, parts: parts, commands: commands,
            templates: parts.contains(.newFile) ? NewFile.templates(in: templatesFolder) : [], home: home, hasGit: hasGit)
    }
}

private final class Shared<T: Sendable>: Sendable {
    let value: Mutex<T>
    init(_ value: sending T) { self.value = Mutex(value) }
}
