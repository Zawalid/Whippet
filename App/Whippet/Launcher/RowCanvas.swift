import AppKit
import Inside
import WhippetCore
import SwiftUI

/// One row, drawn directly. Every key press can change every row, and SwiftUI's text costs several times more.
struct RowCanvas: NSViewRepresentable {
    let row: LauncherRow
    let query: String
    /// Nil while nothing is marked.
    var mark: Bool?
    /// A field lies over the name.
    var isRenaming = false
    var git: GitMark?
    /// Only told where that changes how it is drawn.
    var isHighlighted = false

    func makeNSView(context: Context) -> RowDrawing { RowDrawing() }
    func updateNSView(_ view: RowDrawing, context: Context) { view.show(row, query, mark, isRenaming, git, isHighlighted) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RowDrawing, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class RowDrawing: NSView {
    private var row: LauncherRow?
    private var query = ""
    private var mark: Bool?
    private var isRenaming = false
    private var git: GitMark?
    private var isHighlighted = false
    private var loading: Task<Void, Never>?

    private static let nameFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private static let matchFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let lineFont = NSFont.systemFont(ofSize: 12.5)
    private static let foundFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    private static let allFont = NSFont.systemFont(ofSize: 13.5)
    private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private static let capFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    private static let detailFont = NSFont.systemFont(ofSize: 12)
    private static let gitFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let dateFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
    private static let (text, soft, dim, accent) = (NSColor(Theme.text), NSColor(Theme.text2), NSColor(Theme.text3), NSColor(Theme.accentText))
    private static let tones: [GitMark.Tone: NSColor] = [.quiet: dim, .changed: NSColor(Theme.git(.changed)), .new: NSColor(Theme.git(.new)), .conflict: NSColor(Theme.git(.conflict))]
    private static let terminal = symbol("terminal", 15, .regular, text)
    private static let list = symbol("list.bullet", 13, .medium, soft)

    override var isFlipped: Bool { true }
    /// The list handles the mouse.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    func show(_ new: LauncherRow, _ newQuery: String, _ newMark: Bool?, _ renaming: Bool, _ newGit: GitMark?, _ highlighted: Bool) {
        guard new != row || newQuery != query || newMark != mark || renaming != isRenaming || newGit != git || highlighted != isHighlighted else { return }
        if new.path != row?.path {
            loading?.cancel()
            if new.isItem || new.kind == .thisFolder, Icons.hasOwn(name: new.name, isFolder: new.isFolder), Icons.cached(new.path) == nil {
                loading = Task { [weak self] in
                    _ = await Icons.load(new.path)
                    if !Task.isCancelled { self?.needsDisplay = true }
                }
            }
        }
        (row, query, mark, isRenaming, git, isHighlighted) = (new, newQuery, newMark, renaming, newGit, highlighted)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let row else { return }
        var x: CGFloat = 10
        var end = bounds.maxX - 10
        let side = Theme.iconSize
        if row.kind == .allInside { return drawAll(row, from: x, to: end) }
        if let words = row.words { return draw(words, from: 12, to: end) }
        if let commit = row.commit { return draw((commit.said, commit.added, commit.removed), row, from: 12, to: end) }
        if let version = row.version {
            // In a commit, files look as they do everywhere.
            if version.file != nil, let image = image(row) {
                image.draw(
                    in: NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high.rawValue])
                x += side + 12
            }
            return draw((version.said, version.added, version.removed), row, from: version.file == nil ? 12 : x, to: end)
        }
        if let mark {
            draw(mark, at: x)
            x += Self.markSize + 8
        }
        image(row)?.draw(
            in: NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side), from: .zero, operation: .sourceOver, fraction: row.space?.isHidden == true || row.isLost ? Self.hidden : 1,
            respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        x += side + 12
        // The field lies over all of that.
        if isRenaming { return }
        if row.takesOff, let sign = Self.sign {
            sign.draw(in: NSRect(x: end - sign.size.width - 2, y: (bounds.height - sign.size.height) / 2, width: sign.size.width, height: sign.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            end -= sign.size.width + 16
        }
        if case .lost(let why) = row.kind { return draw(lost: why, row, from: x, to: end) }
        if let space = row.space { return draw(space, row, from: x, to: end) }
        if let script = row.script { return draw(script, row, from: x, to: end) }
        var edge = end
        if let hit = row.hit { return draw(hit, row, from: x, to: end) }
        if let date = row.date {
            let label = NSAttributedString(string: DateGroups.label(date), attributes: [.font: Self.dateFont, .foregroundColor: Self.dim])
            let width = label.size().width.rounded(.up)
            put(label, at: edge - width, room: width + 1)
            edge -= width + 12
        }
        // In a search the row already says where it is, so a branch would be one thing too many.
        for word in (git?.words(showsBranch: row.detail.isEmpty) ?? []).reversed() {
            let isQuiet = word.tone == .quiet
            let label = NSAttributedString(string: word.text, attributes: [.font: isQuiet ? Self.detailFont : Self.gitFont, .foregroundColor: Self.tones[word.tone] ?? Self.dim])
            let width = min(label.size().width.rounded(.up), max((edge - x) * 0.45, 0))
            put(label, at: edge - width, room: width + 1)
            edge -= width + 10
        }
        x += put(title(row), at: x, room: edge - x) + 14
        if !row.detail.isEmpty {
            put(NSAttributedString(string: row.detail, attributes: [.font: Self.detailFont, .foregroundColor: Self.dim]), at: x, room: edge - x, isAtEnd: true)
        }
    }

    /// Dimmed, with why it cannot be had.
    private func draw(lost why: String, _ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        let label = NSAttributedString(string: why, attributes: [.font: Self.detailFont, .foregroundColor: Self.soft]), width = min(label.size().width.rounded(.up), max((end - x) * 0.55, 0))
        put(label, at: end - width, room: width + 1)
        let edge = end - width - 12
        let name = NSMutableAttributedString(attributedString: title(row))
        name.addAttribute(.foregroundColor, value: Self.dim, range: NSRange(location: 0, length: name.length))
        let used = put(name, at: x, room: edge - x)
        put(NSAttributedString(string: row.detail, attributes: [.font: Self.detailFont, .foregroundColor: Self.dim]), at: x + used + 14, room: edge - x - used - 14, isAtEnd: true)
    }

    /// How far the middle of each line is from the top of a row with two.
    static let (nameLine, saidLine): (CGFloat, CGFloat) = (18, 38)

    /// The name and how often, and under it the line that says it.
    private func draw(_ hit: InsideHit, _ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        var edge = end
        if hit.count > 1 {
            let count = hit.count >= InsideQuery.mostCounted ? "\(hit.count)+ times" : "\(hit.count) times"
            let label = NSAttributedString(string: count, attributes: [.font: Self.countFont, .foregroundColor: Self.dim])
            let width = label.size().width.rounded(.up)
            put(label, at: edge - width, room: width + 1, middle: Self.nameLine)
            edge -= width + 8
        }
        put(title(row), at: x, room: edge - x, middle: Self.nameLine)
        let line = NSMutableAttributedString(string: hit.text, attributes: [.font: Self.lineFont, .foregroundColor: Self.soft])
        for mark in hit.marks where NSMaxRange(mark) <= line.length { line.addAttributes([.font: Self.foundFont, .foregroundColor: Self.accent], range: mark) }
        put(line, at: x, room: end - x, middle: Self.saidLine, cut: .end)
    }

    /// Its name and right after it what it does, or where it is below and when it was run.
    private func draw(_ script: ScriptRow, _ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        guard let place = script.place else {
            let name = put(title(row), at: x, room: (end - x) * 0.62)
            let said = NSAttributedString(string: row.detail, attributes: [.font: Self.lineFont, .foregroundColor: isHighlighted ? Self.soft : Self.dim])
            put(said, at: x + name + 8, room: end - x - name - 8, cut: .end)
            return
        }
        var edge = end
        if !script.when.isEmpty {
            let when = NSAttributedString(string: script.when, attributes: [.font: Self.countFont, .foregroundColor: Self.dim]), width = when.size().width.rounded(.up)
            put(when, at: end - width, room: width + 1, middle: Self.nameLine)
            edge -= width + 8
        }
        put(title(row), at: x, room: edge - x, middle: Self.nameLine)
        put(NSAttributedString(string: place, attributes: [.font: Self.lineFont, .foregroundColor: Self.soft]), at: x, room: end - x, middle: Self.saidLine)
    }

    private static let danger = NSColor(Theme.dangerText)

    /// What it says it did, and under it when, and how many lines came and went.
    private func draw(_ version: (said: String, added: Int?, removed: Int?), _ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        put(title(row), at: x, room: end - x, middle: Self.nameLine, cut: .end)
        var edge = end
        for (count, sign, color) in [(version.removed, "\u{2212}", Self.danger), (version.added, "+", Self.accent)] {
            guard let count, count > 0 else { continue }
            let label = NSAttributedString(string: sign + count.formatted(), attributes: [.font: Self.countFont, .foregroundColor: color]), width = label.size().width.rounded(.up)
            put(label, at: edge - width, room: width + 1, middle: Self.saidLine)
            edge -= width + 7
        }
        put(NSAttributedString(string: version.said, attributes: [.font: Self.lineFont, .foregroundColor: Self.soft]), at: x, room: edge - x - 3, middle: Self.saidLine, cut: .end)
    }

    private static let wordsFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)

    private func draw(_ words: WordsRow, from x: CGFloat, to end: CGFloat) {
        put(NSAttributedString(string: words.words, attributes: [.font: Self.wordsFont, .foregroundColor: Self.text]), at: x, room: end - x, middle: words.note.isEmpty ? nil : Self.nameLine)
        put(NSAttributedString(string: words.note, attributes: [.font: Self.lineFont, .foregroundColor: Self.soft]), at: x, room: end - x, middle: Self.saidLine, cut: .end)
    }

    private static let hidden: CGFloat = 0.62
    private static let sizeFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    private static let (line, caution) = (NSColor(Theme.hairline), NSColor(Theme.changedText))
    private static let cloud = symbol("icloud", 12, .regular, dim)
    private static let barSize = CGSize(width: 64, height: 4)

    /// The name, a bar as long as it is large beside the others, and its size. Or where it is, below its name.
    private func draw(_ space: SpaceFacts, _ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        let isTall = space.place != nil, middle = isTall ? Self.nameLine : bounds.height / 2
        let color = space.isWaiting || space.isUnread ? Self.dim : space.isLittle ? Self.caution : isHighlighted ? Self.text : Self.soft
        let size = NSAttributedString(string: space.size, attributes: [.font: Self.sizeFont, .foregroundColor: color]), width = size.size().width.rounded(.up)
        put(size, at: end - width, room: width + 1, middle: middle)
        var edge = end - max(width, 58) - 12
        if let place = space.place {
            put(NSAttributedString(string: space.copies > 1 ? "\(space.copies.formatted()) copies, one in \(place)" : place, attributes: [.font: Self.lineFont, .foregroundColor: Self.soft]), at: x, room: end - x, middle: Self.saidLine)
        } else if let share = space.share {
            let bar = NSRect(x: edge - Self.barSize.width, y: middle - Self.barSize.height / 2, width: Self.barSize.width, height: Self.barSize.height)
            let outline = NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2)
            Self.line.setFill()
            outline.fill()
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            (space.isWaiting ? Self.dim : Self.accent).setFill()
            if space.weight.bytes > 0 { NSBezierPath(roundedRect: NSRect(origin: bar.origin, size: CGSize(width: bar.width * max(min(share, 1), 0.02), height: bar.height)), xRadius: 2, yRadius: 2).fill() }
            NSGraphicsContext.restoreGraphicsState()
            edge = bar.minX - 12
        }
        let name = NSMutableAttributedString(attributedString: title(row))
        if space.isHidden { name.addAttribute(.foregroundColor, value: Self.text.withAlphaComponent(Self.hidden), range: NSRange(location: 0, length: name.length)) }
        let sign = space.weight.isInCloud ? Self.cloud : nil
        let used = put(name, at: x, room: edge - x - (sign.map { $0.size.width + 7 } ?? 0), middle: middle)
        sign?.draw(in: NSRect(x: x + used + 7, y: middle - sign!.size.height / 2, width: sign!.size.width, height: sign!.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func drawAll(_ row: LauncherRow, from x: CGFloat, to end: CGFloat) {
        if let image = Self.list {
            image.draw(
                in: NSRect(x: x + (Theme.iconSize - image.size.width) / 2, y: (bounds.height - image.size.height) / 2, width: image.size.width, height: image.size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        var edge = end
        for key in ["F", "⌘"] {
            let cap = NSRect(x: edge - 21, y: (bounds.height - 21) / 2, width: 21, height: 21)
            let outline = NSBezierPath(roundedRect: cap.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
            NSColor(Theme.keyEdge).setStroke()
            outline.stroke()
            let label = NSAttributedString(string: key, attributes: [.font: Self.capFont, .foregroundColor: Self.soft])
            put(label, at: cap.midX - label.size().width / 2, room: 21)
            edge -= 24
        }
        let start = x + Theme.iconSize + 12
        put(NSAttributedString(string: row.name, attributes: [.font: Self.allFont, .foregroundColor: Self.soft]), at: start, room: edge - start - 8)
    }

    static let markSize: CGFloat = 17
    /// How far from a row's end a click is for its sign.
    static let signRoom: CGFloat = 34
    private static let sign = symbol("xmark", 10, .semibold, dim)

    private func draw(_ isOn: Bool, at x: CGFloat) {
        let circle = NSRect(x: x, y: (bounds.height - Self.markSize) / 2, width: Self.markSize, height: Self.markSize)
        guard isOn else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75))
            ring.lineWidth = 1.5
            Self.dim.withAlphaComponent(0.5).setStroke()
            return ring.stroke()
        }
        Ink.tick(in: circle)
    }

    @discardableResult
    private func put(_ text: NSAttributedString, at x: CGFloat, room: CGFloat, isAtEnd: Bool = false, middle: CGFloat? = nil, cut place: CTLineTruncationType = .middle) -> CGFloat {
        Ink.put(text, at: x, room: room, middle: middle ?? bounds.height / 2, align: isAtEnd ? 1 : 0, cut: place)
    }

    private func image(_ row: LauncherRow) -> NSImage? {
        switch row.kind {
        case .command(let command): Icons.app(command.bundleID) ?? Self.terminal
        // By the file's name, since the row says something else.
        case .newKind, .create, .script: Icons.byType(name: (row.path as NSString).lastPathComponent, isFolder: false)
        case .version(let version): version.file == nil ? nil : Icons.byType(name: row.name, isFolder: row.isFolder)
        case .allInside, .words, .commit: nil
        case .lost: Icons.byType(name: row.name, isFolder: row.isFolder)
        case .item, .inside, .thisFolder: Icons.cached(row.path) ?? Icons.byType(name: row.name, isFolder: row.isFolder)
        }
    }

    /// The name, with what was typed in the accent colour.
    private func title(_ row: LauncherRow) -> NSAttributedString {
        // A line break in a file name must not push the name out of its row.
        let name = row.name.contains(where: \.isNewline) ? String(row.name.map { $0.isNewline ? " " : $0 }) : row.name
        let text = NSMutableAttributedString(string: name, attributes: [.font: Self.nameFont, .foregroundColor: Self.text, .kern: -0.07])
        if row.version.map({ $0.version != nil && $0.file == nil }) ?? (row.commit?.step != nil) { text.addAttribute(.foregroundColor, value: Self.dim, range: NSRange(location: 0, length: (GitVersion.start(of: name) as NSString).length)) }
        guard row.kind == .item || row.script != nil || row.version != nil || row.commit != nil, !query.isEmpty else { return text }
        for word in [query] + query.split(separator: " ").map(String.init) {
            let found = (name as NSString).range(of: word, options: [.caseInsensitive, .diacriticInsensitive])
            guard found.location != NSNotFound else { continue }
            text.addAttributes([.foregroundColor: Self.accent, .font: Self.matchFont], range: found)
            if word == query { break }
        }
        return text
    }

    private static func symbol(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
    }
}
