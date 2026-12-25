import AppKit
import PathbarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private lazy var bar = BarController(preferences: preferences) { [weak self] in self?.showSettings() }
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindow?
    private var welcome: SettingsWindow?
    private var barHotKey: HotKey?
    private var warpHotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let demo = Demo(arguments: CommandLine.arguments) {
            demo.run(bar: bar, preferences: preferences)
            return
        }
        makeStatusItem()
        barHotKey = HotKey { [weak self] in self?.bar.toggle() }
        warpHotKey = HotKey { [weak self] in self?.bar.openWarpHere() }
        preferences.changed = { [weak self] in self?.updateHotKeys() }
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

    /// Opening the app again (from Applications or Spotlight) shows settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// The shortcuts exist only while Finder is in front, so no other app loses them.
    private func updateHotKeys() {
        let inFinder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        if inFinder {
            preferences.barShortcutRefused = barHotKey?.register(preferences.barShortcut) == false
            preferences.warpShortcutRefused = warpHotKey?.register(preferences.warpShortcut) == false
        } else {
            barHotKey?.unregister()
            warpHotKey?.unregister()
        }
    }

    // MARK: Menu bar

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.glyph()
        item.button?.setAccessibilityLabel("Pathbar")
        let menu = NSMenu()
        menu.addItem(entry("Open address bar", #selector(openBar)))
        menu.addItem(entry("Copy path", #selector(copyPath)))
        menu.addItem(entry("Open Warp", #selector(openWarp)))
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

    /// A capsule with a slash, as in the mockup.
    private static func glyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let path = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 4, width: 15, height: 10), xRadius: 5, yRadius: 5)
            path.move(to: NSPoint(x: 7.5, y: 6.5))
            path.line(to: NSPoint(x: 10.5, y: 11.5))
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func openBar() { bar.open() }
    @objc private func copyPath() { bar.copyCurrentPath() }
    @objc private func openWarp() { bar.openWarpHere() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showSettings() {
        bar.close()
        if settings == nil { settings = SettingsWindow(size: NSSize(width: 560, height: 660), view: SettingsView(preferences: preferences)) }
        settings?.present()
    }

    private func showWelcome() {
        let window = SettingsWindow(size: NSSize(width: 460, height: 300), view: WelcomeView { [weak self] in self?.welcome?.close() })
        welcome = window
        window.present()
    }
}
