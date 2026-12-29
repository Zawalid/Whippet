import PathbarCore
import SwiftUI

/// Where you are at the left, what the keys do at the right, and a short message between them when there is one.
struct FooterView: View {
    let model: LauncherModel

    var body: some View {
        HStack(spacing: 10) {
            // Its menu is for the list, which is not there while several are renamed.
            WherePill(model: model).allowsHitTesting(model.batch == nil).overlay { ShelfDrop(model: model) }
            // In a small panel a message, or the keys for marked files, leave no room for it.
            let isCrowded = model.layout.size.width < 760 && (model.notice != nil || model.work?.isShown == true || model.marks.count > 1)
            if model.choosing == nil, model.batch == nil, model.isDraggingRows || !model.shelved.isEmpty && !isCrowded { ShelfButton(model: model) }
            // A message needs the room, and is about what was just done.
            if let title = model.pasteButton, model.notice == nil, model.work?.isShown != true {
                PasteButton(title: title, hasWords: model.copiedOffer?.hasWords == true) { model.whenSettled { $0.pasteAsFile() } }
            }
            if let notice = model.notice {
                if notice.detail != nil || notice.undoes {
                    MadeView(notice: notice, hasKey: model.canUndoByKey, help: model.undoHelp) { model.undoByButton() }
                } else {
                    NoticeView(notice: notice)
                }
            } else if let work = model.work, work.isShown {
                WorkView(work: work) { model.stopWork?() }
            } else if let bar = model.batchBar ?? model.spaceBar ?? model.asideBar {
                SpaceBarView(bar: bar) { model.press($0) }
            } else if let about = model.about {
                AboutView(name: about.name, facts: about.facts)
            }
            Spacer(minLength: 0)
            let hints = hints
            if !hints.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(hints.enumerated()), id: \.offset) { index, hint in
                        KeyHint(title: hint.title, keys: hint.keys, isMain: index == 0, action: hint.action)
                    }
                }
                .font(.system(size: 13.5))
                .padding(.leading, 7)
                .padding(.trailing, 1)
                .modifier(FloatingPill())
                .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private struct Hint {
        var title: String
        var keys: [String]
        var action: () -> Void
    }

    private func hint(_ title: String, _ keys: [String], _ key: LauncherKey) -> Hint { Hint(title: title, keys: keys) { _ = model.handle(key) } }
    private var actions: Hint { hint("Actions", ["⌘", "K"], .actions) }

    /// The first one is what Return does.
    private var hints: [Hint] {
        if model.renaming != nil { return [hint("Rename", ["↩"], .run), hint("Cancel", ["esc"], .close)] }
        if let batch = model.batch {
            // Only those that get another name.
            let count = batch.changes.count(where: \.isRenamed)
            return batch.isBusy ? [] : [hint(count == 0 ? "Rename" : "Rename \(count.formatted())", ["↩"], .run), hint("Back", ["esc"], .close)]
        }
        if model.preview.isFocused, model.preview.isProject {
            return (model.overviewReturn.map { [hint($0, ["↩"], .run)] } ?? []) + [hint("Back to list", ["←"], .stepOut)]
        }
        if model.preview.isFocused {
            return [
                hint("Back to list", ["←"], .stepOut),
                Hint(title: "Copy text", keys: ["⌘", "C"]) { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) },
            ]
        }
        if let choice = model.choice {
            return [hint(choice.short, ["↩"], .run)] + (model.choosing != nil ? [hint("Cancel", ["esc"], .close)] : model.item != nil ? [actions] : [])
        }
        if let scripts = model.scripts {
            let run = hint("Run in Warp", ["↩"], .run)
            if scripts.words != nil { return [run, hint("Back", ["esc"], .close)] }
            guard let row = model.selected?.script else { return [] }
            return row.wantsWords ? [hint("Add words", ["↩"], .run), actions] : [run, hint("Add words", ["⇥"], .enter), actions]
        }
        if model.history != nil {
            if model.selected?.commit != nil { return [hint("Show its files", ["↩"], .run), actions] }
            guard let row = model.selected?.version else { return [] }
            if row.change == .deleted { return [actions] }
            return (row.version == nil ? [hint("Open", ["↩"], .run)] : row.version?.content == nil ? [] : [hint("Open this version", ["↩"], .run)]) + [actions]
        }
        if let choosing = model.choosing {
            guard model.selected != nil else { return [hint("Cancel", ["esc"], .close)] }
            let here = hint(choosing.history != nil ? "Save here" : choosing.isCopy ? "Copy here" : "Move here", ["↩"], .run)
            return model.isOnFolder ? [here, hint("Cancel", ["esc"], .close)] : [here, hint("Look inside", ["⇥"], .enter)]
        }
        // In a panel made narrow there is only room for the words.
        let isNarrow = model.layout.size.width < 660
        // What can be taken back needs the room to be read.
        let isAsked = model.layout.size.width < 760 && model.notice?.undoes == true
        let share = model.offersSharing && !isAsked ? [hint("Share", isNarrow ? [] : ["⇧", "⌘", "S"], .share)] : []
        if model.marks.count > 1 { return [hint("Open \(model.marks.count)", ["↩"], .run)] + share + [hint("Rename \(model.marks.count)", isNarrow ? [] : ["⌘", "R"], .rename), actions] }
        guard let row = model.selected else { return [] }
        if case .lost = row.kind { return [hint("Take off", ["⌘", "B"], .shelve), actions] }
        let title = switch row.kind {
        case .thisFolder: "Open in Finder"
        case .command: "Run"
        case .newKind: "Name it"
        case .create: "Create"
        case .item: row.isFolder ? "Go in" : "Open"
        case .inside: model.line(for: row).map { "Open at line \($0.formatted())" } ?? "Open"
        case .allInside: "Show all"
        case .script, .words: "Run in Warp"
        case .version: "Open this version"
        case .commit: "Show its files"
        case .lost: ""
        }
        return [hint(title, ["↩"], .run)] + share + (row.exists ? [actions] : [])
    }
}

/// Says where you are, or how many files are marked, and opens the panel's own menu. It is lit while the actions are for
/// the folder itself.
private struct WherePill: View {
    let model: LauncherModel
    @State private var isHovered = false

    var body: some View {
        // In a small panel the buttons to paste and to share need some of the room of these names.
        let room = model.pasteButton == nil && !model.offersSharing && model.shelved.isEmpty ? 760 : model.layout.size.width
        // An empty folder has choices of its own, which are not for the folder itself.
        let isLit = model.isOnFolder && !model.isAside && model.marks.isEmpty && (model.empty == nil || model.choosing != nil)
        Button { model.toggle(.panel) } label: {
            HStack(spacing: 9) {
                if !model.marks.isEmpty {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).frame(width: 20)
                    Text("\(model.marks.count) marked").lineLimit(1).fixedSize()
                } else {
                    let folder = model.nav.listed ?? model.home
                    ItemIcon(path: folder, name: name(folder), isFolder: true, size: 20)
                    Text(model.nav.listed == nil ? "Everywhere" : name(folder)).lineLimit(1).truncationMode(.middle).frame(maxWidth: room < 760 ? 90 : 170).fixedSize(horizontal: true, vertical: false)
                    if model.nav.listed != nil, !model.isAside, room >= 600, let branch = model.git.here?.branch {
                        Text(branch).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.middle).frame(maxWidth: room < 760 ? 60 : 110).fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("branch \(branch)")
                    }
                }
            }
            .font(.system(size: 13.5))
            .foregroundStyle(isLit || !model.marks.isEmpty ? Theme.accentText : Theme.text2)
            .padding(.leading, 9)
            .padding(.trailing, 14)
            .frame(height: Theme.footerHeight)
            .background(isLit ? Theme.accentSoft : isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(FloatingPill())
        .overlay { if isLit { RoundedRectangle(cornerRadius: Theme.footerHeight / 2, style: .circular).inset(by: 0.75).stroke(Theme.accentText, lineWidth: 1.5) } }
        .onHover { isHovered = $0 }
        .help("Keep open, preview and settings")
        .accessibilityAddTraits(isLit ? .isSelected : [])
    }

    private func name(_ folder: String) -> String { folder == model.home ? "Home" : folder == "/" ? "Macintosh HD" : (folder as NSString).lastPathComponent }
}

/// Makes a file of what is copied, in the folder shown.
private struct PasteButton: View {
    let title: String
    let hasWords: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard").font(.system(size: 13, weight: .medium))
                // Where there is little room the sign says the rest.
                ViewThatFits(in: .horizontal) {
                    Text(title).fixedSize()
                    Text("Paste").fixedSize()
                }
            }
            .font(.system(size: 13.5))
            .foregroundStyle(Theme.text2)
            .padding(.horizontal, 13)
            .frame(height: Theme.footerHeight)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(FloatingPill())
        .onHover { isHovered = $0 }
        .help("\(title) here (\(hasWords ? "⇧⌘V" : "⌘V"))")
        .accessibilityLabel(title)
    }
}

/// The full name of the highlighted picture, and what else there is to say about it.
private struct AboutView: View {
    let name: String
    let facts: [String]

    var body: some View {
        HStack(spacing: 12) {
            Text(name).fontWeight(.medium).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
            if !facts.isEmpty { Text(facts.joined(separator: "\u{2002}")).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1).fixedSize() }
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 14)
        .frame(height: Theme.footerHeight)
        .modifier(FloatingPill())
        .accessibilityElement(children: .combine)
    }
}

/// What was just made, and taking it back.
private struct MadeView: View {
    let notice: Notice
    /// Whether Command-Z does it now. While something is typed, that key is for the text.
    let hasKey: Bool
    let help: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(notice.text).fontWeight(.medium).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            if let detail = notice.detail { Text(detail).foregroundStyle(Theme.text2).monospacedDigit().lineLimit(1).truncationMode(.tail) }
            if notice.undoes {
                Button(action: undo) {
                    HStack(spacing: 3) {
                        Text("Undo").foregroundStyle(Theme.text2).padding(.trailing, 4)
                        if hasKey {
                            KeyCap(text: "⌘", small: true)
                            KeyCap(text: "Z", small: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(help)
            }
        }
        .font(.system(size: 12.5))
        .padding(.leading, 14)
        .padding(.trailing, notice.undoes ? 9 : 14)
        .modifier(FloatingPill())
        .help([notice.text, notice.detail].compactMap(\.self).joined(separator: ", "))
    }
}

/// How far something long is.
private struct WorkView: View {
    let work: LauncherModel.Work
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(work.title).fontWeight(.medium).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
            if let share = work.share {
                Theme.hairline.frame(width: 130, height: 4)
                    .overlay(alignment: .leading) { Theme.accentText.frame(width: 130 * share) }
                    .clipShape(Capsule())
                    .accessibilityLabel("\(Int(share * 100)) percent")
            } else {
                ProgressView().controlSize(.mini)
            }
            if let amount = work.amount { Text(amount).foregroundStyle(Theme.text2).monospacedDigit().fixedSize() }
            StopButton(help: "Stop. Nothing half done is left behind.", action: stop)
        }
        .font(.system(size: 12.5))
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .modifier(FloatingPill())
    }
}

/// What a key does, which a click does too.
private struct KeyHint: View {
    let title: String
    let keys: [String]
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title).fontWeight(isMain ? .medium : .regular).foregroundStyle(isMain ? Theme.text : Theme.text2).padding(.trailing, 6)
                ForEach(keys, id: \.self) { KeyCap(text: $0) }
            }
        }
        .buttonStyle(CapsuleButtonStyle())
    }
}

private struct NoticeView: View {
    let notice: Notice

    var body: some View {
        HStack(spacing: 10) {
            Text(notice.text).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle)
            if let action = notice.action {
                Button("Allow…") {
                    switch action {
                    case .fullDiskAccess: FullDiskAccess.openSettings()
                    case .automation: FullDiskAccess.openAutomationSettings()
                    }
                }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.accentText)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Theme.chip, in: Capsule())
        .help(notice.text)
    }
}
