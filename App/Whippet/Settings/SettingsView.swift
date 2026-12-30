import AppKit
import FileIndex
import FinderSync
import WhippetCore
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
        window.title = "Whippet"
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
        if !Unseen.isOn { NSApp.activate() }
        window.present()
    }

    func close() { window.close() }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences
    @Bindable var layout: PanelLayout
    let search: SearchService
    let inside: InsideService
    let templates: String
    let home: String
    @State private var newFolder = ""
    @State private var fullDiskAccess = FullDiskAccess.isGranted
    @State private var login = LoginItem.state
    @State private var loginProblem: String?
    @State private var finderMenu = FIFinderSyncController.isExtensionEnabled

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Whippet").font(.system(size: 20, weight: .semibold))
                section("General")
                card {
                    line("Open at login", loginProblem ?? (login == .needsApproval
                        ? "macOS turned it off. Allow Whippet in the list of login items." : "So the shortcut and the right-click menu are always there.")) {
                        if login == .needsApproval {
                            Button("Open Settings") { LoginItem.openSettings() }
                        } else {
                            toggle("Open at login", isOn: Binding(get: { login == .on }, set: setLogin))
                        }
                    }
                }
                section("Shortcuts")
                card { ShortcutsCard(preferences: preferences, home: home) }
                section("Panel")
                card {
                    line("Opens", "Drag it by the top, and resize it at any edge.") {
                        Picker("Opens", selection: $layout.mode) {
                            Text("Where I left it").tag(PanelPlacement.Mode.remember)
                            Text("Centered").tag(PanelPlacement.Mode.centered)
                            Text("Under the menu bar").tag(PanelPlacement.Mode.underMenuBar)
                        }
                        .labelsHidden().fixedSize()
                    }
                    separator
                    line("Open in the project in front", "As over Finder, for the project open in your terminal or editor. Off, it is only offered.") {
                        toggle("Open in the project in front", isOn: $preferences.opensFrontProject)
                    }
                    separator
                    line("Size and place", "A double-click at the top of the panel does this too.") { Button("Reset") { layout.reset() } }
                }
                section("Paths")
                card {
                    line("⌘C copies", preferences.copiesFromProject ? "From the nearest folder with .git, or from home. ⌥⌘C copies the whole path." : "⌥⌘C copies the path from the project.") {
                        Picker("⌘C copies", selection: $preferences.copiesFromProject) {
                            Text("Whole path").tag(false)
                            Text("From the project").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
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
                    line("Inside files", insideStatus) {
                        toggle("Look inside files", isOn: Binding(get: { inside.isOn }, set: { inside.turn(on: $0); preferences.looksInside = $0 }))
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
                section("Commands")
                card {
                    line("Words", "Typed inside a folder, they act on that folder. They are in the action list too.") {
                        addMenu
                    }
                    ForEach($preferences.savedCommands) { $command in
                        separator
                        // Read now: once the list is changing, reading it through the binding would crash.
                        let id = command.id
                        CommandLine(command: $command, problem: CommandList.problem(with: command, in: preferences.savedCommands, name: Opener.appName)) {
                            preferences.savedCommands.removeAll { $0.id == id }
                        }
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
                section("Right-click menu in Finder")
                card {
                    line("In Finder", finderMenu ? "On, while Whippet is running." : "Off. Turn on Whippet in the list of Finder extensions.") {
                        Button("Open Settings") { FIFinderSyncController.showExtensionManagementInterface() }
                    }
                    separator
                    line("New file", "Text, Markdown and your templates.") { menuSwitch("New file", .newFile) }
                    separator
                    line("Open in", "The commands above.") { menuSwitch("Open in", .openIn) }
                    separator
                    line("Copy path", "Plain, for the shell or from the project.") { menuSwitch("Copy path", .copyPath) }
                }
                section("Access")
                card {
                    line("Full Disk Access", fullDiskAccess ? "On." : "Off. Reopen Whippet after turning it on.") {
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
            (login, loginProblem) = (LoginItem.state, nil)
            finderMenu = FIFinderSyncController.isExtensionEnabled
        }
    }

    private var insideStatus: String {
        let size = inside.size.formatted(.byteCount(style: .file, spellsOutZero: false))
        return switch inside.status {
        case .off: "Off, and nothing of them is kept."
        case .reading(let percent): "Reading them for the first time, \(percent) % so far."
        case .waiting(let percent): "Reading goes on when your Mac is plugged in or its battery is more than half full, \(percent) % so far."
        case .ready(let count): "\(count.formatted()) files read. What they say takes \(size) and stays on this Mac, without passwords and keys."
        case .failed: "What they say could not be saved. Is this Mac out of room?"
        }
    }

    private var status: String {
        if search.isErased { return "Deleted. It is made again when you choose Read again or reopen Whippet." }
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

    private var addMenu: some View {
        Menu("Add") {
            Button("Command Line in Warp") { add("", .shell("")) }
            if !preferences.savedCommands.contains(where: { $0.target == .warp }) { Button("Open in Warp") { add("warp", .warp) } }
            Divider()
            ForEach(CommandList.editors.map(\.bundleID).filter { !has($0) }, id: \.self) { bundleID in
                if let app = Opener.appName(bundleID) { Button(app) { add(app, bundleID) } }
            }
            Button("Other App…") { chooseApp() }
        }
        .fixedSize()
    }

    private func has(_ bundleID: String) -> Bool { preferences.savedCommands.contains { $0.target == .app(bundleID: bundleID) } }

    private func add(_ app: String, _ bundleID: String) {
        add(CommandList.word(for: bundleID, named: app, in: preferences.savedCommands), .app(bundleID: bundleID))
    }

    private func add(_ word: String, _ target: Command.Target) {
        preferences.savedCommands.append(SavedCommand(word: word, target: target))
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(url.deletingPathExtension().lastPathComponent, id)
    }

    private func menuSwitch(_ title: String, _ part: FinderMenu.Parts) -> some View {
        toggle(title, isOn: Binding(
            get: { preferences.menuParts.contains(part) },
            set: { if $0 { preferences.menuParts.insert(part) } else { preferences.menuParts.remove(part) } }))
    }

    private func setLogin(_ isOn: Bool) {
        loginProblem = nil
        do { try LoginItem.set(isOn) } catch { loginProblem = "macOS did not change it: \(error.localizedDescription)" }
        login = LoginItem.state
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent)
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

/// One command: its word, what it does, and a button to remove it.
private struct CommandLine: View {
    @Binding var command: SavedCommand
    let problem: String?
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                CommandIcon(command: Command(word: command.word, title: "", target: command.target), size: 18)
                field("word", $command.word).frame(width: 110)
                switch command.target {
                case .warp: Text("Open in Warp")
                case .app(let bundleID): Text("Open in \(Opener.appName(bundleID) ?? bundleID)").lineLimit(1)
                case .shell(let line):
                    field("npm run dev", Binding(get: { line }, set: { command.target = .shell($0) })).monospaced()
                }
                Spacer(minLength: 0)
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text3)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(command.word)")
            }
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(Theme.cautionText).padding(.leading, 28) }
        }
        .font(.system(size: 13))
        .padding(.vertical, 8)
    }

    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .frame(height: 24)
            .overlay { Capsule().strokeBorder(Theme.keyEdge) }
    }
}

/// The first thing a new owner sees: how to open Whippet, which has no icon in the Dock, and what it asks for.
struct WelcomeView: View {
    let keys: [String]
    let changeKeys: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Text("Press")
                ForEach(keys, id: \.self) { KeyCap(text: $0) }
                Text("in any app")
            }
            .font(.system(size: 20, weight: .semibold))
            Text("That opens Whippet, and closes it again. It lives in the menu bar and has no icon in the Dock. If another app already uses these keys, choose others.")
                .foregroundStyle(Theme.text2)
            Button("Change Keys", action: changeKeys)
            Theme.divider.frame(height: 1).padding(.vertical, 6)
            Text("Let it read your folders").font(.system(size: 15, weight: .semibold))
            Text("With Full Disk Access, Whippet finds and browses files everywhere, including Desktop, Documents, Downloads and your cloud folders. Without it, it leaves those out and says so. It uses no network.")
                .foregroundStyle(Theme.text2)
            Text("Turn on Whippet in the list, then quit and reopen it.")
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
