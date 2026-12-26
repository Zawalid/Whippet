import SwiftUI

/// The text field: AppKit's, for exact control of the selection.
struct PathField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let focusToken: Int
    let selection: NSRange?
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
