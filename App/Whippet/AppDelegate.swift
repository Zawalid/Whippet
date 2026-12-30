import AppKit
import FileIndex
import Inside
import WhippetCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences: Preferences
    private let search: SearchService
    private let inside: InsideService
    private let usage: UsageStore
    private let launcher: LauncherController
    private let layout: PanelLayout
    private let templates: String
    private let check: Check?
    private let finderMenu: FinderMenuService
    private var statusItem: StatusItemController?
    private var settings: SettingsWindow?
    private var welcome: SettingsWindow?
    private var hotKeys: HotKeys?

    override init() {
        check = Check(arguments: CommandLine.arguments)
        let home = IndexRules(home: check?.home ?? NSHomeDirectory()).home
        let folder = check?.store ?? URL.applicationSupportDirectory.appending(path: "Whippet")
        if check == nil { Self.bringOver(to: folder) }
        preferences = Preferences(store: check?.defaults ?? .standard)
        layout = PanelLayout(store: check?.defaults ?? .standard)
        // Nothing kept only in the cloud is brought in, also by the Git this starts. What does download says so itself.
        neverDownload()
        // Without Full Disk Access the folders macOS would ask about are left alone.
        let access = check?.hasAccess ?? FullDiskAccess.isGranted
        let isCheck = check != nil
        inside = InsideService(
            folder: folder, rules: InsideRules(home: home, screenshots: isCheck ? home + "/Pictures/Screenshots" : Self.screenshots(home)),
            isOn: check?.looksInside ?? preferences.looksInside, hasPower: { isCheck || InsideService.hasPower() })
        search = SearchService(
            rules: IndexRules(home: home, skipped: Set(preferences.skipped), cloud: check == nil, protected: access), folder: folder, follow: { [keeper = inside.keeper] change, index in keeper.follow(change, of: index) })
        usage = UsageStore(home: home, folder: folder)
        templates = folder.appending(path: "Templates").path(percentEncoded: false)
        launcher = LauncherController(model: LauncherModel(home: home, search: search, inside: inside, usage: usage, templatesFolder: templates, layout: layout, hasAccess: access), usage: usage)
        finderMenu = FinderMenuService(launcher: launcher, templatesFolder: templates)
        super.init()
    }

    /// Once, from the app's earlier name.
    private static func bringOver(to folder: URL) {
        guard EarlierName.bring(from: URL.applicationSupportDirectory.appending(path: EarlierName.folder), to: folder), let name = Bundle.main.bundleIdentifier else { return }
        let settings = UserDefaults.standard
        for (key, value) in EarlierName.settings(settings.persistentDomain(forName: EarlierName.settings) ?? [:], under: settings.persistentDomain(forName: name) ?? [:]) { settings.set(value, forKey: key) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = launcher.model
        model.commands = { [preferences] in preferences.commands }
        model.copiesFromProject = { [preferences] in preferences.copiesFromProject }
        model.isNewest = { [preferences, home = model.home] in preferences.isNewestFirst($0, home: home) }
        model.setNewest = { [preferences] in preferences.setNewestFirst($0, $1) }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.opensInFront = { [preferences] in preferences.opensFrontProject }
        inside.changed = { [weak model] in model?.insideChanged() }
        search.changed = { [weak model] in model?.indexChanged() }
        preferences.changed = { [weak self] in self?.preferencesChanged() }
        preferences.menuChanged = { [finderMenu, preferences] in finderMenu.use(commands: preferences.commands, parts: preferences.menuParts) }
        preferences.menuChanged()
        if let check { return check.run(launcher, search, finderMenu.desk, showSettings: { [weak self] in self?.showSettings() }, showWelcome: { [weak self] in self?.showWelcome() }, menuBar: makeStatusItem) }

        model.checksAccess = { FullDiskAccess.isGranted }
        // Only here: a check never looks at what the owner has open.
        model.findFront = { [weak model] asked in
            guard let model else { return false }
            return FrontService.look(home: model.home, rules: model.search.rules, hasAccess: model.hasFullDiskAccess) { model.frontFound($0, asked: asked) }
        }
        model.arrivalFolders = { [home = model.home] in Self.arrivalFolders(home) }
        statusItem = makeStatusItem()
        hotKeys = HotKeys { [weak self] in self?.pressed($0) }
        preferences.shortcutsChanged = { [weak self] in self?.updateHotKeys() }
        updateHotKeys()
        finderMenu.start()
        // The first reading takes a tenth of a second, which the first opening must not wait for.
        DispatchQueue.main.async { _ = Keyboards.enabled() }
        if !preferences.askedFullDiskAccess, !FullDiskAccess.isGranted {
            preferences.askedFullDiskAccess = true
            showWelcome()
        }
    }

    /// A copy under way is stopped first, which takes a moment, so that nothing half done stays behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = launcher.model
        guard model.work != nil, let stop = model.stopWork else { return .terminateNow }
        model.workEnded = { NSApp.reply(toApplicationShouldTerminate: true) }
        stop()
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        usage.save(now: true)
        search.stop()
        inside.stop()
    }

    /// Opening the app again (from Applications or Spotlight) shows settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Where new things land, and where macOS saves screenshots.
    private static func arrivalFolders(_ home: String) -> [String] {
        var folders = ["Desktop", "Documents", "Downloads"].map { home + "/" + $0 }
        if let path = screenshots(home), !folders.contains(path) { folders.append(path) }
        return folders
    }

    private static func screenshots(_ home: String) -> String? {
        guard let saved = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String else { return home + "/Desktop" }
        let path = PathInput.absolute(saved, folder: nil, home: home) ?? saved
        // A drive that is not connected may take long to answer.
        return path.hasPrefix("/Volumes/") ? nil : path
    }

    private func updateHotKeys() {
        let isRecording = preferences.recordingShortcut != nil
        let refused = hotKeys?.use(isRecording ? [] : ShortcutList.usable(preferences.shortcuts)) ?? []
        if !isRecording { preferences.refusedShortcuts = refused }
    }

    // MARK: Shortcuts

    private func pressed(_ action: SavedShortcut.Action) {
        statusItem?.close()
        switch action {
        case .open: launcher.toggle()
        case .folder(let path): launcher.open(in: path)
        case .warp: onFinder { _, item in .run(CommandList.warp, [item]) }
        case .command(let id):
            guard let saved = preferences.savedCommands.first(where: { $0.id == id }),
                let command = CommandList.commands(preferences.savedCommands, name: Opener.appName).first(where: { $0.word == saved.word.trimmingCharacters(in: .whitespaces) })
            else { return say("This command is not finished. Open Settings to change it.") }
            onFinder { _, item in .run(command, [item]) }
        case .newFile:
            onFinder { folder, item in .new(folder: ActedOn.newFile(folder: folder, selection: item.path, isFolder: item.isFolder), template: nil, ending: "txt") }
        case .copyPath:
            let (fromProject, home) = (preferences.copiesFromProject, launcher.model.home)
            onFinder { _, item in .copy(PathForms.copied(item.path, fromProject: fromProject, home: home) { exists($0 + "/.git") }) }
        }
    }

    /// Acts on what is selected in Finder, or on the folder its front window shows.
    private func onFinder(_ action: @escaping @Sendable (_ folder: String, _ item: FinderMenu.Item) -> FinderMenu.Action) {
        guard FinderBridge.isInFront else { return say("This shortcut acts on what Finder shows, and Finder is not in front.") }
        Task {
            do {
                let context = try await FinderBridge.context()
                guard let folder = context.folder else { throw OpenError("This Finder window does not show a folder.") }
                // Asking the disk can take a while, and so can looking for .git.
                let chosen = await Task.detached { action(folder, context.selection.map { FinderMenu.Item(path: $0, isFolder: isFolder($0)) } ?? .init(path: folder, isFolder: true)) }.value
                launcher.close()
                finderMenu.perform(chosen)
            } catch {
                launcher.open(overFinder: false)
                launcher.model.report(error)
            }
        }
    }

    private func say(_ text: String) {
        launcher.open(overFinder: false)
        launcher.model.setNotice(Notice(text: text))
    }

    private func preferencesChanged() {
        let old = search.rules
        search.use(IndexRules(home: old.home, skipped: Set(preferences.skipped), cloud: old.cloud, protected: old.protected))
    }

    // MARK: Menu bar

    private func makeStatusItem() -> StatusItemController {
        let menu = NSMenu()
        menu.addItem(entry("Open Whippet", #selector(openLauncher)))
        menu.addItem(entry("Open Warp in the Finder folder", #selector(openWarp)))
        menu.addItem(.separator())
        menu.addItem(entry("Settings…", #selector(showSettings)))
        menu.addItem(entry("Quit Whippet", #selector(quit)))
        let model = MenuBarModel(launcher: launcher, search: search, shortcut: { [preferences] in preferences.openShortcut })
        model.openSettings = { [weak self] in self?.showSettings() }
        return StatusItemController(model: model, menu: menu)
    }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openLauncher() { launcher.open() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openWarp() {
        Task {
            do {
                let context = try await FinderBridge.context()
                guard let folder = context.folder else { throw OpenError("This Finder window does not show a folder.") }
                launcher.close()
                try await Opener.run(CommandList.warp, path: folder, isFolder: true)
            } catch {
                launcher.open(overFinder: false)
                launcher.model.report(error)
            }
        }
    }

    @objc private func showSettings() {
        launcher.close()
        if settings == nil {
            settings = SettingsWindow(size: NSSize(width: 560, height: 680), view: SettingsView(preferences: preferences, layout: layout, search: search, inside: inside, templates: templates, home: launcher.model.home))
        }
        settings?.present()
    }

    private func showWelcome() {
        let window = SettingsWindow(
            size: NSSize(width: 460, height: 410),
            view: WelcomeView(keys: (preferences.openShortcut ?? .openWhippet).keys, changeKeys: { [weak self] in
                self?.welcome?.close()
                self?.showSettings()
            }) { [weak self] in self?.welcome?.close() })
        welcome = window
        window.present()
    }
}
