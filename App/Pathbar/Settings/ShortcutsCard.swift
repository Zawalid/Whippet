import AppKit
import PathbarCore
import SwiftUI

/// Every system-wide shortcut, one on each line.
struct ShortcutsCard: View {
    @Bindable var preferences: Preferences
    let home: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("From any app").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 12)
                addMenu
            }
            .padding(.vertical, 8)
            ForEach($preferences.shortcuts) { $shortcut in
                Theme.divider.frame(height: 1)
                // Read now: once the list is changing, reading it through the binding would crash.
                let id = shortcut.id
                ShortcutLine(
                    title: ShortcutList.title(shortcut.action, commands: preferences.savedCommands, home: home, name: Opener.appName),
                    detail: detail(shortcut.action),
                    problem: ShortcutList.problem(
                        with: shortcut, in: preferences.shortcuts, commands: preferences.savedCommands, home: home,
                        refused: preferences.refusedShortcuts, name: Opener.appName),
                    remove: shortcut.action == .open ? nil : { preferences.shortcuts.removeAll { $0.id == id } }
                ) {
                    ShortcutRecorder(id: id, shortcut: $shortcut.keys, recording: $preferences.recordingShortcut)
                }
            }
        }
    }

    private func detail(_ action: SavedShortcut.Action) -> String {
        switch action {
        case .open: "Over Finder it starts in that folder."
        case .folder: "Pathbar, in this folder."
        case .newFile: "An empty text file where Finder is."
        case .warp, .command, .copyPath: "What is selected in Finder, or its folder."
        }
    }

    private var addMenu: some View {
        Menu("Add") {
            ForEach(preferences.savedCommands.filter { $0.target != .warp && CommandList.problem(with: $0, in: preferences.savedCommands, name: Opener.appName) == nil }) { command in
                entry(.command(command.id))
            }
            entry(.warp)
            Divider()
            entry(.newFile)
            entry(.copyPath)
            Divider()
            Button("Folder…") { chooseFolder() }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func entry(_ action: SavedShortcut.Action) -> some View {
        if !preferences.shortcuts.contains(where: { $0.action == action }) {
            Button(ShortcutList.title(action, commands: preferences.savedCommands, home: home, name: Opener.appName)) { add(action) }
        }
    }

    private func add(_ action: SavedShortcut.Action) {
        guard !preferences.shortcuts.contains(where: { $0.action == action }) else { return }
        preferences.shortcuts.append(SavedShortcut(action: action, keys: nil))
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles) = (true, false)
        panel.directoryURL = URL(filePath: home)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path(percentEncoded: false)
        add(.folder(path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path))
    }
}

private struct ShortcutLine<Recorder: View>: View {
    let title: String
    let detail: String
    let problem: String?
    let remove: (() -> Void)?
    @ViewBuilder let recorder: Recorder

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(problem ?? detail).font(.system(size: 12)).foregroundStyle(problem == nil ? Theme.text2 : Theme.cautionText)
            }
            Spacer(minLength: 4)
            recorder
            Button(action: remove ?? {}) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text3)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(remove == nil ? 0 : 1)
            .disabled(remove == nil)
            .accessibilityHidden(remove == nil)
            .accessibilityLabel("Remove \(title)")
        }
        .padding(.vertical, 8)
    }
}
