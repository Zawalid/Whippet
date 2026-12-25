import AppKit
import PathbarCore
import SwiftUI

/// A glass window for settings and the first-run question.
@MainActor
final class SettingsWindow {
    private let window: NSWindow

    init(size: NSSize, view: some View) {
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.title = "Pathbar"
        window.contentView = NSHostingView(
            rootView: view
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .foregroundStyle(Theme.text)
                .pathbarGlass(radius: 16)
                .ignoresSafeArea())
        window.center()
        // Hiding hands focus back to the app that was in front, so the Finder shortcuts work again.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { NSApp.hide(nil) }
        }
    }

    var number: Int { window.windowNumber }

    func present() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences
    @State private var fullDiskAccess = FullDiskAccess.isGranted

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Pathbar").font(.system(size: 20, weight: .semibold))
                section("Shortcuts, while Finder is in front")
                card {
                    line("Address bar", problem(preferences.barShortcutRefused) ?? "Open the bar over the Finder window.") {
                        ShortcutRecorder(shortcut: $preferences.barShortcut)
                    }
                    separator
                    line("Open in Warp", problem(preferences.warpShortcutRefused) ?? "Warp in the folder, without the bar.") {
                        ShortcutRecorder(shortcut: $preferences.warpShortcut)
                    }
                }
                section("Editors")
                card {
                    ForEach(editorChoices, id: \.self) { bundleID in
                        line(Opener.appName(bundleID) ?? bundleID, word(bundleID)) {
                            Toggle("", isOn: chosen(bundleID)).toggleStyle(.switch).labelsHidden().tint(Theme.mint)
                        }
                        separator
                    }
                    line("Another app", "Any app that opens a folder.") {
                        Button("Add…") { add() }
                    }
                }
                section("Access")
                card {
                    line("Full Disk Access", fullDiskAccess ? "On." : "Off. Reopen Pathbar after turning it on.") {
                        Button("Open Settings") { FullDiskAccess.openSettings() }
                    }
                    separator
                    line("Control Finder", "macOS asks the first time. It is listed under Automation.") {
                        Button("Open Settings") { FullDiskAccess.openAutomationSettings() }
                    }
                }
            }
            .padding(26)
        }
        .scrollIndicators(.never)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            fullDiskAccess = FullDiskAccess.isGranted
        }
    }

    private func problem(_ refused: Bool) -> String? {
        if preferences.barShortcut == preferences.warpShortcut { return "Both shortcuts use the same keys." }
        return refused ? "macOS refused these keys." : nil
    }

    private var editorChoices: [String] {
        var ids = Editors.known.map(\.bundleID).filter { Opener.appName($0) != nil }
        ids += preferences.editors.filter { !ids.contains($0) && Opener.appName($0) != nil }
        return ids
    }

    private func word(_ bundleID: String) -> String {
        guard case let command? = preferences.commands.first(where: { $0.target == .app(bundleID: bundleID) }) else {
            return "Not in the bar."
        }
        return "Type \(command.word) in the bar."
    }

    private func chosen(_ bundleID: String) -> Binding<Bool> {
        Binding(
            get: { preferences.editors.contains(bundleID) },
            set: { on in
                preferences.editors.removeAll { $0 == bundleID }
                if on { preferences.editors.append(bundleID) }
            })
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        if !preferences.editors.contains(id) { preferences.editors.append(id) }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim).padding(.top, 10)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 14)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16))
    }

    private var separator: some View {
        Theme.line.frame(height: 1)
    }

    private func line(_ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.vertical, 8)
    }
}

struct WelcomeView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Let Pathbar read your folders").font(.system(size: 20, weight: .semibold))
            Text("With Full Disk Access, Pathbar can complete folder names everywhere, including Desktop, Documents and Downloads. Without it the bar still works and says what it cannot read. Pathbar has no network access.")
                .foregroundStyle(Theme.dim)
            Text("Turn on Pathbar in the list, then quit and reopen it.")
                .foregroundStyle(Theme.dim)
            Spacer()
            HStack {
                Spacer()
                Button("Not now", action: done)
                Button("Open System Settings") {
                    FullDiskAccess.openSettings()
                    done()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(26)
    }
}
