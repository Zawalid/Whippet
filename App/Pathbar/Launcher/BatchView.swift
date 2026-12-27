import PathbarCore
import SwiftUI

/// In place of the list while several are renamed: the way to do it on top, and below it each item with its new name.
struct BatchView: View {
    let model: LauncherModel
    let batch: LauncherModel.Batch

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Segments(choices: BatchRename.Mode.allCases, title: \.title, chosen: batch.mode, isFocused: batch.focus == .mode) { model.chooseBatch($0) }
                    .help("How to rename them (⌘1, ⌘2, ⌘3)")
                    .accessibilityLabel("How to rename")
                switch batch.mode {
                case .replace:
                    HStack(spacing: 8) {
                        field(.find, "Find", batch.find)
                        field(.replacement, "Replace with, or nothing to remove", batch.replacement)
                    }
                case .number:
                    Segments(choices: BatchRename.NumberPlace.allCases, title: \.title, chosen: batch.numberPlace, isFocused: batch.focus == .place) { model.chooseBatch($0) }
                        .accessibilityLabel("Where the number goes")
                    if batch.numberPlace == .newName { field(.name, "Name", batch.name) }
                case .date:
                    Segments(choices: BatchRename.DatePlace.allCases, title: \.title, chosen: batch.datePlace, isFocused: batch.focus == .place) { model.chooseBatch($0) }
                        .help("The day a photo was taken, or else the day the item was made")
                        .accessibilityLabel("Where the date goes")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 8)
            BatchRows(model: model)
        }
    }

    private func field(_ focus: LauncherModel.Batch.Focus, _ words: String, _ text: String) -> some View {
        let isFocused = batch.focus == focus, shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return BatchField(model: model, focus: focus, words: words, text: text, isFocused: isFocused)
            .frame(height: 18)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Theme.well, in: shape)
            .overlay { shape.strokeBorder(isFocused ? Theme.accentText : Theme.keyEdge, lineWidth: isFocused ? 1.5 : 0.5) }
    }
}

/// Only the rows in view exist, so thousands cost the same as ten.
private struct BatchRows: View {
    let model: LauncherModel
    @State private var position = ScrollPosition(edge: .top)
    @State private var top: CGFloat = 0

    private static let height: CGFloat = 46

    var body: some View {
        GeometryReader { place in
            let batch = model.batch
            let count = batch?.items.count ?? 0
            ScrollView(showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: CGFloat(count) * Self.height + Theme.footerInset)
                    if let batch {
                        let first = max(Int(top / Self.height) - 1, 0), last = min(first + Int(place.size.height / Self.height) + 3, count)
                        // A folder is only named when they are not all in one.
                        let several = batch.items.contains { $0.folder != batch.items[0].folder }
                        ForEach(first..<max(first, last), id: \.self) { index in
                            BatchRow(item: batch.items[index], change: batch.changes.indices.contains(index) ? batch.changes[index] : nil, showsFolder: several, isHighlighted: index == batch.highlighted, width: place.size.width, home: model.home)
                                .frame(height: Self.height)
                                .contentShape(Rectangle())
                                .onTapGesture { model.highlightInBatch(index) }
                                .offset(y: CGFloat(index) * Self.height)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in top = new }
            .mask { FooterFade() }
            .onChange(of: batch?.scrolls) {
                guard let index = model.batch?.highlighted else { return }
                let y = CGFloat(index) * Self.height, room = place.size.height - Theme.footerInset
                var target = top
                if y < target { target = y } else if y + Self.height > target + room { target = y + Self.height - room }
                guard abs(target - top) > 0.5 else { return }
                top = target
                position.scrollTo(y: target)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("New names")
    }
}

/// The new name, with what changes in it standing out, and below it the old one.
private struct BatchRow: View {
    let item: BatchRename.Item
    let change: BatchRename.Change?
    let showsFolder: Bool
    let isHighlighted: Bool
    let width: CGFloat
    let home: String

    var body: some View {
        let isWrong = change?.problem != nil, isRenamed = change?.isRenamed == true
        let shape = RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
        // About how many letters fit: the icon and the edges take the rest.
        let letters = max(Int((width - 90) / 7.6), 20)
        HStack(spacing: 10) {
            ItemIcon(path: item.path, name: item.name, isFolder: item.isFolder, size: Theme.iconSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(name(change?.new ?? [BatchRename.Part(item.name)], letters: letters, isNew: true))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isRenamed ? Theme.text : Theme.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    if let problem = change?.problem {
                        Text(problem.words).foregroundStyle(Theme.dangerText).lineLimit(1).fixedSize()
                    }
                    if isRenamed, let change {
                        HStack(spacing: 4) {
                            Text("was").fixedSize()
                            Text(name(change.old, letters: max(letters - (isWrong ? 34 : 0), 16), isNew: false)).lineLimit(1).truncationMode(.middle)
                        }
                    } else if !isWrong {
                        Text("Stays as it is").fixedSize()
                    }
                    if showsFolder {
                        Text("in " + PathForms.display(PathForms.parent(item.path) ?? "/", home: home)).lineLimit(1).truncationMode(.head).layoutPriority(-1)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.text3)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(isWrong ? Theme.removed : .clear, in: shape)
        .background(isHighlighted ? Theme.highlight : .clear, in: shape)
        .help(([change?.name ?? item.name, isRenamed ? "was " + item.name : nil, change?.problem?.words].compactMap(\.self)).joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([change?.name ?? item.name, isRenamed ? "was " + item.name : "stays as it is", change?.problem?.words].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private func name(_ parts: [BatchRename.Part], letters: Int, isNew: Bool) -> AttributedString {
        var name = AttributedString()
        for part in BatchRename.shortened(parts, to: letters) {
            var piece = AttributedString(part.text)
            if part.isChanged {
                if isNew {
                    piece.foregroundColor = Theme.accentText
                    piece.backgroundColor = Theme.accentSoft
                } else {
                    piece.strikethroughStyle = .single
                }
            }
            name += piece
        }
        return name
    }
}

/// One of the things to type, which takes the keyboard when it is its turn.
private struct BatchField: NSViewRepresentable {
    let model: LauncherModel
    let focus: LauncherModel.Batch.Focus
    let words: String
    let text: String
    let isFocused: Bool

    func makeCoordinator() -> Coordinator { Coordinator(model, focus) }

    func makeNSView(context: Context) -> TakingField {
        let field = TakingField()
        field.stringValue = text
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = NSColor(Theme.text)
        field.placeholderAttributedString = NSAttributedString(string: words, attributes: [.foregroundColor: NSColor(Theme.text3), .font: NSFont.systemFont(ofSize: 14)])
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(words)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.wasClicked = { [weak model] in if model?.batch?.focus != focus { model?.focusBatch(focus) } }
        return field
    }

    func updateNSView(_ field: TakingField, context: Context) {
        field.isWanted = isFocused
        if isFocused {
            model.grabBatchField = { [weak field] in field?.take() }
            field.take()
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let model: LauncherModel
        private let focus: LauncherModel.Batch.Focus
        init(_ model: LauncherModel, _ focus: LauncherModel.Batch.Focus) { (self.model, self.focus) = (model, focus) }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { model.typeInBatch(field.stringValue, focus) }
        }
    }
}

private final class TakingField: NSTextField {
    var isWanted = false
    var wasClicked: () -> Void = {}

    /// Takes the keyboard, with what is typed going on at the end.
    func take() {
        guard let window, currentEditor() == nil, window.makeFirstResponder(self), let editor = currentEditor() as? NSTextView else { return }
        editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        editor.insertionPointColor = NSColor(Theme.accentText)
        editor.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accentSoft)]
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if isWanted { take() }
    }

    override func mouseDown(with event: NSEvent) {
        wasClicked()
        super.mouseDown(with: event)
    }
}
