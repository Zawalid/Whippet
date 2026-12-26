import AppKit
import FileIndex
import PathbarCore
import PDFKit

/// What is shown beside the list.
@MainActor
@Observable
final class PreviewModel {
    enum Content {
        case nothing
        /// Until it is read, and for what cannot be shown.
        case icon
        case text(NSAttributedString, lineStarts: [Int], wraps: Bool)
        case picture(CGImage)
        case pdf(PDFDocument)
        case folder([FolderContents.Item], more: Int)
        case quickLook(URL)
        /// Only in the cloud, with its size.
        case cloud(Int64)
        /// The marked items together.
        case several([LauncherRow])
    }

    private(set) var row: LauncherRow?
    private(set) var content = Content.nothing
    private(set) var facts = ""
    /// Names of the marked items; one alone is named by its row.
    private(set) var title = ""
    /// "1 of 6", in a document of several pages.
    var page: String?
    /// The keyboard is in it.
    var isFocused = false
    /// What had the keyboard is gone, so typing goes on in the field.
    @ObservationIgnored var returnFocus: () -> Void = {}
    private(set) var isDownloading = false

    /// Something in it that takes keys, while it is on the screen.
    @ObservationIgnored weak var scroller: (any PreviewScroller)?
    @ObservationIgnored var hasAccess = true
    @ObservationIgnored let home: String
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// What was asked for last, shown or still on its way.
    @ObservationIgnored private var wanted: LauncherRow?
    @ObservationIgnored private var together: [LauncherRow] = []

    init(home: String) { self.home = home }

    /// Follows the highlight, once it has rested. On a marked item it shows all of them.
    func follow(_ new: LauncherRow?, among marks: [LauncherRow] = []) {
        if marks.count > 1, let new, marks.contains(where: { $0.path == new.path }) { return show(marks) }
        together = []
        // The list is often made again with the same item highlighted.
        guard new?.id != wanted?.id || new?.path != wanted?.path else { return }
        wanted = new
        waiting?.cancel()
        generation += 1
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            if !Task.isCancelled { self?.read(new) }
        }
    }

    private func show(_ marks: [LauncherRow]) {
        guard marks != together else { return }
        waiting?.cancel()
        generation += 1
        (waiting, wanted, together, isDownloading, page) = (nil, nil, marks, false, nil)
        dropFocus()
        (row, content, facts, title) = (nil, .several(marks), "", marks.map(\.name).joined(separator: ", "))
        let (asked, files, isWhole) = (generation, marks.filter { !$0.isFolder }.map(\.path), marks.allSatisfy { !$0.isFolder })
        let count = "\(marks.count) items"
        facts = count
        // The size of a folder would take counting, so with one among them it is not said.
        guard isWhole else { return }
        PreviewReader.queue.async { [weak self] in
            let size = files.reduce(Int64(0)) { $0 + (ItemFacts.read($1)?.size ?? 0) }
            DispatchQueue.main.async {
                guard let self, asked == self.generation else { return }
                self.facts = "\(count), \(size.formatted(.byteCount(style: .file, spellsOutZero: false)))"
            }
        }
    }

    func clear() {
        waiting?.cancel()
        (waiting, wanted, together, title, page) = (nil, nil, [], "", nil)
        generation += 1
        (row, content, facts, isDownloading) = (nil, .nothing, "", false)
        dropFocus()
    }

    private func dropFocus() {
        guard isFocused else { return }
        isFocused = false
        returnFocus()
    }

    /// The file changed, or came down from the cloud.
    func readAgain() { read(row) }

    private func read(_ new: LauncherRow?) {
        generation += 1
        isDownloading = false
        guard let new, new.exists, !new.isCommand else {
            (row, content, facts, title, page) = (nil, .nothing, "", "", nil)
            dropFocus()
            return
        }
        let asked = generation
        let reader = PreviewReader(row: new, home: home, hasAccess: hasAccess)
        // What takes longer shows its icon meanwhile, and never what was there before.
        let late = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, asked == self.generation else { return }
            (self.row, self.content, self.facts, self.title, self.page) = (new, .icon, "", new.name, nil)
            self.dropFocus()
        }
        PreviewReader.queue.async { [weak self] in
            let answer = reader.read()
            DispatchQueue.main.async {
                late.cancel()
                guard let self, asked == self.generation else { return }
                if self.row?.path != new.path { self.dropFocus() }
                (self.row, self.content, self.facts, self.title, self.page) = (new, answer.content, answer.facts, new.name, nil)
            }
        }
    }

    /// Only ever from the button.
    func download() {
        guard case .cloud = content, let row, !isDownloading else { return }
        isDownloading = true
        let (asked, path) = (generation, row.path)
        PreviewReader.queue.async { [weak self] in
            let isDone = PreviewReader.fetch(path)
            DispatchQueue.main.async {
                guard let self, asked == self.generation else { return }
                self.isDownloading = false
                if isDone { self.readAgain() } else { self.facts = "It could not be downloaded." }
            }
        }
    }

    /// Whether the keyboard can go into it.
    var canStepIn: Bool {
        switch content {
        case .text, .pdf: true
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
        var facts: String
    }

    let row: LauncherRow
    let home: String
    let hasAccess: Bool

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

    private func answer() -> Answer {
        // Without Full Disk Access, looking inside would make macOS ask.
        guard hasAccess || !ProtectedPlaces.asksPermission(row.path, home: home) else { return Answer(content: .icon, facts: "") }
        guard let facts = ItemFacts.read(row.path) else { return Answer(content: .icon, facts: "No longer there") }
        let size = facts.size.formatted(.byteCount(style: .file, spellsOutZero: false))
        let date = DateGroups.phrase(facts.changed)
        if row.isFolder {
            guard let contents = try? FolderContents.read(row.path, downloads: false) else { return Answer(content: .icon, facts: "Changed \(date)") }
            let items = contents.items.filter { !$0.isHidden }
            let count = items.count == 1 ? "1 item" : "\(items.count.formatted()) items"
            return Answer(content: .folder(Array(items.prefix(Self.shownItems)), more: items.count - Self.shownItems), facts: "\(count), changed \(date)")
        }
        let isPackage = facts.isFolder
        if facts.isCloudOnly { return Answer(content: .cloud(facts.size), facts: "\(size), \(date)") }
        func plain(_ content: PreviewModel.Content) -> Answer { Answer(content: content, facts: isPackage ? "Changed \(date)" : "\(size), \(date)") }
        switch PreviewKind.of(row.name) {
        case .icon: return plain(.icon)
        case .quickLook: return plain(.quickLook(URL(filePath: row.path)))
        case .pdf:
            guard let document = PDFDocument(url: URL(filePath: row.path)) else { return plain(.icon) }
            if document.isLocked { return Answer(content: .icon, facts: "Locked with a password, \(size), \(date)") }
            return Answer(content: .pdf(document), facts: "\(document.pageCount == 1 ? "1 page" : "\(document.pageCount.formatted()) pages"), \(size), \(date)")
        case .picture:
            guard let (image, width, height) = picture() else { return plain(.icon) }
            return Answer(content: .picture(image), facts: "\(width.formatted()) \u{D7} \(height.formatted()), \(size), \(date)")
        case .text:
            guard !isPackage, let file = TextFile.read(row.path) else { return plain(.icon) }
            let lines = file.isCut ? "First 2 MB of \(size)" : "\(file.lines == 1 ? "1 line" : "\(file.lines.formatted()) lines"), \(size)"
            return Answer(content: text(file), facts: "\(lines), \(date)\(file.isShortened ? ", long lines shortened" : "")")
        }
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

    private func text(_ file: TextFile) -> PreviewModel.Content {
        let ending = (row.name as NSString).pathExtension
        let full = file.text as NSString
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
        return .text(shown, lineStarts: starts, wraps: !isCode)
    }
}
