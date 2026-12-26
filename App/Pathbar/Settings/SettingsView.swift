import AppKit
import FileIndex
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
                .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .ignoresSafeArea())
        window.center()
        // Hiding hands focus back to the app that was in front, so the next shortcut acts on it.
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
    let search: SearchService
    let templates: String
    @State private var newFolder = ""
    @State private var fullDiskAccess = FullDiskAccess.isGranted

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Pathbar").font(.system(size: 20, weight: .semibold))
                section("Shortcuts")
                card {
                    line("Open Pathbar", problem(preferences.launcherShortcutRefused) ?? "From any app. Over Finder it starts in that folder.") {
                        ShortcutRecorder(shortcut: $preferences.launcherShortcut)
                    }
                    separator
                    line("Open in Warp", problem(preferences.warpShortcutRefused) ?? "While Finder is in front: Warp in that folder, without the panel.") {
                        ShortcutRecorder(shortcut: $preferences.warpShortcut)
                    }
                }
                section("Search")
                card {
                    line("Files and folders", status) {
                        HStack {
                            Button("Read again") { search.rebuild() }
                            Button("Delete") { search.erase() }.disabled(search.isErased)
                        }
                    }
                    separator
                    line("Folders left out", "By name, wherever they are. You can still browse them. Hidden folders are always left out.") { EmptyView() }
                    FlowLayout(spacing: 6) {
                        ForEach(preferences.skipped.filter { !$0.hasPrefix(".") }, id: \.self) { name in
                            Button { preferences.skipped.removeAll { $0 == name } } label: {
                                HStack(spacing: 6) {
                                    Text(name)
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.text3)
                                }
                                .font(.system(size: 12))
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(Theme.chip, in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Search \(name) again")
                        }
                        TextField("Add a name", text: $newFolder)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 10)
                            .frame(width: 110, height: 24)
                            .overlay { Capsule().strokeBorder(Theme.keyEdge) }
                            .onSubmit(addFolder)
                    }
                    .padding(.bottom, 12)
                }
                section("Editors")
                card {
                    ForEach(editorChoices, id: \.self) { bundleID in
                        line(Opener.appName(bundleID) ?? bundleID, word(bundleID)) {
                            Toggle("", isOn: chosen(bundleID)).toggleStyle(.switch).labelsHidden().tint(Theme.accentText)
                        }
                        separator
                    }
                    line("Another app", "Any app that opens a folder.") {
                        Button("Add…") { add() }
                    }
                }
                section("New files")
                card {
                    line("Templates", "Files kept in this folder are offered when you type new inside a folder.") {
                        Button("Open Folder") {
                            try? FileManager.default.createDirectory(atPath: templates, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(URL(filePath: templates))
                        }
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

    private var status: String {
        if search.isErased { return "Deleted. It is made again when you choose Read again or reopen Pathbar." }
        return switch search.status {
        case .reading(let count): "Reading, \(count.formatted()) so far."
        case .ready(let count): "\(count.formatted()) names, kept only on this Mac."
        case .failed: "Your home folder could not be read."
        }
    }

    private func addFolder() {
        let name = newFolder.trimmingCharacters(in: .whitespaces)
        newFolder = ""
        guard !name.isEmpty, !name.contains("/"), name != "*", !preferences.skipped.contains(name) else { return }
        preferences.skipped = (preferences.skipped + [name]).sorted()
    }

    private func problem(_ refused: Bool) -> String? {
        if preferences.launcherShortcut == preferences.warpShortcut { return "Both shortcuts use the same keys." }
        return refused ? "macOS refused these keys." : nil
    }

    private var editorChoices: [String] {
        var ids = Editors.known.map(\.bundleID).filter { Opener.appName($0) != nil }
        ids += preferences.editors.filter { !ids.contains($0) && Opener.appName($0) != nil }
        return ids
    }

    private func word(_ bundleID: String) -> String {
        guard case let command? = preferences.commands.first(where: { $0.target == .app(bundleID: bundleID) }) else {
            return "Not offered."
        }
        return "Type \(command.word) inside a folder."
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
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text2).padding(.top, 10)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 14)
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 16))
    }

    private var separator: some View {
        Theme.divider.frame(height: 1)
    }

    private func line(_ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.text2)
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
            Text("With Full Disk Access, Pathbar finds and browses files everywhere, including Desktop, Documents, Downloads and your cloud folders. Without it, it leaves those out and says so. It uses no network.")
                .foregroundStyle(Theme.text2)
            Text("Turn on Pathbar in the list, then quit and reopen it.")
                .foregroundStyle(Theme.text2)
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

/// Puts its children in rows, starting a new one when the width runs out.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return CGSize(width: proposal.width ?? 0, height: places(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, point) in zip(subviews, places(subviews, width: bounds.width).points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func places(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
        var (points, x, y, row): ([CGPoint], CGFloat, CGFloat, CGFloat) = ([], 0, 0, 0)
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, row) = (0, y + row + spacing, 0) }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (points, y + row)
    }
}
