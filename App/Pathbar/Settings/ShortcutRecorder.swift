import AppKit
import PathbarCore
import SwiftUI

/// Click, then press the new shortcut. Escape cancels, and Delete leaves it without keys.
struct ShortcutRecorder: View {
    let id: SavedShortcut.ID
    @Binding var shortcut: Shortcut?
    /// The one recorder that is listening.
    @Binding var recording: SavedShortcut.ID?
    @State private var monitor: Any?
    @State private var window: NSWindow?

    var body: some View {
        Button(recording == id ? "Press keys…" : shortcut?.display ?? "Not set") { recording = recording == id ? nil : id }
        .buttonStyle(.plain)
        .foregroundStyle(shortcut == nil || recording == id ? Theme.text3 : Theme.text)
        .help("Click, then press the keys. Delete leaves it without.")
        .padding(.horizontal, 14)
        .frame(minWidth: 92, minHeight: 28)
        .background(Theme.chip, in: Capsule())
        .contentShape(Capsule())
        .onChange(of: recording) { recording == id ? start() : stop() }
        .onDisappear { cancel() }
        // Clicking away or closing the window ends recording; the view itself stays alive.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if note.object as? NSWindow === window { cancel() }
        }
    }

    private func start() {
        stop()
        window = NSApp.keyWindow
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === window else { return event }
            let flags = event.modifierFlags
            if event.keyCode == 53 {
                cancel()
            } else if event.keyCode == 51, flags.intersection([.command, .option, .control, .shift]).isEmpty {
                shortcut = nil
                cancel()
            } else if !flags.intersection([.command, .option, .control]).isEmpty {
                var modifiers: UInt32 = 0
                if flags.contains(.command) { modifiers |= Shortcut.command }
                if flags.contains(.shift) { modifiers |= Shortcut.shift }
                if flags.contains(.option) { modifiers |= Shortcut.option }
                if flags.contains(.control) { modifiers |= Shortcut.control }
                shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: label(event))
                cancel()
            }
            return nil
        }
    }

    private func cancel() {
        if recording == id { recording = nil }
        stop()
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
