import PathbarCore
import SwiftUI

struct BarView: View {
    let model: BarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
            if let notice = model.notice { NoticeView(notice: notice) }
            list
            footer
        }
        .padding(12)
        .frame(width: BarController.size.width, height: BarController.size.height, alignment: .top)
        .foregroundStyle(Theme.text)
        .pathbarGlass()
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button { model.handle(.up) } label: { round("arrow.up") }
                .help("Up one folder (⌘↑)")
                .accessibilityLabel("Up one folder")
            PathField(
                text: model.text, placeholder: "Type a path or a command", focusToken: model.focusToken,
                changed: { model.edited($0) })
                .frame(height: 28)
            if let selection = model.context.selection {
                Text((selection as NSString).lastPathComponent)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Theme.fill, in: Capsule())
                    .frame(maxWidth: 180, alignment: .trailing)
                    .help("Copy path acts on this selected item")
            }
            Menu {
                ForEach(CopyForm.allCases, id: \.self) { form in
                    Button(form.title) { model.copy(form) }
                }
            } label: {
                round("square.on.square")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Copy path (⌘C)")
            .accessibilityLabel("Copy path")
        }
        .buttonStyle(.plain)
        .padding(EdgeInsets(top: 2, leading: 4, bottom: 6, trailing: 4))
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 32, height: 32)
            .background(Theme.fill, in: Circle())
            .contentShape(Circle())
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let rows = model.rowList
                    if !rows.header.isEmpty {
                        header(rows.header, count: rows.header == "Command" ? nil : rows.rows.count)
                    }
                    ForEach(Array(rows.rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, index: index)
                    }
                    if !rows.others.isEmpty {
                        header("Also", count: nil)
                        ForEach(Array(rows.others.enumerated()), id: \.element.id) { index, row in
                            rowView(row, index: rows.rows.count + index)
                        }
                    }
                    if let notice = model.listNotice { NoticeView(notice: notice) }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: model.highlighted) {
                if let row = model.selectedRow { proxy.scrollTo(row.id) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func header(_ title: String, count: Int?) -> some View {
        HStack(spacing: 6) {
            Text(title).fontWeight(.semibold)
            if let count, count > 0 { Text(count == 1 ? "1 item" : "\(count) items").opacity(0.8) }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.dim)
        .padding(EdgeInsets(top: 12, leading: 10, bottom: 6, trailing: 10))
    }

    private func rowView(_ row: Row, index: Int) -> some View {
        let selected = index == model.highlighted
        return Button { model.click(row) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol(row))
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 7))
                Text(row.title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(row.detail).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    if model.returnRunsRow {
                        KeyCaps(keys: ["↩"])
                    } else {
                        KeyCaps(keys: ["Tab"])
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(selected ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(row.id)
    }

    private func symbol(_ row: Row) -> String {
        switch row.kind {
        case .folder: "folder"
        case .file: "doc"
        case .command(let command):
            command.target == .warp ? "terminal" : "chevron.left.forwardslash.chevron.right"
        }
    }

    private var footer: some View {
        HStack {
            Button { model.handle(.settings) } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .frame(width: 34, height: 34)
                    .background(Theme.fill, in: Circle())
                    .overlay { Circle().strokeBorder(Theme.line) }
                    .contentShape(Circle())
            }
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
            Spacer()
            HStack(spacing: 12) {
                hint(model.returnLabel, ["↩"]) { model.handle(.run) }
                if model.rowList.header == "Command" {
                    divider
                    hint("Close", ["esc"]) { model.handle(.close) }
                } else {
                    divider
                    if model.returnLabel == "Go there", model.pristine {
                        hint("Copy path", ["⌘", "C"]) { model.copy(.plain) }
                        divider
                        hint("Up", ["⌘", "↑"]) { model.handle(.up) }
                    } else {
                        hint("Complete", ["Tab"]) { model.handle(.complete) }
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Theme.fill, in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.line) }
        }
        .buttonStyle(.plain)
        .padding(EdgeInsets(top: 6, leading: 2, bottom: 2, trailing: 2))
    }

    private var divider: some View {
        Theme.line.frame(width: 1, height: 16)
    }

    private func hint(_ title: String, _ keys: [String], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                KeyCaps(keys: keys)
            }
            .contentShape(Rectangle())
        }
    }
}

struct NoticeView: View {
    let notice: Notice

    var body: some View {
        HStack(spacing: 10) {
            Text(notice.text).font(.system(size: 12)).lineLimit(3)
            Spacer(minLength: 0)
            if let action = notice.action {
                Button("Open System Settings") {
                    switch action {
                    case .fullDiskAccess: FullDiskAccess.openSettings()
                    case .automation: FullDiskAccess.openAutomationSettings()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.mint)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12))
        .padding(.top, 6)
    }
}

/// The path text: an AppKit field, for selecting everything on open and reading the selection.
struct PathField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let focusToken: Int
    let changed: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(changed: changed) }

    func makeNSView(context: Context) -> FocusField {
        let field = FocusField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 21)
        field.textColor = Theme.nsColor(dark: (244, 247, 246, 1), light: (20, 26, 24, 1))
        field.placeholderString = placeholder
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Path")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: FocusField, context: Context) {
        context.coordinator.changed = changed
        let replaced = field.stringValue != text
        if replaced { field.stringValue = text }
        if context.coordinator.token != focusToken {
            context.coordinator.token = focusToken
            field.focusAll()
        } else if replaced, let editor = field.currentEditor() {
            // Completion rewrites the text; typing continues at the end.
            editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var changed: (String) -> Void
        var token = 0

        init(changed: @escaping (String) -> Void) { self.changed = changed }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            changed(field.stringValue)
        }
    }
}

/// Takes focus with everything selected, as soon as it is in a window.
final class FocusField: NSTextField {
    private var wantsFocus = false

    func focusAll() {
        wantsFocus = true
        takeFocus()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        takeFocus()
    }

    private func takeFocus() {
        guard wantsFocus else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, wantsFocus, let window else { return }
            wantsFocus = false
            window.makeFirstResponder(self)
            selectText(nil)
            style()
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        style()
        return became
    }

    private func style() {
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.insertionPointColor = Theme.nsColor(dark: (164, 240, 207, 1), light: (31, 107, 80, 1))
        editor.selectedTextAttributes = [.backgroundColor: Theme.selection]
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
    }
}
