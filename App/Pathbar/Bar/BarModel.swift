import AppKit
import PathbarCore

enum BarKey {
    case close, run, complete, up, settings
    case move(Int)
    case copy(CopyForm)
}

enum CopyForm: CaseIterable {
    case plain, quoted, fromProject

    var title: String {
        switch self {
        case .plain: "Copy path"
        case .quoted: "Copy quoted for the shell"
        case .fromProject: "Copy path from the project"
        }
    }
}

struct Notice: Equatable {
    enum Action { case fullDiskAccess, automation }
    var text: String
    var action: Action?
}

@MainActor
@Observable
final class BarModel {
    private(set) var context = FinderContext()
    var text = ""
    private(set) var pristine = true
    private(set) var rowList = RowList()
    private(set) var highlighted = 0
    /// True once the arrows have been used, so Return means the highlighted row.
    private(set) var moved = false
    private(set) var notice: Notice?
    /// Changes when the text field should take focus and select everything.
    private(set) var focusToken = 0

    private(set) var commands: [Command] = []
    let home: String

    @ObservationIgnored private var cache: [String: Listing] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var fullDiskAccess = true
    @ObservationIgnored private var generation = 0
    /// Return was pressed while the folder was still being read.
    @ObservationIgnored private var returnWaiting = false

    @ObservationIgnored var finder = FinderBridge()
    /// Set for the demo: listings come from here instead of the disk.
    @ObservationIgnored var sample: ((String) -> Listing)?
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    /// Wraps a move that must not close the bar.
    @ObservationIgnored var keepingOpen: (() -> Void) -> Void = { $0() }

    init(home: String = NSHomeDirectory()) {
        self.home = home
    }

    func open(context: FinderContext, commands: [Command], notice: Notice? = nil) {
        generation += 1
        cache = [:]
        loading = []
        fullDiskAccess = sample != nil || FullDiskAccess.isGranted
        self.commands = commands
        show(context)
        if let notice { self.notice = notice }
    }

    private func show(_ context: FinderContext) {
        self.context = context
        text = context.folder.map { PathForms.display($0, home: home) } ?? ""
        pristine = true
        moved = false
        highlighted = 0
        notice = nil
        returnWaiting = false
        if context.folder == nil { notice = Notice(text: "This window does not show a folder. Type a path to go to one.") }
        focusToken += 1
        rebuild()
    }

    func edited(_ new: String) {
        guard new != text else { return }
        text = new
        pristine = false
        moved = false
        highlighted = 0
        notice = nil
        returnWaiting = false
        rebuild()
    }

    private func rebuild() {
        rowList = Rows.build(
            input: text, pristine: pristine, folder: context.folder, home: home,
            commands: context.folder == nil ? [] : commands,
            list: { listing($0) }, exists: { FileManager.default.fileExists(atPath: $0) })
        if highlighted >= rowList.all.count { highlighted = 0 }
    }

    /// Folders are read off the main thread so a large or slow one never delays typing.
    private func listing(_ folder: String) -> Listing {
        if let sample { return sample(folder) }
        if let cached = cache[folder] { return cached }
        if loading.insert(folder).inserted {
            let (home, access, current) = (home, fullDiskAccess, generation)
            Task.detached(priority: .userInitiated) {
                let listing = Completion.list(folder, home: home, hasFullDiskAccess: access)
                await MainActor.run { [weak self] in
                    guard let self, current == self.generation else { return }
                    self.cache[folder] = listing
                    self.rebuild()
                    if self.returnWaiting, !self.rowList.loading {
                        self.returnWaiting = false
                        self.run()
                    }
                }
            }
        }
        return .loading
    }

    var selectedRow: Row? {
        rowList.all.indices.contains(highlighted) ? rowList.all[highlighted] : nil
    }

    /// Whether Return acts on the highlighted row, and so which row shows the Return key.
    var returnRunsRow: Bool {
        moved || rowList.returnRunsSelection
    }

    /// The item copying acts on: the one selected item, or the folder.
    var copyTarget: String? {
        context.selection ?? context.folder
    }

    var returnLabel: String {
        guard returnRunsRow, let row = selectedRow else { return "Go there" }
        switch row.kind {
        case .folder: return "Go there"
        case .file: return "Show file"
        case .command(let command):
            switch command.target {
            case .warp: return "Open Warp"
            case .app(let id): return "Open \(Opener.appName(id) ?? "editor")"
            }
        }
    }

    // MARK: Keys

    func handle(_ key: BarKey) {
        switch key {
        case .close: close()
        case .run: run()
        case .complete: complete()
        case .up: up()
        case .settings: openSettings()
        case .copy(let form): copy(form)
        case .move(let step):
            let count = rowList.all.count
            guard count > 0 else { return }
            // The first press only takes hold of the list; in a path view the first row is not yet what Return does.
            highlighted = returnRunsRow ? (highlighted + step + count) % count : (step > 0 ? 0 : count - 1)
            moved = true
        }
    }

    func click(_ row: Row) {
        perform(row)
    }

    private func run() {
        if returnRunsRow, let row = selectedRow {
            perform(row)
            return
        }
        // An untouched path is the folder already shown, whatever characters its name has.
        if pristine { return close() }
        // What Return means depends on the folder's contents, so it waits for them.
        if rowList.loading, !FileManager.default.fileExists(atPath: PathInput.absolute(PathInput.clean(text), folder: context.folder, home: home) ?? "") {
            returnWaiting = true
            return
        }
        switch PathInput.parse(text, folder: context.folder, home: home, commands: commands) {
        case .empty: close()
        case .path(let path): go(path)
        case .command: notice = Notice(text: "Commands need a folder.")
        case .query: notice = Notice(text: "Nothing here matches \u{201C}\(PathInput.clean(text))\u{201D}.")
        }
    }

    private func perform(_ row: Row) {
        switch row.kind {
        case .folder(let path), .file(let path): go(path)
        case .command(let command):
            guard let folder = context.folder else { return }
            if let problem = Opener.run(command, folder: folder) {
                notice = Notice(text: problem)
            } else {
                close()
            }
        }
    }

    /// A folder is opened in the window; a file or a package is revealed.
    private func go(_ path: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            notice = Notice(text: "Nothing at \(PathForms.display(path, home: home)).")
            return
        }
        let isPackage = (try? URL(filePath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
        reporting {
            if isDirectory.boolValue, !isPackage {
                if path != context.folder { try finder.go(to: path, windowID: context.windowID) }
            } else {
                try finder.reveal(path, windowID: context.windowID)
            }
            close()
        }
    }

    private func up() {
        guard let folder = context.folder, let parent = PathForms.parent(folder) else { return }
        reporting {
            var failure: Error?
            keepingOpen {
                do {
                    var next = context
                    // Going up from the Desktop opens a window, which the next step has to drive.
                    next.windowID = try finder.go(to: parent, windowID: context.windowID, activate: context.windowID == nil)
                    next.folder = parent
                    next.selection = nil
                    show(next)
                } catch {
                    failure = error
                }
            }
            if let failure { throw failure }
        }
    }

    private func complete() {
        guard let row = selectedRow else { return }
        switch row.kind {
        case .command(let command):
            edited(command.word)
        case .folder, .file:
            let isFolder = if case .folder = row.kind { true } else { false }
            var base = PathInput.clean(text)
            if pristine { base = text.hasSuffix("/") ? text : text + "/" }
            edited(Completion.completed(input: base, entry: row.title, isFolder: isFolder))
        }
    }

    func copy(_ form: CopyForm) {
        guard let target = copyTarget else {
            notice = Notice(text: "There is no folder to copy.")
            return
        }
        let value: String
        switch form {
        case .plain: value = target
        case .quoted: value = PathForms.shellQuoted(target)
        case .fromProject:
            guard let relative = PathForms.projectRelative(target, hasGit: { FileManager.default.fileExists(atPath: $0 + "/.git") }) else {
                notice = Notice(text: "No project here: no folder above has .git.")
                return
            }
            value = relative
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        notice = Notice(text: "Copied \(PathForms.display(value, home: home))")
    }

    private func reporting(_ work: () throws -> Void) {
        do {
            try work()
        } catch FinderError.notAllowed {
            notice = .notAllowed
        } catch FinderError.failed(let message) {
            notice = Notice(text: message)
        } catch {
            notice = Notice(text: error.localizedDescription)
        }
    }

    var listNotice: Notice? {
        rowList.notice.map {
            Notice(text: $0, action: !fullDiskAccess && $0.contains("Full Disk Access") ? .fullDiskAccess : nil)
        }
    }
}

extension Notice {
    static let notAllowed = Notice(
        text: "Pathbar needs permission to control Finder. Turn on Finder under Pathbar in Automation.",
        action: .automation)
}
