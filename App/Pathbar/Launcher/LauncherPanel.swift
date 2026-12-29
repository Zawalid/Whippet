import AppKit
import PathbarCore

enum LauncherKey: Equatable {
    case close, run, finder, enter, backTab, third, up, editPath, actions, settings, copyItem, keepOpen, newest, largest, scripts, history, overview, front, changes, previousFind, inside, rename, moveTo, undo, paste, pasteAsFile, share
    /// Puts on the shelf or takes off, and shows what is on it.
    case shelve, shelfPage
    /// Marks the highlighted item and moves on.
    case mark(Int, isHeld: Bool)
    /// The pane beside the list, and the large preview over the panel.
    case preview, quickLook
    /// Into the preview, and back.
    case stepIn, stepOut
    /// In the preview: lines, and pages.
    case scroll(Int), page(Int)
    /// The form chosen in settings, or the other one.
    case copyPath(isOther: Bool)
    case erase(isHeld: Bool)
    /// `again` when everything typed is selected already.
    case selectAll(again: Bool)
    case move(Int)
    /// To the left and right among pictures, and marking on the way.
    case side(Int), markSide(Int)
    /// Moves what is highlighted up or down in the order, on the page for joining.
    case reorder(Int)
    case showAs(pictures: Bool)
    case resize(larger: Bool)
    /// Letters, for the action list's filter.
    case text(String)
    /// Any other key, which only matters to the action list: it keeps them from the field behind it.
    case other
}

extension LauncherKey {
    /// Moving and typing may repeat while a key is held; what acts on an item may not.
    var isChoice: Bool {
        switch self {
        case .move, .mark, .side, .reorder, .markSide, .resize, .erase, .up, .other, .scroll, .page: false
        // A slash goes into the highlighted folder.
        case .text(let text): text == "/"
        default: true
        }
    }
}

/// The floating window. Non-activating, so the app the person was in stays active and gets its focus back on close.
final class LauncherPanel: NSPanel {
    /// The strip at the top, for dragging.
    static let stripHeight: CGFloat = 62

    /// Returns true when the key was used.
    var keyHandler: ((LauncherKey) -> Bool)?
    /// What the field should hold. Drawing catches up later, so it is set right before each key reaches the field.
    var text: (() -> String)?
    /// The text was selected on opening, for typing to replace. The person did not choose it, so Command-C is not for it.
    var isSelectedOnOpening = false

    /// Where the panel should go while it is dragged to a frame, which snaps it and keeps it on the screen.
    var dragAdjust: ((NSRect) -> NSRect)?
    var dragEnded: ((NSRect) -> Void)?
    var stripDoubleClicked: (() -> Void)?
    /// The keyboard is in the preview.
    var isInPreview: (() -> Bool)?
    /// The arrows go all four ways.
    var isGrid: (() -> Bool)?
    /// The action list is open.
    var hasActions: (() -> Bool)?
    /// The keyboard is on one of a few choices side by side, which the arrows change.
    var isOnSwitch: (() -> Bool)?
    /// The person clicked in the preview, or back in the field.
    var focusMoved: ((_ isInPreview: Bool) -> Void)?
    weak var field: FocusField?
    private var press: (mouse: NSPoint, origin: NSPoint, isBare: Bool)?
    private var isDragging = false

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: PanelPlacement.normal(preview: false)),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Moved by our own drag, which snaps.
        isMovable = false
        animationBehavior = .none
        title = "Pathbar"
    }

    override var canBecomeKey: Bool { !Unseen.isOn }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { isSelectedOnOpening = false }
        if drag(event) { return }
        if event.type == .keyDown {
            if use(event) { return }
            if let editor = firstResponder as? NSTextView, !editor.hasMarkedText(), let field = Self.field(of: editor), let text {
                field.hold(text())
            }
        }
        super.sendEvent(event)
    }

    // MARK: Focus

    /// Back to typing, with the cursor at the end.
    func focusField() {
        guard let field, makeFirstResponder(field) else { return }
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0) }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let isDone = super.makeFirstResponder(responder)
        if isDone, let responder, responder !== self { focusMoved?(Self.isInPreview(responder)) }
        return isDone
    }

    private static func isInPreview(_ responder: NSResponder) -> Bool {
        var view = responder as? NSView
        while let current = view {
            if current is any PreviewScroller { return true }
            view = current.superview
        }
        return false
    }

    private static func field(of responder: NSResponder?) -> FocusField? { (responder as? NSTextView)?.delegate as AnyObject? as? FocusField }

    // MARK: Dragging

    private enum Spot {
        case elsewhere
        /// Text and buttons lie here, which still want the click.
        case strip
        /// Nothing lies here.
        case bare
    }

    /// True when the event was used. Pressing and dragging the strip moves the panel; a click on it still does what it did.
    private func drag(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            (press, isDragging) = (nil, false)
            let spot = spot(event)
            guard spot != .elsewhere else { return false }
            if spot == .bare, event.clickCount == 2 {
                stripDoubleClicked?()
                return true
            }
            press = (NSEvent.mouseLocation, frame.origin, spot == .bare)
            return spot == .bare
        case .leftMouseDragged:
            guard let press else { return false }
            let mouse = NSEvent.mouseLocation
            let (dx, dy) = (mouse.x - press.mouse.x, mouse.y - press.mouse.y)
            guard isDragging || hypot(dx, dy) > 4 else { return press.isBare }
            isDragging = true
            let wanted = NSRect(origin: NSPoint(x: press.origin.x + dx, y: press.origin.y + dy), size: frame.size)
            setFrame(dragAdjust?(wanted) ?? wanted, display: true)
            return true
        case .leftMouseUp:
            guard let press else { return false }
            let wasDragging = isDragging
            (self.press, isDragging) = (nil, false)
            if wasDragging {
                dragEnded?(frame)
                // A button pressed at the start must not act: it is let go of far away.
                if !press.isBare, let away = NSEvent.mouseEvent(
                    with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [], timestamp: event.timestamp,
                    windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(away) }
                return true
            }
            if press.isBare, let editor = firstResponder as? NSTextView { editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0) }
            return press.isBare
        default: return false
        }
    }

    private func spot(_ event: NSEvent) -> Spot {
        let point = event.locationInWindow
        guard point.y >= frame.height - Self.stripHeight, let content = contentView else { return .elsewhere }
        var view = content.hitTest(point)
        while let current = view {
            if current is PanelEdges { return .elsewhere }
            if let field = current as? FocusField ?? Self.field(of: current) {
                // The field takes all the room there is. Beside its text it is only space.
                let end = field.attributedStringValue.size().width + 14
                return field.convert(point, from: nil).x > end ? .bare : .elsewhere
            }
            view = current.superview
        }
        return .strip
    }

    /// Puts the copied text in the field that has the keyboard. Replaced in checks, which leave the clipboard alone.
    var pasteIntoField: () -> Bool = { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }

    /// AppKit offers Command keys here before `sendEvent`. An app with no menu bar also has no Edit menu to carry
    /// the editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if use(event) { return true }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let action: Selector? = switch (Self.letter(event), flags) {
        case ("x", .command): #selector(NSText.cut(_:))
        case ("c", .command): #selector(NSText.copy(_:))
        case ("a", .command): #selector(NSText.selectAll(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        if action == #selector(NSText.paste(_:)), pasteIntoField() { return true }
        if let action, action != #selector(NSText.paste(_:)), NSApp.sendAction(action, to: nil, from: self) { return true }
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
        // Typing always reaches a field, whatever had the keyboard last.
        switch key {
        case .text, .erase: if (firstResponder as? NSTextView)?.isEditable != true { focusField() }
        default: break
        }
        guard case .selectAll = key else { return false }
        // Control-A too, which would otherwise only move to the start.
        (firstResponder as? NSTextView)?.selectAll(nil)
        return true
    }

    /// The letter on the key with Command held, which is a Latin one on every keyboard layout.
    private static func letter(_ event: NSEvent) -> String {
        (event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers ?? "").lowercased()
    }

    /// Keys that mean something else while the preview has the keyboard.
    private static func keyInPreview(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> LauncherKey? {
        switch (code, flags) {
        case (53, []), (123, []): .stepOut
        case (125, []): .scroll(1)
        case (126, []): .scroll(-1)
        case (49, []), (121, []): .page(1)
        case (49, .shift), (116, []): .page(-1)
        default: nil
        }
    }

    /// Right at the end of the text, where it would do nothing.
    private var isAtEnd: Bool {
        guard let editor = firstResponder as? NSTextView, Self.field(of: editor) != nil else { return false }
        return editor.selectedRange() == NSRange(location: (editor.string as NSString).length, length: 0)
    }

    private func key(for event: NSEvent) -> LauncherKey? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if isInPreview?() == true, let key = Self.keyInPreview(event.keyCode, flags) { return key }
        if hasActions?() == true || isOnSwitch?() == true {
            switch (event.keyCode, flags) {
            case (123, []): return .side(-1)
            case (124, []): return .side(1)
            case (125, .option): return .reorder(1)
            case (126, .option): return .reorder(-1)
            default: break
            }
        }
        switch (event.keyCode, flags) {
        case (123, []) where goesFourWays: return .side(-1)
        case (124, []) where goesFourWays: return .side(1)
        case (123, .shift) where goesFourWays: return .markSide(-1)
        case (124, .shift) where goesFourWays: return .markSide(1)
        case (124, []) where isAtEnd: return .stepIn
        case (53, []): return .close
        case (36, []), (76, []): return .run
        case (36, .command), (76, .command): return .finder
        case (48, []): return .enter
        case (48, .shift): return .backTab
        case (20, .command), (85, .command): return .third
        case (51, []): return .erase(isHeld: event.isARepeat)
        case (125, []), (45, .control): return .move(1)
        case (126, []), (35, .control): return .move(-1)
        case (121, []): return .move(8)
        case (116, []): return .move(-8)
        case (125, .shift) where isInPreview?() != true: return .mark(1, isHeld: event.isARepeat)
        case (126, .shift) where isInPreview?() != true: return .mark(-1, isHeld: event.isARepeat)
        case (126, .command): return .up
        // By the key too: with a French keyboard the digits need Shift. The keypad has its own.
        case (18, .command), (83, .command): return .showAs(pictures: true)
        case (19, .command), (84, .command): return .showAs(pictures: false)
        case (69, .command): return .resize(larger: true)
        case (78, .command): return .resize(larger: false)
        default: break
        }
        switch (Self.letter(event), flags) {
        case ("l", .command): return .editPath
        // The plus sign is on the key of the equals sign on many keyboards, and Shift is easily left out.
        case ("+", .command), ("=", .command), ("+", [.command, .shift]), ("=", [.command, .shift]): return .resize(larger: true)
        case ("-", .command): return .resize(larger: false)
        case ("a", .command) where isInPreview?() != true, ("a", .control): return .selectAll(again: isAllSelected)
        case ("k", .command): return .actions
        case (",", .command): return .settings
        case ("y", .command): return .preview
        case ("y", [.command, .shift]): return .quickLook
        // With text selected, Command-C copies that text.
        case ("c", .command) where isInPreview?() == true && hasPreviewSelection: return nil
        case ("c", .command): return hasSelection && !isSelectedOnOpening ? nil : .copyPath(isOther: false)
        case ("c", [.command, .option]): return .copyPath(isOther: true)
        case ("p", .command): return .keepOpen
        case ("d", .command): return .newest
        case ("s", .command): return .largest
        case ("s", [.command, .shift]): return .share
        case ("b", .command): return .shelve
        case ("b", [.command, .shift]): return .shelfPage
        case ("e", .command): return .scripts
        case ("t", .command): return .history
        case ("i", .command): return .overview
        case ("j", .command): return .front
        case ("g", .command): return .changes
        case ("g", [.command, .shift]): return .previousFind
        case ("f", .command): return .inside
        case ("r", .command): return .rename
        case ("m", .command): return .moveTo
        case ("v", .command): return .paste
        case ("v", [.command, .shift]): return .pasteAsFile
        case ("z", .command): return .undo
        case ("c", [.command, .shift]): return .copyItem
        default: break
        }
        guard flags.isDisjoint(with: [.command, .control]), let text = event.characters, !text.isEmpty,
            text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        return .text(text)
    }

    private var goesFourWays: Bool { isGrid?() == true && isInPreview?() != true }

    private var hasPreviewSelection: Bool { (firstResponder as? PDFPages)?.currentSelection != nil || hasSelection }

    private var isAllSelected: Bool {
        guard let editor = firstResponder as? NSTextView else { return false }
        return editor.selectedRange().length == (editor.string as NSString).length
    }

    private var hasSelection: Bool { ((firstResponder as? NSTextView)?.selectedRange().length ?? 0) > 0 }
}
