import SwiftUI

/// The text field: AppKit's, for exact control of the selection.
struct PathField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let focusToken: Int
    let selection: NSRange?
    /// Words that narrow the search, shown in the accent colour.
    let filters: [NSRange]
    /// Given what was typed, returns what the field should hold.
    let edited: (String) -> String

    func makeCoordinator() -> Coordinator { Coordinator(edited: edited) }

    func makeNSView(context: Context) -> FocusField {
        let field = FocusField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 18)
        field.textColor = NSColor(Theme.text)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search files and folders, or type a path")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: FocusField, context: Context) {
        context.coordinator.edited = edited
        // Setting it, even to the same text, restarts editing.
        if context.coordinator.placeholder != placeholder {
            context.coordinator.placeholder = placeholder
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder, attributes: [.foregroundColor: NSColor(Theme.text3), .font: NSFont.systemFont(ofSize: 18)])
        }
        field.hold(text)
        if context.coordinator.token != focusToken {
            context.coordinator.token = focusToken
            field.focus(selecting: selection)
        }
        field.colour(filters)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var edited: (String) -> String
        var token = 0
        var placeholder: String?

        init(edited: @escaping (String) -> String) { self.edited = edited }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? FocusField else { return }
            field.hold(edited(field.stringValue))
        }
    }
}

final class FocusField: NSTextField {
    private var pending: NSRange??
    private var isColoured = false

    /// Shows `text`, with typing going on at its end.
    func hold(_ text: String) {
        guard stringValue != text else { return }
        stringValue = text
        currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }

    /// Nil puts typing at the end.
    func focus(selecting selection: NSRange?) {
        pending = .some(selection)
        takeFocus()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (window as? LauncherPanel)?.field = self
        takeFocus()
    }

    private func takeFocus() {
        guard let selection = pending, let window else { return }
        pending = nil
        if currentEditor() == nil { window.makeFirstResponder(self) }
        let length = (stringValue as NSString).length
        currentEditor()?.selectedRange = selection.map { NSIntersectionRange($0, NSRange(location: 0, length: length)) } ?? NSRange(location: length, length: 0)
        style()
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        style()
        return became
    }

    /// Everything is coloured anew, since typing takes on the colour beside it.
    func colour(_ ranges: [NSRange]) {
        guard let editor = currentEditor() as? NSTextView, !editor.hasMarkedText(), let storage = editor.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        // Most of the time there is nothing to do, and nothing is laid out again.
        guard !ranges.isEmpty || isColoured else { return }
        isColoured = !ranges.isEmpty
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: NSColor(Theme.text), range: all)
        for range in ranges where NSMaxRange(range) <= storage.length { storage.addAttribute(.foregroundColor, value: NSColor(Theme.accentText), range: range) }
        storage.endEditing()
        editor.typingAttributes[.foregroundColor] = NSColor(Theme.text)
    }

    private func style() {
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.insertionPointColor = NSColor(Theme.accentText)
        editor.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accentSoft)]
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
    }
}
