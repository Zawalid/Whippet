import AppKit
import SwiftUI

/// The icon in the menu bar. A click opens the panel, a right-click the plain menu.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    let model: MenuBarModel
    /// None in checks, where it would push the other icons aside.
    private let item = Unseen.isOn ? nil : NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    /// What the panel hangs from then.
    private lazy var stand = NSPanel(contentRect: NSRect(x: 200, y: 600, width: 24, height: 24), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let popover = NSPopover()
    private let menu: NSMenu
    private var monitors: [Any] = []
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    init(model: MenuBarModel, menu: NSMenu) {
        (self.model, self.menu) = (model, menu)
        super.init()
        model.close = { [weak self] in self?.close() }
        item?.button?.image = Self.glyph()
        item?.button?.setAccessibilityLabel("Whippet")
        item?.button?.target = self
        item?.button?.action = #selector(clicked)
        item?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            close()
            item?.menu = menu
            item?.button?.performClick(nil)
            item?.menu = nil
        } else if popover.isShown {
            close()
        } else {
            show()
        }
    }

    func show() {
        if Unseen.isOn { stand.present() }
        guard let button = item?.button ?? stand.contentView else { return }
        // Closing Settings hides the app.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        model.refresh()
        let host = NSHostingController(rootView: MenuBarView(model: model))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        // It would take the menu bar's, which is dark over a dark wallpaper.
        popover.appearance = NSApp.effectiveAppearance
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if Unseen.isOn {
            host.view.window?.alphaValue = 0
            host.view.window?.ignoresMouseEvents = true
            // What the person does meanwhile is not meant for it.
            return
        }
        host.view.window?.makeKey()
        // A panel of an app that is not in front is not told about clicks elsewhere.
        let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeFromOutside() }
        }
        // Command-Tab, another Space, or Whippet's own settings.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(.default, NSWindow.didBecomeKeyNotification)
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.close() }
            return nil
        }
        monitors = [outside, escape].compactMap { $0 }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let window = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                if let window, let own = self?.window, window == ObjectIdentifier(own) { return }
                self?.closeFromOutside()
            }
        }
        observers.append((center, token))
    }

    /// A click on the icon itself is for `clicked`, which would open the panel again if it were closed already.
    private func closeFromOutside() {
        if item?.button?.window?.frame.contains(NSEvent.mouseLocation) == true, NSEvent.pressedMouseButtons != 0 { return }
        close()
    }

    func close() {
        if popover.isShown { popover.close() }
    }

    var window: NSWindow? { popover.isShown ? popover.contentViewController?.view.window : nil }

    func popoverDidClose(_ notification: Notification) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach { $0.center.removeObserver($0.token) }
        observers = []
        popover.contentViewController = nil
    }

    /// The dog of the app's icon.
    private static func glyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            func path(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
                let path = NSBezierPath()
                for (index, point) in points.enumerated() {
                    let place = NSPoint(x: point.0, y: point.1)
                    if index == 0 { path.move(to: place) } else { path.line(to: place) }
                }
                return path
            }
            // Without its folds.
            let dog = path([(7.4, 1.4), (11.4, 3.3), (17.6, 6.1), (18.8, 6.8), (18.1, 8), (17.3, 8.3), (10.2, 10.4), (11.4, 17), (2.4, 17), (4.7, 10.2), (4.7, 6.35), (0.9, 7.1), (3.9, 3)])
            dog.close()
            NSColor.black.set()
            dog.fill()
            // The ear apart from the head, and the eye.
            NSGraphicsContext.current?.compositingOperation = .clear
            let ear = path([(7.7, 0.3), (6.2, 6.4), (3.4, 7)])
            ear.lineWidth = 1.1
            ear.stroke()
            NSBezierPath(ovalIn: NSRect(x: 9.6, y: 4.1, width: 1.6, height: 1.6)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
