import AppKit

enum LauncherKey: Equatable {
    case close, run, finder, enter, up, editPath, actions, settings, quickLook, copyPath, copyItem
    case erase(isHeld: Bool)
    /// `again` when everything typed is selected already.
    case selectAll(again: Bool)
    case move(Int)
    /// Letters, for the action list's filter.
    case text(String)
    /// Any other key, which only matters to the action list: it keeps them from the field behind it.
    case other
}

extension LauncherKey {
    /// Moving and typing may repeat while a key is held; what acts on an item may not.
    var isChoice: Bool {
        switch self {
        case .move, .erase, .up, .other: false
        // A slash goes into the highlighted folder.
        case .text(let text): text == "/"
        default: true
        }
    }
}

/// The floating window. Non-activating, so the app the person was in stays active and gets its focus back on close.
final class LauncherPanel: NSPanel {
    static let size = NSSize(width: 680, height: 460)

    /// Returns true when the key was used.
    var keyHandler: ((LauncherKey) -> Bool)?
    /// What the field should hold. Drawing catches up later, so it is set right before each key reaches the field.
    var text: (() -> String)?
    /// The text was selected on opening, for typing to replace. The person did not choose it, so Command-C is not for it.
    var isSelectedOnOpening = false

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        title = "Pathbar"
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { isSelectedOnOpening = false }
        if event.type == .keyDown {
            if use(event) { return }
            if let editor = firstResponder as? NSTextView, !editor.hasMarkedText(), let field = editor.delegate as AnyObject? as? FocusField, let text {
                field.hold(text())
            }
        }
        super.sendEvent(event)
    }

    /// AppKit offers Command keys here before `sendEvent`. An app with no menu bar also has no Edit menu to carry
    /// the editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if use(event) { return true }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let action: Selector? = switch (Self.letter(event), flags) {
        case ("x", .command): #selector(NSText.cut(_:))
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func use(_ event: NSEvent) -> Bool {
        // A Return pressed while an input method is composing confirms the text.
        guard (firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        let key = key(for: event) ?? .other
        // A key kept down a moment too long must not count as a second choice.
        if event.isARepeat, key.isChoice { return true }
        let isUsed = keyHandler?(key) == true
        if !isUsed || key == .selectAll(again: true) || key == .editPath || key == .run { isSelectedOnOpening = false }
        if isUsed { return true }
        guard case .selectAll = key else { return false }
        // Control-A too, which would otherwise only move to the start.
        (firstResponder as? NSTextView)?.selectAll(nil)
        return true
    }

    /// The letter on the key with Command held, which is a Latin one on every keyboard layout.
    private static func letter(_ event: NSEvent) -> String {
        (event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers ?? "").lowercased()
    }

    private func key(for event: NSEvent) -> LauncherKey? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, flags) {
        case (53, []): return .close
        case (36, []), (76, []): return .run
        case (36, .command), (76, .command): return .finder
        case (48, []): return .enter
        case (51, []): return .erase(isHeld: event.isARepeat)
        case (125, []), (45, .control): return .move(1)
        case (126, []), (35, .control): return .move(-1)
        case (121, []): return .move(8)
        case (116, []): return .move(-8)
        case (126, .command): return .up
        default: break
        }
        switch (Self.letter(event), flags) {
        case ("l", .command): return .editPath
        case ("a", .command), ("a", .control): return .selectAll(again: isAllSelected)
        case ("k", .command): return .actions
        case (",", .command): return .settings
        case ("y", .command): return .quickLook
        // With text selected, Command-C copies that text.
        case ("c", .command): return hasSelection && !isSelectedOnOpening ? nil : .copyPath
        case ("c", [.command, .shift]): return .copyItem
        default: break
        }
        guard flags.isDisjoint(with: [.command, .control]), let text = event.characters, !text.isEmpty,
            text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        return .text(text)
    }

    private var isAllSelected: Bool {
        guard let editor = firstResponder as? NSTextView else { return false }
        return editor.selectedRange().length == (editor.string as NSString).length
    }

    private var hasSelection: Bool { ((firstResponder as? NSTextView)?.selectedRange().length ?? 0) > 0 }
}
