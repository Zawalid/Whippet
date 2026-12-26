import AppKit
import FileIndex
import PathbarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences: Preferences
    private let search: SearchService
    private let usage: UsageStore
    private let launcher: LauncherController
    private let templates: String
    private let check: Check?
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindow?
    private var welcome: SettingsWindow?
    private var launcherHotKey: HotKey?
    private var warpHotKey: HotKey?

    override init() {
        check = Check(arguments: CommandLine.arguments)
        let home = IndexRules(home: check?.home ?? NSHomeDirectory()).home
        let folder = check?.store ?? URL.applicationSupportDirectory.appending(path: "Pathbar")
        preferences = Preferences(store: check?.defaults ?? .standard)
        // Without Full Disk Access the folders macOS would ask about are left alone.
        let access = check?.hasAccess ?? FullDiskAccess.isGranted
        search = SearchService(rules: IndexRules(home: home, skipped: Set(preferences.skipped), cloud: check == nil, protected: access), folder: folder)
        usage = UsageStore(home: home, folder: folder)
        templates = folder.appending(path: "Templates").path(percentEncoded: false)
        launcher = LauncherController(model: LauncherModel(home: home, search: search, usage: usage, templatesFolder: templates), usage: usage)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = launcher.model
        model.commands = { [preferences] in preferences.commands }
        model.openSettings = { [weak self] in self?.showSettings() }
        search.changed = { [weak model] in model?.indexChanged() }
        preferences.changed = { [weak self] in self?.preferencesChanged() }
        if let check { return check.run(launcher, search, showSettings: { [weak self] in self?.showSettings() }) }

        model.checksAccess = { FullDiskAccess.isGranted }
        makeStatusItem()
        launcherHotKey = HotKey { [weak self] in self?.launcher.toggle() }
        warpHotKey = HotKey { [weak self] in self?.openWarp() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHotKeys() }
        }
        updateHotKeys()
        if !preferences.askedFullDiskAccess, !FullDiskAccess.isGranted {
            preferences.askedFullDiskAccess = true
            showWelcome()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        usage.save(now: true)
        search.stop()
    }

    /// Opening the app again (from Applications or Spotlight) shows settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// The launcher answers everywhere. The Warp shortcut needs a Finder window, so no other app loses it.
    private func updateHotKeys() {
        preferences.launcherShortcutRefused = launcherHotKey?.register(preferences.launcherShortcut) == false
        if FinderBridge.isInFront {
            preferences.warpShortcutRefused = warpHotKey?.register(preferences.warpShortcut) == false
        } else {
            warpHotKey?.unregister()
        }
    }

    private func preferencesChanged() {
        updateHotKeys()
        let old = search.rules
        search.use(IndexRules(home: old.home, skipped: Set(preferences.skipped), cloud: old.cloud, protected: old.protected))
    }

    // MARK: Menu bar

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.glyph()
        item.button?.setAccessibilityLabel("Pathbar")
        let menu = NSMenu()
        menu.addItem(entry("Open Pathbar", #selector(openLauncher)))
        menu.addItem(entry("Open Warp in the Finder folder", #selector(openWarp)))
        menu.addItem(.separator())
        menu.addItem(entry("Settings…", #selector(showSettings)))
        menu.addItem(entry("Quit Pathbar", #selector(quit)))
        item.menu = menu
        statusItem = item
    }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// The same prompt and slash as in the panel.
    private static func glyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 3, y: 4.5))
            path.line(to: NSPoint(x: 7.5, y: 9))
            path.line(to: NSPoint(x: 3, y: 13.5))
            path.move(to: NSPoint(x: 11, y: 14.5))
            path.line(to: NSPoint(x: 14.5, y: 3.5))
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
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
            settings = SettingsWindow(size: NSSize(width: 560, height: 680), view: SettingsView(preferences: preferences, search: search, templates: templates))
        }
        settings?.present()
    }

    private func showWelcome() {
        let window = SettingsWindow(size: NSSize(width: 460, height: 300), view: WelcomeView { [weak self] in self?.welcome?.close() })
        welcome = window
        window.present()
    }
}
