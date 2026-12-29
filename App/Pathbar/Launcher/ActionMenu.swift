import AppKit
import PathbarCore

/// The Command-K list for one row, or for all that are marked.
struct ActionMenu {
    enum Page { case actions, openWith, share, smaller, convert, join }

    struct Entry: Identifiable {
        enum Kind {
            case action(ItemAction)
            case app(URL)
            /// Somewhere to share to, or nil for the picker of macOS.
            case place(Sharing.Place?)
            /// One of the PDFs to join, and its place among them.
            case part(LauncherRow, Int)
        }

        var kind: Kind
        var title: String
        var id: String

        init(_ action: ItemAction, count: Int) {
            (kind, title, id) = (.action(action), action.title(count: count), "\(action)")
        }

        init(app: URL, isDefault: Bool) {
            let name = app.deletingPathExtension().lastPathComponent
            (kind, title, id) = (.app(app), isDefault ? name + " (default)" : name, app.path)
        }

        /// `isFull` where it is found among the actions.
        init(place: Sharing.Place?, isFull: Bool = false) {
            let words = place?.title ?? Sharing.more
            (kind, title, id) = (.place(place), isFull && place != .photos ? "Share with \(words)" : words, "place " + words)
        }

        init(_ make: Make, title: String) { (kind, self.title, id) = (.action(.make(make)), title, "\(make)") }
        init(part: LauncherRow, _ index: Int) { (kind, title, id) = (.part(part, index), part.name, part.path) }

        var action: ItemAction? { if case .action(let action) = kind { action } else { nil } }
        var make: Make? { if case .action(.make(let make)) = kind { make } else { nil } }

        /// The page it opens, if it does.
        var page: Page? {
            guard case .action(let action) = kind else { return nil }
            return switch action {
            case .openWith: .openWith
            case .share: .share
            case .smaller: .smaller
            case .convert: .convert
            case .join: .join
            default: nil
            }
        }
    }

    let rows: [LauncherRow]
    private(set) var page = Page.actions
    private(set) var filter = ""
    private(set) var highlighted = 0
    /// Move to Trash was chosen once; the same Return again does it.
    private(set) var isConfirming = false
    private var actions: [ItemAction]
    private var apps: [Entry] = []
    /// Where these can be shared to. Nil until macOS is asked.
    private(set) var places: [Sharing.Place]?
    /// What the pictures are now, and what others made of them would weigh.
    private(set) var look: Making.Look?
    private(set) var weights: [Make: Making.Weight] = [:]
    /// PDFs, in the order they are joined in, and what is known about them.
    private(set) var parts: [LauncherRow]
    private(set) var pages: [String: (pages: Making.Pages, bytes: Int64)] = [:]

    /// What it is about, where the names of the rows do not say it.
    let title: String?

    init(rows: [LauncherRow], actions: [ItemAction], title: String? = nil) { (self.rows, self.actions, parts, self.title) = (rows, actions, rows, title) }

    func offers(_ action: ItemAction) -> Bool { actions.contains(action) }

    // MARK: Words

    private var isPictures: Bool { rows.allSatisfy { PreviewKind.of($0.name) == .picture } }

    /// What it is about.
    var name: String { title ?? LauncherModel.name(rows) }
    /// The same, and of what kind they are when there are several.
    var kindName: String {
        guard rows.count > 1, !rows.contains(where: \.isFolder) else { return name }
        if actions.contains(.convert) { return "\(rows.count) pictures" }
        return actions.contains(.join) ? "\(rows.count) PDFs" : name
    }

    var heading: String {
        if !filter.isEmpty { return filter }
        return switch page {
        case .actions: kindName
        case .openWith: "Open \(name) with"
        case .share: "Share \(name)"
        case .smaller: rows.count > 1 ? "Make \(kindName) smaller" : "Make it smaller"
        case .convert: "Convert \(kindName) to"
        case .join: "Join \(kindName) in this order"
        }
    }

    /// Under the choices of a page.
    var foot: String? {
        if page == .share { return places?.isEmpty == true ? Sharing.nothing : nil }
        guard page == .smaller || page == .convert else { return nil }
        let isOne = rows.count == 1
        let now = look.map { Making.size($0.bytes) + " now. " } ?? ""
        if page == .convert, look?.hasPlace == true { return now + (isOne ? "The copy does not say where the picture was taken." : "The copies do not say where they were taken.") }
        return now + (isOne ? "The original stays as it is." : "The originals stay as they are.")
    }

    func detail(_ entry: Entry) -> String? {
        // Said under the name, which leaves that its room.
        if case .action(.front(_, _, let app)) = entry.kind { return "Open in \(app)" }
        guard filter.isEmpty, page != .actions, let make = entry.make else { return nil }
        // Room is kept for it until it is known.
        return make.line(look, weights[make], count: rows.count) ?? (page == .smaller ? " " : nil)
    }

    /// What it would weigh. Three dots until that is known, and nil for what is not weighed.
    func weight(_ entry: Entry) -> String? {
        guard let make = entry.make, make.isWeighed else { return nil }
        return weights[make]?.words ?? "\u{2026}"
    }

    /// Those that can be joined.
    var joined: [LauncherRow] { parts.filter { if case .some(.none(_, _)) = pages[$0.path]?.pages { false } else { true } } }

    /// `24 pages, 3.8 MB`, once all are read.
    var joinedWords: String {
        let known = joined.compactMap { pages[$0.path] }
        guard known.count == joined.count else { return "\u{2026}" }
        let count = known.reduce(0) { sum, one in if case .count(let count) = one.pages { sum + count } else { sum } }
        return "\(count == 1 ? "1 page" : "\(count.formatted()) pages"), \(Making.size(known.reduce(0) { $0 + $1.bytes }))"
    }

    // MARK: What is listed

    var shown: [Entry] {
        switch page {
        case .openWith: return apps.filter { ItemAction.matches($0.title, filter) }
        // The picker stays in sight, since what was looked for may be in it.
        case .share: return (places ?? []).map { Entry(place: $0) }.filter { ItemAction.matches($0.title, filter) } + [Entry(place: nil)]
        case .smaller: return choices(.smaller, isFull: false)
        case .convert: return choices(.convert, isFull: false)
        case .join: return parts.enumerated().map { Entry(part: $0.element, $0.offset) }
        case .actions:
            let all = actions.map { Entry($0, count: rows.count) }
            if filter.isEmpty { return all }
            // Typing also finds what is on the pages.
            // AirDrop is an action of its own.
            let shared = (places ?? []).filter { $0 != .airDrop && actions.contains(.share) }.map { Entry(place: $0, isFull: true) }
            return all.flatMap { [$0] + ($0.page == .share ? shared : choices($0.page, isFull: true)) }.filter { ItemAction.matches($0.title, filter) }
        }
    }

    private func choices(_ page: Page?, isFull: Bool) -> [Entry] {
        let all = page == .smaller ? Make.sizes : page == .convert ? Make.formats(for: rows.map(\.name)) : []
        return all.map { Entry($0, title: isFull ? $0.fullTitle(count: rows.count) : $0.title(count: rows.count)) }
    }

    var selected: Entry? {
        let shown = shown
        return shown.indices.contains(highlighted) ? shown[highlighted] : nil
    }

    /// In sight and not weighed yet.
    var wanted: Make? {
        guard !filter.isEmpty || page == .smaller || page == .convert else { return nil }
        return shown.lazy.compactMap(\.make).first { $0.isWeighed && weights[$0] == nil }
    }

    // MARK: Changing it

    mutating func type(_ text: String) {
        if page == .join { return }
        // What is looked for may be on another page.
        if page != .openWith, page != .share { page = .actions }
        (filter, highlighted, isConfirming) = (filter + text, 0, false)
    }

    /// False when there was nothing to erase.
    mutating func erase() -> Bool {
        if filter.isEmpty { return false }
        (filter, highlighted, isConfirming) = (String(filter.dropLast()), 0, false)
        return true
    }

    mutating func move(_ step: Int) {
        let count = shown.count
        guard count > 0 else { return }
        (highlighted, isConfirming) = ((highlighted + step + count) % count, false)
    }

    mutating func highlight(_ index: Int) {
        if index != highlighted { (highlighted, isConfirming) = (index, false) }
    }

    /// Moves the highlighted PDF up or down in the order.
    mutating func reorder(_ step: Int) {
        guard page == .join, parts.indices.contains(highlighted), parts.indices.contains(highlighted + step) else { return }
        parts.swapAt(highlighted, highlighted + step)
        highlighted += step
    }

    /// More is known about it now. What is highlighted stays so.
    mutating func offer(_ new: [ItemAction]) {
        let id = selected?.id
        actions = new
        if page == .actions { highlighted = shown.firstIndex { $0.id == id } ?? 0 }
    }

    mutating func confirm() { isConfirming = true }

    mutating func open(_ new: Page) { (page, filter, highlighted, isConfirming) = (new, "", 0, false) }

    mutating func learn(places new: [Sharing.Place]) { places = new }

    mutating func showPlaces(_ new: [Sharing.Place]) {
        places = new
        open(.share)
    }

    /// Whether there is a page to go back to. There is none when a button or a key opened this one.
    var canGoBack: Bool { page != .actions && !actions.isEmpty }

    mutating func showApps(_ all: [URL], standard: URL?) {
        apps = all.map { Entry(app: $0, isDefault: $0 == standard) }
        open(.openWith)
    }

    /// To all the actions, on the one that opened the page. False when they are what is shown.
    mutating func back() -> Bool {
        guard canGoBack else { return false }
        let was = page
        open(.actions)
        highlighted = shown.firstIndex { $0.page == was } ?? 0
        return true
    }

    mutating func learn(_ new: Making.Look) { look = new }
    mutating func learn(_ weight: Making.Weight, of make: Make) { weights[make] = weight }
    mutating func learn(_ new: [String: (pages: Making.Pages, bytes: Int64)]) { pages = new }
}

extension Make {
    /// Worth knowing before choosing, and quick to find out.
    var isWeighed: Bool {
        switch self {
        case .smaller, .convert: true
        case .join, .zip, .unzip: false
        }
    }
}
