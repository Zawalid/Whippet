import AppKit
import PathbarCore
import SwiftUI

/// Click, then press the new shortcut. Escape cancels.
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut
    @State private var monitor: Any?
    @State private var window: NSWindow?

    var body: some View {
        Button(monitor == nil ? shortcut.display : "Press keys…") {
            monitor == nil ? start() : stop()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .frame(minWidth: 92, minHeight: 28)
        .background(Theme.chip, in: Capsule())
        .contentShape(Capsule())
        .onDisappear { stop() }
        // Clicking away or closing the window ends recording; the view itself stays alive.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if note.object as? NSWindow === window { stop() }
        }
    }

    private func start() {
        window = NSApp.keyWindow
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === window else { return event }
            let flags = event.modifierFlags
            if event.keyCode == 53 {
                stop()
            } else if !flags.intersection([.command, .option, .control]).isEmpty {
                var modifiers: UInt32 = 0
                if flags.contains(.command) { modifiers |= Shortcut.command }
                if flags.contains(.shift) { modifiers |= Shortcut.shift }
                if flags.contains(.option) { modifiers |= Shortcut.option }
                if flags.contains(.control) { modifiers |= Shortcut.control }
                shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: label(event))
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func label(_ event: NSEvent) -> String {
        let named: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        return named[event.keyCode] ?? (event.characters(byApplyingModifiers: []) ?? "?").uppercased()
    }
}
