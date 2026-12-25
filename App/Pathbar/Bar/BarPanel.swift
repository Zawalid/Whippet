import AppKit

/// The floating window of the bar. Non-activating, so Finder stays the active app and gets focus back on close.
final class BarPanel: NSPanel {
    var keyHandler: ((BarKey) -> Void)?

    init(size: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposing, let key = key(for: event) {
            keyHandler?(key)
            return
        }
        super.sendEvent(event)
    }

    /// AppKit offers Command keys here before `sendEvent`. An app with no menu bar also has no Edit menu to carry
    /// the editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !isComposing, let key = key(for: event) {
            keyHandler?(key)
            return true
        }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let action: Selector? = switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("x", .command): #selector(NSText.cut(_:))
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("a", .command): #selector(NSText.selectAll(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private var isComposing: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private func key(for event: NSEvent) -> BarKey? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, flags) {
        case (53, []): return .close
        case (36, []), (76, []): return .run
        case (48, []): return .complete
        case (125, []): return .move(1)
        case (126, []): return .move(-1)
        case (45, .control): return .move(1)
        case (35, .control): return .move(-1)
        case (126, .command): return .up
        default: break
        }
        // By character, so it follows the keyboard layout.
        if flags == .command, event.charactersIgnoringModifiers == "," { return .settings }
        guard event.charactersIgnoringModifiers?.lowercased() == "c" else { return nil }
        switch flags {
        case [.command, .shift]: return .copy(.quoted)
        case [.command, .option]: return .copy(.fromProject)
        // With part of the text selected, Command-C copies that part.
        case .command: return hasPartialSelection ? nil : .copy(.plain)
        default: return nil
        }
    }

    private var hasPartialSelection: Bool {
        guard let editor = firstResponder as? NSTextView else { return false }
        let length = editor.selectedRange().length
        return length > 0 && length < (editor.string as NSString).length
    }
}
