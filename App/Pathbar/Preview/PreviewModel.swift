import AppKit
import FileIndex
import Inside
import PathbarCore
import PDFKit

/// What is shown beside the list.
@MainActor
@Observable
final class PreviewModel {
    enum Content {
        case nothing
        /// Until it is read, and for what cannot be shown.
        case icon(CGImage?)
        case text(NSAttributedString, lineStarts: [Int], wraps: Bool)
        case picture(CGImage)
        case pdf(PDFDocument)
        case folder([FolderContents.Item], count: Int, icon: CGImage?)
        /// The top folder of a project, with what is in it where there is no Git.
        case project(icon: CGImage?, items: [FolderContents.Item], count: Int, hasGit: Bool)
        /// What changed in a file since the last commit.
        case changes(NSAttributedString, signs: [GitDiff.Line.Kind?])
        case quickLook(URL)
        /// What is in a ZIP file.
        case archive(ArchiveList)
        /// Only in the cloud, with its size.
        case cloud(Int64)
        /// The marked items together.
        case several([LauncherRow], icons: [CGImage])
        /// How much room it takes, with its icon when that is all there is to show.
        case space(SpaceSheet, icon: CGImage?)
        /// What a script does and how it is run.
        case script(ScriptSheet)
        /// One version of a file.
        case version(VersionShown)
        /// What a commit did.
        case commit(CommitSheet)
    }

    struct Detail: Equatable, Identifiable {
        enum Tint { case none, changed, new, lines, counts }

        var label: String
        var value: String
        var tint = Tint.none
        var id: String { label }

        init(_ label: String, _ value: String, _ tint: Tint = .none) { (self.label, self.value, self.tint) = (label, value, tint) }
    }

    private(set) var row: LauncherRow?
    private(set) var content = Content.nothing
    /// The table under it.
    private(set) var details: [Detail] = []
    /// Above that table.
    var heading: String { if case .space(let sheet, _) = content { sheet.heading } else { "Details" } }
    /// What went wrong, under its icon.
    private(set) var problem: String?
    /// Names of the marked items; one alone is named by its row.
    private(set) var title = ""
    /// Where it says what was looked for inside files, and which of those is shown.
    private(set) var finds: PreviewFinds?
    private(set) var place = 0
    @ObservationIgnored private var finding: InsideQuery?
    /// "1 of 6", in a document of several pages.
    var page: String?
    /// The keyboard is in it.
    var isFocused = false
    /// What had the keyboard is gone, so typing goes on in the field.
    @ObservationIgnored var returnFocus: () -> Void = {}
    private(set) var isDownloading = false

    /// Something in it that takes keys, while it is on the screen.
    @ObservationIgnored weak var scroller: (any PreviewScroller)?
    @ObservationIgnored var hasAccess = false
    @ObservationIgnored let home: String
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// What was asked for last, shown or still on its way.
    @ObservationIgnored private var wanted: LauncherRow?
    @ObservationIgnored private var together: [LauncherRow] = []
    /// It is about the room things take.
    @ObservationIgnored private var question: SpaceQuestion?

    @ObservationIgnored let git: GitService
    /// A changed file shows what changed, until the whole file was asked for.
    private(set) var showsWholeFiles = false
    /// The file shown has lines that changed.
    private(set) var hasChanges = false
    /// What Git said about the file when it was read.
    @ObservationIgnored private var mark: GitMark?

    // The home of a project: see PreviewProject.
    @ObservationIgnored var sources: (() -> ProjectSources)?
    var overview: (path: String, value: ProjectOverview)?
    /// How high the pane is, for how much of a project is listed.
    @ObservationIgnored var height: () -> Double = { 498 }
    @ObservationIgnored var keptProjects: [String: Kept] = [:]
    @ObservationIgnored var projectStop: Flag?
    /// How long its files and its scripts took to read.
    @ObservationIgnored var projectTook: (files: Duration, scripts: Duration)?
    /// Its commits were looked for, found or not.
    private(set) var logRead: String?
    /// Where the keyboard is in it.
    var spot = 0
    /// The folder that was gone into, which is shown in place of what is highlighted there.
    @ObservationIgnored private var arrival: LauncherRow?
    /// The pointer is over the pane.
    @ObservationIgnored var pointerCame: () -> Void = {}
    /// What a click in it does.
    @ObservationIgnored var openItem: (ProjectOverview.Item) -> Void = { _ in }

    // The versions of a file: see PreviewHistory.
    /// Of the file shown last, for its "History" part.
    private(set) var history: (path: String, value: GitHistory)?
    /// Read since the panel opened, so that going back to a file shows its part at once.
    @ObservationIgnored private(set) var known: [String: GitHistory] = [:]
    /// The same for a folder or project: its commits.
    private(set) var log: (path: String, value: GitLog)?
    @ObservationIgnored private(set) var knownLogs: [String: GitLog] = [:]
    @ObservationIgnored var historyStop: Flag?
    /// Lists the files of the commit shown, beginning with one of them.
    @ObservationIgnored var openFile: (String?) -> Void = { _ in }
    /// The key for the history shows that of this one.
    @ObservationIgnored var isOnKey: (LauncherRow) -> Bool = { _ in true }
    /// Shows all versions of a file, beginning with one of them.
    @ObservationIgnored var openHistory: (LauncherRow, String?) -> Void = { _, _ in }
    /// Looks at the version shown in another way.
    @ObservationIgnored var chooseLook: (VersionLook) -> Void = { _ in }
    /// The version shown, or on its way.
    @ObservationIgnored private var version: VersionQuestion?
    @ObservationIgnored private var versionStop: Flag?
    /// The one that is really shown, and whether all is known about it.
    @ObservationIgnored private var versionShown: (question: VersionQuestion, isWhole: Bool)?

    init(home: String, git: GitService) { (self.home, self.git) = (home, git) }

    /// The table for a project. Its lines are there at once and filled when Git answers, so that nothing moves.
    var gitWords: [GitMark.Word] {
        guard case .project(_, _, _, true) = content, git.reader != nil, let row, let state = git.states[row.path] else { return [] }
        return ProjectOverview.words(state)
    }

    /// The line of the place shown.
    var line: Int? { finds.flatMap { $0.pages == nil && $0.numbers.indices.contains(place) ? $0.numbers[place] : nil } }

    /// With the line or page of the place shown.
    var shownDetails: [Detail] {
        guard let finds, finds.numbers.indices.contains(place), !details.isEmpty else { return details }
        let number = finds.numbers[place]
        var all = details.filter { $0.label != "Pages" }
        all.insert(finds.pages.map { Detail("Page", "\(number) of \($0.formatted())") } ?? Detail("Line", number.formatted()), at: min(1, all.count))
        return all
    }

    /// To the next place, or the one before, and around. False when nothing was looked for in it.
    func step(_ step: Int) -> Bool {
        guard let finds, finds.count > 0 else { return false }
        place = (place + step + finds.count) % finds.count
        return true
    }

    private func use(_ new: PreviewFinds?) { (finds, place) = (new, new?.start ?? 0) }

    /// The lines that changed, or the whole file. False when there is nothing to choose.
    func toggleChanges() -> Bool {
        guard hasChanges else { return false }
        showsWholeFiles.toggle()
        // What had the keyboard is replaced.
        dropFocus()
        readAgain()
        return true
    }

    /// Git said something new about what is shown.
    func marksChanged() {
        // Until the next one is read, what is shown is not what `mark` is about.
        guard question == nil, finding == nil, let row, row.path == wanted?.path, !row.isFolder, case let new = git.mark(for: row.path, isFolder: false), new != mark, new?.hasLines == true || mark?.hasLines == true else { return }
        readAgain()
    }

    /// Follows the highlight, once it has rested. On a marked item it shows all of them.
    /// `finding` is what the file was found by, when that was not its name.
    /// `arriving` is the folder that was gone into, shown if it is the top of a project.
    func follow(_ new: LauncherRow?, among marks: [LauncherRow] = [], finding query: InsideQuery? = nil, space: SpaceQuestion? = nil, arriving: LauncherRow? = nil) {
        if version != nil { leaveVersion() }
        if let space, let new { return weigh(new, among: marks, space) }
        if question != nil { (question, wanted, together) = (nil, nil, []) }
        if marks.count > 1, let new, marks.contains(where: { $0.path == new.path }) { return show(marks) }
        together = []
        // The list is often made again with the same item highlighted.
        let isOther = switch content {
        case .script, .version, .commit: true
        default: false
        }
        guard isOther || new?.id != wanted?.id || new?.path != wanted?.path || new?.hit != wanted?.hit || query != finding || arriving?.path != arrival?.path else { return }
        (wanted, finding, arrival) = (new, query, arriving)
        waiting?.cancel()
        generation += 1
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            if !Task.isCancelled { self?.read(new) }
        }
    }

    private func leaveVersion() {
        versionStop?.withLock { $0 = true }
        (version, versionStop, versionShown) = (nil, nil, nil)
    }

    /// The size of it, made again while more becomes known. What is shown stays until then.
    private func weigh(_ new: LauncherRow, among marks: [LauncherRow], _ asked: SpaceQuestion) {
        let all = marks.count > 1 && marks.contains { $0.path == new.path } ? marks : []
        guard question != asked || wanted != new || together != all else { return }
        let isSame = question != nil && wanted?.path == new.path && together.map(\.path) == all.map(\.path)
        (question, wanted, together, finding) = (asked, new, all, nil)
        waiting?.cancel()
        generation += 1
        let (current, home) = (generation, home)
        waiting = Task { [weak self] in
            if !isSame { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled else { return }
            PreviewReader.queue.async {
                let sheet = all.isEmpty ? asked.sheet(new, home: home) : SpaceSheet(all, free: asked.free) ?? asked.sheet(new, home: home)
                let answer = PreviewReader.Answer(content: .space(sheet, icon: sheet.showsIcon ? PreviewReader.icon(new.path) : nil), details: sheet.facts.map { Detail($0.label, $0.value) })
                DispatchQueue.main.async {
                    guard let self, current == self.generation else { return }
                    if !isSame { self.dropFocus() }
                    (self.row, self.content, self.details, self.problem) = (sheet.isSeveral ? nil : new, answer.content, answer.details, nil)
                    (self.title, self.page, self.hasChanges, self.isDownloading) = (sheet.isSeveral ? all.map(\.name).joined(separator: ", ") : new.name, nil, false, false)
                    self.use(nil)
                }
            }
        }
    }

    /// Known already, so it is there at once.
    func show(_ sheet: ScriptSheet?) {
        waiting?.cancel()
        leaveVersion()
        generation += 1
        (waiting, wanted, together, finding, question, mark) = (nil, nil, [], nil, nil, nil)
        use(nil)
        (row, problem, page, hasChanges, isDownloading) = (nil, nil, nil, false, false)
        (content, title, details) = (sheet.map(Content.script) ?? .nothing, sheet?.title ?? "", sheet?.facts.map { Detail($0.label, $0.value) } ?? [])
        dropFocus()
    }

    /// Known already, as a script is.
    func show(_ sheet: CommitSheet) {
        if case .commit(let old) = content, old == sheet { return }
        // Its lines were counted since.
        let isSame = if case .commit(let old) = content { old.hash == sheet.hash && old.title == sheet.title } else { false }
        waiting?.cancel()
        historyStop?.withLock { $0 = true }
        leaveVersion()
        generation += 1
        (waiting, wanted, together, finding, question, mark, historyStop) = (nil, nil, [], nil, nil, nil, nil)
        use(nil)
        (row, problem, page, hasChanges, isDownloading) = (nil, nil, nil, false, false)
        (content, title, details) = (.commit(sheet), sheet.title, Self.details(sheet.facts, sheet.added, sheet.removed))
        if !isSame { dropFocus() }
    }

    func learn(_ found: GitLog?, of path: String) {
        logRead = path
        knownLogs[path] = found
        log = found.map { (path, $0) }
    }

    func learn(_ found: GitHistory?, of path: String) {
        known[path] = found
        history = found.map { (path, $0) }
    }

    /// Whether the version shown can be looked at in several ways.
    var hasLooks: Bool { if case .version(let shown) = content { shown.hasLooks } else { false } }

    /// What is known of a version is there at once, and its lines a moment later.
    func show(_ question: VersionQuestion?) {
        guard question == nil || question != version else { return }
        waiting?.cancel()
        versionStop?.withLock { $0 = true }
        generation += 1
        let (last, isSame) = (version, question.map { versionShown?.question.isAbout($0) == true } ?? false)
        (waiting, wanted, together, finding, self.question, mark, version, versionStop) = (nil, nil, [], nil, nil, nil, question, nil)
        historyStop?.withLock { $0 = true }
        historyStop = nil
        use(nil)
        (row, problem, page, hasChanges, isDownloading) = (nil, nil, nil, false, false)
        guard let question else {
            (content, title, details, versionShown) = (.nothing, "", [], nil)
            return dropFocus()
        }
        let sheet = VersionSheet(question.row, title: question.title, in: question.history)
        if last?.isAbout(question) != true { dropFocus() }
        let take: @MainActor (VersionShown.Body) -> Void = { [self] body in
            (content, title) = (.version(VersionShown(sheet: sheet, look: question.look, hasLooks: question.hasLooks && !body.isFinal, body: body)), question.title)
            if versionShown?.question.isAbout(question) != true { (details, versionShown) = (Self.details(sheet), (question, false)) }
        }
        // The lines before it stay for the moment it takes, unless they are of something else.
        if case .version(var shown) = content, isSame {
            shown.look = question.look
            content = .version(shown)
        } else if case .version = content {} else {
            take(.waiting)
        }
        let (asked, stopped, isWhole) = (generation, Flag(), isSame && versionShown?.isWhole == true)
        versionStop = stopped
        var reader = question.reader
        reader.isStopped = { stopped.withLock { $0 } }
        let mine = VersionQuestion(reader: reader, state: question.state, file: question.file, history: question.history, row: question.row, title: question.title, look: question.look)
        let late = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, asked == self.generation else { return }
            take(.waiting)
        }
        waiting = Task { [weak self] in
            // Going through many only reads the one where it rests.
            if last != nil, last?.isAbout(question) != true { try? await Task.sleep(for: .milliseconds(40)) }
            guard !Task.isCancelled else { return late.cancel() }
            PreviewReader.queue.async {
                let body = Read(body: VersionReader(question: mine).read())
                DispatchQueue.main.async {
                    late.cancel()
                    guard let self, asked == self.generation else { return }
                    take(body.body)
                }
                guard !isWhole, let version = mine.row.version, mine.row.file == nil, let others = mine.reader.others(mine.state, version) else { return }
                DispatchQueue.main.async {
                    guard let self, asked == self.generation else { return }
                    self.details = Self.details(VersionSheet(mine.row, title: mine.title, in: mine.history, others: others))
                    self.versionShown = (mine, true)
                }
            }
        }
    }

    /// Made on the reading thread and handed over once.
    private struct Read: @unchecked Sendable { let body: VersionShown.Body }

    private static func details(_ sheet: VersionSheet) -> [Detail] { details(sheet.facts, sheet.added, sheet.removed) }

    private static func details(_ facts: [VersionSheet.Fact], _ added: Int?, _ removed: Int?) -> [Detail] {
        var all = facts.map { Detail($0.label, $0.value) }
        let counts = [(added, "added"), (removed, "removed")].compactMap { count, word in count.flatMap { $0 > 0 ? "\($0.formatted()) \(word)" : nil } }
        if !counts.isEmpty, all.first?.label == "Version" { all.insert(Detail("Lines", counts.joined(separator: ", "), .counts), at: 1) }
        return all
    }

    /// Changes with what it is about.
    var subject: String {
        switch content {
        case .script(let sheet): sheet.folder + sheet.command
        case .version(let shown): "version " + shown.sheet.title + shown.sheet.said
        case .commit(let sheet): "commit " + (sheet.hash ?? "")
        default: row?.path ?? title
        }
    }

    private func show(_ marks: [LauncherRow]) {
        guard marks != together else { return }
        waiting?.cancel()
        generation += 1
        (waiting, wanted, together, isDownloading, page, hasChanges) = (nil, nil, marks, false, nil, false)
        dropFocus()
        finding = nil
        use(nil)
        (row, content, details, problem, title) = (nil, .several(marks, icons: []), [Detail("Marked", "\(marks.count) items")], nil, marks.map(\.name).joined(separator: ", "))
        let asked = generation
        PreviewReader.queue.async { [weak self] in
            let answer = PreviewReader.together(marks)
            DispatchQueue.main.async {
                guard let self, asked == self.generation else { return }
                (self.content, self.details) = (answer.content, answer.details)
            }
        }
    }

    func clear() {
        waiting?.cancel()
        (waiting, wanted, together, title, page) = (nil, nil, [], "", nil)
        (showsWholeFiles, hasChanges, mark, finding, question) = (false, false, nil, nil, nil)
        use(nil)
        generation += 1
        (row, content, details, problem, isDownloading) = (nil, .nothing, [], nil, false)
        historyStop?.withLock { $0 = true }
        versionStop?.withLock { $0 = true }
        (history, known, historyStop, version, versionStop, versionShown) = (nil, [:], nil, nil, nil, nil)
        (log, knownLogs, logRead) = (nil, [:], nil)
        projectStop?.withLock { $0 = true }
        (overview, keptProjects, projectStop, arrival) = (nil, [:], nil, nil)
        dropFocus()
    }

    private func dropFocus() {
        guard isFocused else { return }
        isFocused = false
        returnFocus()
    }

    /// The file changed, or came down from the cloud.
    func readAgain() { if question == nil { read(wanted ?? row) } }

    private func read(_ new: LauncherRow?) {
        generation += 1
        isDownloading = false
        // On the shelf and not to be had: its name and why.
        if let new, case .lost(let why) = new.kind {
            (row, content, details, problem, title, page, hasChanges) = (nil, .icon(nil), [], why, new.name, nil, false)
            use(nil)
            dropFocus()
            return
        }
        guard let new, new.exists, !new.isCommand else {
            (row, content, details, problem, title, page, hasChanges) = (nil, .nothing, [], nil, "", nil, false)
            use(nil)
            dropFocus()
            return
        }
        let asked = generation
        let arriving = arrival
        mark = git.mark(for: new.path, isFolder: new.isFolder)
        // One found by what it says is shown whole, at that place.
        let state = finding == nil && !new.isFolder && mark?.hasLines == true ? git.state(for: new.path) : nil
        var reader = PreviewReader(row: new, home: home, hasAccess: hasAccess, git: git.reader, state: state, showsChanges: !showsWholeFiles, finding: finding)
        reader.rules = sources?().rules
        // What takes longer shows its icon meanwhile, and never what was there before.
        let late = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            // On the way into a project what was shown is most likely its home already.
            guard !Task.isCancelled, arriving == nil, let self, asked == self.generation else { return }
            (self.row, self.content, self.details, self.problem, self.title, self.page, self.hasChanges) = (new, .icon(nil), [], nil, new.name, nil, false)
            self.use(nil)
            self.dropFocus()
        }
        let first = reader
        PreviewReader.queue.async { [weak self] in
            var reader = first, shown = new
            if let arriving, reader.isProjectTop(arriving.path) { (reader.row, reader.state, reader.finding, shown) = (arriving, nil, nil, arriving) }
            let answer = reader.read()
            let (read, used) = (shown, reader)
            DispatchQueue.main.async {
                let new = read
                late.cancel()
                guard let self, asked == self.generation else { return }
                if self.row?.path != new.path {
                    self.dropFocus()
                        }
                (self.row, self.content, self.details, self.problem, self.title, self.page) = (new, answer.content, answer.details, answer.problem, new.name, nil)
                self.hasChanges = answer.hasChanges
                self.use(answer.finds)
                self.history = self.known[new.path].map { (new.path, $0) }
                self.log = self.knownLogs[new.path].map { (new.path, $0) }
                self.askHistory(of: new)
                self.askProject(of: new)
                // Git may have said more while this was read.
                self.marksChanged()
            }
            if let query = used.finding, case .picture = answer.content {
                let frames = FileText.places(of: query, inPicture: read.path)
                DispatchQueue.main.async {
                    guard let self, asked == self.generation, !frames.isEmpty else { return }
                    self.use(PreviewFinds(marks: .picture(frames)))
                }
            }
            // This can take a while in a project with a long history.
            guard answer.wantsCommit, let commit = used.lastCommit() else { return }
            DispatchQueue.main.async {
                guard let self, asked == self.generation else { return }
                for index in self.details.indices {
                    if self.details[index].label == "Last commit" { self.details[index].value = commit.subject }
                    if self.details[index].label == "When" { self.details[index].value = commit.when() }
                }
            }
        }
    }

    /// Told which one is on this Mac now.
    @ObservationIgnored var downloaded: ((String) -> Void)?

    /// Only ever from the button.
    func download() {
        guard case .cloud = content, let row, !isDownloading else { return }
        isDownloading = true
        let (asked, path) = (generation, row.path)
        PreviewReader.queue.async { [weak self] in
            let isDone = PreviewReader.fetch(path)
            DispatchQueue.main.async {
                guard let self else { return }
                if isDone { self.downloaded?(path) }
                guard asked == self.generation else { return }
                self.isDownloading = false
                if isDone { self.readAgain() } else { self.problem = "It could not be downloaded." }
            }
        }
    }

    /// Whether the keyboard can go into it.
    var canStepIn: Bool {
        switch content {
        case .text, .pdf, .changes: true
        case .version(let shown):
            switch shown.body {
            case .lines, .whole: true
            default: false
            }
        default: false
        }
    }
}

extension LauncherRow {
    var isCommand: Bool { if case .command = kind { true } else { false } }
}

/// Reads one item, away from the main thread, and never downloads anything.
struct PreviewReader: Sendable {
    /// Made on the reading thread and handed over once.
    struct Answer: @unchecked Sendable {
        var content: PreviewModel.Content
        var details: [PreviewModel.Detail] = []
        var problem: String?
        var hasChanges = false
        var finds: PreviewFinds?
        /// Its last commit is still to be found.
        var wantsCommit = false
    }

    var row: LauncherRow
    let home: String
    let hasAccess: Bool
    var git: GitReader?
    /// For telling whether a folder is the top of a project.
    var rules: IndexRules?
    /// The project of a file that changed in it.
    var state: GitState?
    var showsChanges = false
    /// What to mark in it.
    var finding: InsideQuery?

    static let queue = DispatchQueue(label: "com.zawalid.pathbar.preview", qos: .userInitiated, attributes: .concurrent)
    /// More than the pane can show.
    private static let shownItems = 40
    /// Pictures are read no larger than the pane can be on a sharp screen.
    private static let pixels = 2200
    /// The rest of a long file stays in one colour.
    private static let coloured = 400_000

    func read() -> Answer { withDownloads(allowed: false) { answer() } }

    static func fetch(_ path: String) -> Bool {
        withDownloads(allowed: true) {
            let file = Darwin.open(path, O_RDONLY | O_CLOEXEC)
            guard file >= 0 else { return false }
            defer { Darwin.close(file) }
            var byte: UInt8 = 0
            return Darwin.read(file, &byte, 1) >= 0
        }
    }

    func isProjectTop(_ folder: String) -> Bool {
        guard let rules, hasAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return false }
        return withDownloads(allowed: false) { ScriptFinder(home: home, rules: rules, git: git, hasAccess: hasAccess).isTop(folder) }
    }

    private func answer() -> Answer {
        // Without Full Disk Access, looking inside would make macOS ask.
        guard hasAccess || !ProtectedPlaces.asksPermission(row.path, home: home) else { return Answer(content: .icon(Self.icon(row.path))) }
        guard let facts = ItemFacts.read(row.path) else { return Answer(content: .icon(nil), problem: "No longer there") }
        let isPackage = !row.isFolder && facts.isFolder
        func answer(_ content: PreviewModel.Content, _ own: [PreviewModel.Detail] = [], problem: String? = nil) -> Answer {
            var details = [PreviewModel.Detail("Where", PathForms.display(PathForms.parent(row.path) ?? "/", home: home))]
            if !row.isFolder { details.append(.init("Kind", PreviewKind.words(row.name))) }
            details += own
            if !facts.isFolder { details.append(.init("Size", Self.size(facts.size))) }
            details.append(.init("Changed", DateGroups.sentence(facts.changed)))
            // Some disks do not keep it.
            if facts.created.timeIntervalSince1970 > 0 { details.append(.init("Created", DateGroups.sentence(facts.created))) }
            return Answer(content: content, details: details, problem: problem)
        }
        func icon(_ problem: String? = nil) -> Answer { answer(.icon(Self.icon(row.path)), problem: problem) }
        if row.isFolder {
            guard let contents = try? FolderContents.read(row.path, downloads: false) else { return icon() }
            let items = contents.items.filter { !$0.isHidden }
            if isProjectTop(row.path) {
                let hasGit = GitReader.isProject(row.path, home: home)
                return answer(.project(icon: Self.icon(row.path), items: hasGit ? [] : Array(items.prefix(Self.shownItems)), count: items.count, hasGit: hasGit), [holds(items.count)])
            }
            return answer(
                .folder(Array(items.prefix(Self.shownItems)), count: items.count, icon: Self.icon(row.path)),
                [holds(items.count)])
        }
        if facts.isCloudOnly { return answer(.cloud(facts.size)) }
        // Quick Look cannot mark anything in Office files, so their text is shown.
        let ending = (row.name as NSString).pathExtension.lowercased()
        if let finding, InsideKind.packed.contains(ending), ending != "pdf", let text = FileText.read(row.path).map({ String($0.prefix(500_000)) }), let finds = PreviewFinds.inText(text, finding, starts: [], hit: nil) {
            var page = answer(.text(TextPreview.page(text), lineStarts: [], wraps: true))
            page.finds = finds
            return page
        }
        switch PreviewKind.of(row.name) {
        case .icon: return icon()
        case .quickLook: return answer(.quickLook(URL(filePath: row.path)))
        case .archive:
            guard let list = Making.contents(of: row.path) else { return icon("It cannot be read") }
            let files = list.files == 1 && !list.isCut ? "1 file" : "\(list.isCut ? "More than " : "")\(list.files.formatted()) files"
            var listed = answer(.archive(list), [.init("Holds", files)])
            if !list.isCut { listed.details.insert(.init("Unzipped", Self.size(list.bytes)), at: (listed.details.firstIndex { $0.label == "Size" } ?? 0) + 1) }
            return listed
        case .pdf:
            guard let document = PDFDocument(url: URL(filePath: row.path)) else { return icon() }
            if document.isLocked { return icon("Locked with a password") }
            var pages = answer(.pdf(document), [.init("Pages", document.pageCount.formatted())])
            pages.finds = finding.flatMap { PreviewFinds.inPages(document, $0, hit: row.hit) }
            return pages
        case .picture:
            guard let (image, width, height) = picture() else { return icon() }
            return answer(.picture(image), [.init("Dimensions", "\(width) \u{D7} \(height)")])
        case .text:
            guard !isPackage else { return icon() }
            var hasChanges = false
            if let git, let state, let diff = git.diff(state, path: row.path) {
                if showsChanges { return changes(diff) }
                hasChanges = true
            }
            guard let file = TextFile.read(row.path) else { return icon() }
            let lines = file.isCut ? "The first 2 MB are shown" : file.lines.formatted() + (file.isShortened ? ", long ones shortened" : "")
            var (content, finds) = (text(file), PreviewFinds?.none)
            if let finding {
                // As a page to read, unless what was found is not to be seen in that, such as an address.
                if case .text(let shown, let starts, _) = content { finds = .inText(shown.string, finding, starts: starts, hit: row.hit) }
                if finds == nil, case .text(_, let starts, _) = content, starts.isEmpty {
                    content = text(file, asPage: false)
                    if case .text(let shown, let starts, _) = content { finds = .inText(shown.string, finding, starts: starts, hit: row.hit) }
                }
            }
            var whole = answer(content, [.init("Lines", lines)])
            (whole.hasChanges, whole.finds) = (hasChanges, finds)
            if let finds, finds.numbers.isEmpty, let hit = row.hit { whole.details.insert(.init("Line", hit.line.formatted()), at: 1) }
            return whole
        }
    }

    private func holds(_ count: Int) -> PreviewModel.Detail { .init("Holds", count == 0 ? "Nothing" : count == 1 ? "1 item" : "\(count.formatted()) items") }

    /// The last one of a file that has changed since.
    func lastCommit() -> GitCommit? {
        guard let git, let state else { return nil }
        return git.commit(state, path: row.path)
    }

    /// The lines of a comparison under where they are, and what became of each.
    static func lines(_ diff: GitDiff, name: String) -> (NSAttributedString, [GitDiff.Line.Kind?]) {
        let ending = (name as NSString).pathExtension
        let shown = NSMutableAttributedString()
        var signs: [GitDiff.Line.Kind?] = []
        let plain = TextPreview.attributes(isCode: true)
        let style = (plain[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        for part in diff.outdented().parts {
            style.paragraphSpacingBefore = signs.isEmpty ? 0 : 8
            var heading = plain
            (heading[.foregroundColor], heading[.paragraphStyle]) = (NSColor(Theme.text3), style.copy())
            let code = NSMutableAttributedString(string: "\n" + part.lines.map(\.text).joined(separator: "\n"), attributes: plain)
            let spans = CodeColors.spans(code.string, ending: ending)
            shown.append(NSAttributedString(string: (signs.isEmpty ? "" : "\n") + part.title(inCode: !spans.isEmpty), attributes: heading))
            signs.append(nil)
            for span in spans { code.addAttribute(.foregroundColor, value: Theme.code(span.kind), range: span.range) }
            shown.append(code)
            signs += part.lines.map(\.kind)
        }
        return (shown, signs)
    }

    private func changes(_ diff: GitDiff) -> Answer {
        let (shown, signs) = Self.lines(diff, name: row.name)
        var details = [PreviewModel.Detail("Changed lines", "+\(diff.count(.added)) \u{2212}\(diff.count(.removed))" + (diff.isCut ? " and more" : ""), .lines)]
        details += [.init("Last commit", ""), .init("When", ""), .init("Where", PathForms.display(PathForms.parent(row.path) ?? "/", home: home))]
        return Answer(content: .changes(shown, signs: signs), details: details, hasChanges: true, wantsCommit: true)
    }

    /// What several items are together.
    static func together(_ rows: [LauncherRow]) -> Answer {
        let facts = rows.compactMap { row in ItemFacts.read(row.path).map { (row, $0) } }.sorted { $0.1.changed > $1.1.changed }
        var details = [PreviewModel.Detail("Marked", "\(rows.count) items")]
        // The size of a folder would take counting, so with one among them it is not said.
        if facts.count == rows.count, !facts.contains(where: \.1.isFolder) { details.append(.init("Size together", size(facts.reduce(0) { $0 + $1.1.size }))) }
        for (label, one) in [("Newest", facts.first), ("Oldest", facts.last)] {
            guard let (row, facts) = one else { continue }
            let date = DateGroups.sentence(facts.changed)
            details.append(.init(label, "\(row.name), \(date.prefix(1).lowercased() + date.dropFirst())"))
        }
        return Answer(content: .several(rows, icons: rows.prefix(4).compactMap { icon($0.path) }), details: details)
    }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file, spellsOutZero: false)) }

    /// Large, and sharp on every screen.
    static func icon(_ path: String) -> CGImage? {
        var frame = NSRect(x: 0, y: 0, width: 400, height: 400)
        return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &frame, context: nil, hints: nil)
    }

    private func picture() -> (CGImage, Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: row.path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: Self.pixels,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary) else { return nil }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any]
        let (width, height) = (facts?[kCGImagePropertyPixelWidth] as? Int ?? image.width, facts?[kCGImagePropertyPixelHeight] as? Int ?? image.height)
        // Taken with the camera on its side.
        let isTurned = (facts?[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isTurned ? (image, height, width) : (image, width, height)
    }

    private func text(_ file: TextFile, asPage: Bool = true) -> PreviewModel.Content {
        let ending = (row.name as NSString).pathExtension
        let full = file.text as NSString
        if asPage, ["md", "markdown"].contains(ending.lowercased()), full.length <= MarkdownPage.longest { return .text(MarkdownPage.make(file.text), lineStarts: [], wraps: true) }
        let (shown, starts, wraps) = Self.text(file, name: row.name)
        return .text(shown, lineStarts: starts, wraps: wraps)
    }

    /// Its text in colour, where each line starts, and whether long ones go on below.
    static func text(_ file: TextFile, name: String) -> (NSAttributedString, [Int], wraps: Bool) {
        let (ending, full) = ((name as NSString).pathExtension, file.text as NSString)
        let start = full.length > Self.coloured ? full.substring(to: full.rangeOfComposedCharacterSequence(at: Self.coloured).location) : file.text
        let spans = CodeColors.spans(start, ending: ending)
        let isCode = !spans.isEmpty
        let shown = NSMutableAttributedString(string: file.text, attributes: TextPreview.attributes(isCode: isCode))
        shown.beginEditing()
        for span in spans { shown.addAttribute(.foregroundColor, value: Theme.code(span.kind), range: span.range) }
        shown.endEditing()
        var starts = [0]
        var at = 0
        for letter in file.text.utf16 {
            at += 1
            if letter == 0x0A { starts.append(at) }
        }
        if starts.count > 1, starts.last == at { starts.removeLast() }
        return (shown, starts, !isCode)
    }
}
