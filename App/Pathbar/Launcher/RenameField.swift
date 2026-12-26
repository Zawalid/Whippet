import PathbarCore
import SwiftUI

/// The name of a row, to be changed where it is.
struct RenameField: NSViewRepresentable {
    let model: LauncherModel
    let row: LauncherRow

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NameField {
        let field = NameField()
        field.stringValue = row.name
        field.isFolder = row.isFolder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14, weight: .medium)
        field.textColor = NSColor(Theme.text)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("New name for \(row.name)")
        return field
    }

    func updateNSView(_ field: NameField, context: Context) {}

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let model: LauncherModel
        init(_ model: LauncherModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { model.newName = field.stringValue }
        }

        /// Clicking elsewhere leaves the name as it was.
        func controlTextDidEndEditing(_ notification: Notification) {
            let model = model
            // Not in the middle of the change of focus itself.
            DispatchQueue.main.async { if model.renaming?.isBusy == false { model.cancelRenaming() } }
        }
    }
}

final class NameField: NSTextField {
    var isFolder = false
    private var isStarted = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, !isStarted else { return }
        isStarted = true
        window.makeFirstResponder(self)
        guard let editor = currentEditor() as? NSTextView else { return }
        let ending = isFolder ? "" : NewFile.ending(of: stringValue)
        let length = (stringValue as NSString).length
        // All of it but the ending, which is nearly always kept.
        editor.selectedRange = NSRange(location: 0, length: ending.isEmpty ? length : max(length - (ending as NSString).length - 1, 0))
        editor.insertionPointColor = NSColor(Theme.accentText)
        editor.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accentSoft)]
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
    }
}
