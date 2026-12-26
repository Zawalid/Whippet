import PathbarCore
import SwiftUI

/// Settings at the left, what the keys do at the right, and a short message between them when there is one.
struct FooterView: View {
    let model: LauncherModel

    var body: some View {
        HStack(spacing: 10) {
            SettingsButton(model: model)
            if let notice = model.notice { NoticeView(notice: notice) }
            Spacer(minLength: 0)
            if model.preview.isFocused {
                ReadingKeysView(model: model).fixedSize()
            } else if let row = model.selected {
                KeysView(row: row, model: model).equatable().fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

private struct SettingsButton: View {
    let model: LauncherModel

    var body: some View {
        Button { model.openSettings() } label: {
            Image(systemName: "gearshape").font(.system(size: 14.5)).foregroundStyle(Theme.text2)
        }
        .buttonStyle(RoundGlassButtonStyle())
        .help("Settings (⌘,)")
        .accessibilityLabel("Settings")
    }
}

/// While the preview has the keyboard.
private struct ReadingKeysView: View {
    let model: LauncherModel

    var body: some View {
        HStack(spacing: 4) {
            KeyHint(title: "Scroll", keys: ["↑", "↓"]) { _ = model.handle(.scroll(1)) }
            Theme.divider.frame(width: 1, height: 18)
            KeyHint(title: "Next page", keys: ["Space"]) { _ = model.handle(.page(1)) }
            Theme.divider.frame(width: 1, height: 18)
            KeyHint(title: "Back to the list", keys: ["←"], isMain: true) { _ = model.handle(.stepOut) }
        }
        .modifier(KeysPill())
    }
}

/// Drawn again only when its words change, not on every key press.
private struct KeysView: View, Equatable {
    let row: LauncherRow
    let model: LauncherModel

    nonisolated static func == (a: Self, b: Self) -> Bool { a.words == b.words }

    nonisolated private var words: [Bool] {
        switch row.kind {
        case .item: [true, row.isFolder]
        case .thisFolder: [false, true]
        case .command: [false, false]
        case .newKind: [false]
        case .create: [true]
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            switch row.kind {
            case .thisFolder: hint("Open in Finder", ["↩"], .run, isMain: true)
            case .command: hint("Run", ["↩"], .run, isMain: true)
            case .newKind: hint("Name it", ["↩"], .run, isMain: true)
            case .create: hint("Create", ["↩"], .run, isMain: true)
            case .item:
                hint(row.isFolder ? "Go in" : "Open", ["↩"], .run, isMain: true)
                divider
                hint(row.isFolder ? "Open in Finder" : "Show in Finder", ["⌘", "↩"], .finder)
            }
            if row.exists {
                divider
                hint("Actions", ["⌘", "K"], .actions)
            }
        }
        .modifier(KeysPill())
    }

    private var divider: some View {
        Theme.divider.frame(width: 1, height: 18)
    }

    private func hint(_ title: String, _ keys: [String], _ key: LauncherKey, isMain: Bool = false) -> some View {
        KeyHint(title: title, keys: keys, isMain: isMain) { _ = model.handle(key) }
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
            HStack(spacing: 4) {
                Text(title).foregroundStyle(isMain ? Theme.text : Theme.text2).padding(.trailing, 2)
                ForEach(keys, id: \.self) { KeyCap(text: $0, small: true) }
            }
        }
        .buttonStyle(CapsuleButtonStyle())
    }
}

private struct KeysPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 12.5))
            .padding(.horizontal, 6)
            .frame(height: Theme.footerHeight)
            .background(Theme.floatFill, in: Capsule())
            .glassSurface(in: Capsule(), tinted: false)
            .shadow(color: .black.opacity(0.10), radius: 8, y: 4)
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
