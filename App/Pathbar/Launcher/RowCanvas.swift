import AppKit
import PathbarCore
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

    func makeNSView(context: Context) -> RowDrawing { RowDrawing() }
    func updateNSView(_ view: RowDrawing, context: Context) { view.show(row, query, mark, isRenaming, git) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RowDrawing, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class RowDrawing: NSView {
    private var row: LauncherRow?
    private var query = ""
    private var mark: Bool?
    private var isRenaming = false
    private var git: GitMark?
    private var loading: Task<Void, Never>?

    private static let nameFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private static let matchFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let detailFont = NSFont.systemFont(ofSize: 12)
    private static let gitFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let dateFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
    private static let (text, dim, accent) = (NSColor(Theme.text), NSColor(Theme.text3), NSColor(Theme.accentText))
    private static let tones: [GitMark.Tone: NSColor] = [.quiet: dim, .changed: NSColor(Theme.git(.changed)), .new: NSColor(Theme.git(.new)), .conflict: NSColor(Theme.git(.conflict))]
    private static let terminal = symbol("terminal", 15, .regular, text)

    override var isFlipped: Bool { true }
    /// The list handles the mouse.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    func show(_ new: LauncherRow, _ newQuery: String, _ newMark: Bool?, _ renaming: Bool, _ newGit: GitMark?) {
        guard new != row || newQuery != query || newMark != mark || renaming != isRenaming || newGit != git else { return }
        if new.path != row?.path {
            loading?.cancel()
            if new.kind == .item || new.kind == .thisFolder, Icons.hasOwn(name: new.name, isFolder: new.isFolder), Icons.cached(new.path) == nil {
                loading = Task { [weak self] in
                    _ = await Icons.load(new.path)
                    if !Task.isCancelled { self?.needsDisplay = true }
                }
            }
        }
        (row, query, mark, isRenaming, git) = (new, newQuery, newMark, renaming, newGit)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let row else { return }
        var x: CGFloat = 10
        let end = bounds.maxX - 10
        let side = Theme.iconSize
        if let mark {
            draw(mark, at: x)
            x += Self.markSize + 8
        }
        image(row)?.draw(
            in: NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        x += side + 12
        if isRenaming { return }
        var edge = end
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

    static let markSize: CGFloat = 17

    private func draw(_ isOn: Bool, at x: CGFloat) {
        let circle = NSRect(x: x, y: (bounds.height - Self.markSize) / 2, width: Self.markSize, height: Self.markSize)
        guard isOn else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75))
            ring.lineWidth = 1.5
            Self.dim.withAlphaComponent(0.5).setStroke()
            return ring.stroke()
        }
        Self.accent.setFill()
        NSBezierPath(ovalIn: circle).fill()
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: circle.minX + 4.6, y: circle.midY + 0.3))
        tick.line(to: NSPoint(x: circle.minX + 7, y: circle.midY + 2.7))
        tick.line(to: NSPoint(x: circle.minX + 11.6, y: circle.midY - 2.6))
        (tick.lineWidth, tick.lineCapStyle, tick.lineJoinStyle) = (1.8, .round, .round)
        NSColor(Theme.accentInk).setStroke()
        tick.stroke()
    }

    /// Returns the width used. Core Text lays the text out once, for both its width and its drawing.
    @discardableResult
    private func put(_ text: NSAttributedString, at x: CGFloat, room: CGFloat, isAtEnd: Bool = false) -> CGFloat {
        guard room > 8, let context = NSGraphicsContext.current?.cgContext else { return 0 }
        var line = CTLineCreateWithAttributedString(text)
        var (ascent, descent): (CGFloat, CGFloat) = (0, 0)
        var width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        if width > room {
            let dots = NSAttributedString(string: "\u{2026}", attributes: text.attributes(at: 0, effectiveRange: nil))
            guard let cut = CTLineCreateTruncatedLine(line, room, .middle, CTLineCreateWithAttributedString(dots)) else { return 0 }
            line = cut
            width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: isAtEnd ? x + max(room - width, 0) : x, y: ((bounds.height + ascent - descent) / 2).rounded())
        CTLineDraw(line, context)
        return width
    }

    private func image(_ row: LauncherRow) -> NSImage? {
        switch row.kind {
        case .command(let command): Icons.app(command.bundleID) ?? Self.terminal
        // By the file's name, since the row says something else.
        case .newKind, .create: Icons.byType(name: (row.path as NSString).lastPathComponent, isFolder: false)
        case .item, .thisFolder: Icons.cached(row.path) ?? Icons.byType(name: row.name, isFolder: row.isFolder)
        }
    }

    /// The name, with what was typed in the accent colour.
    private func title(_ row: LauncherRow) -> NSAttributedString {
        // A line break in a file name must not push the name out of its row.
        let name = row.name.contains(where: \.isNewline) ? String(row.name.map { $0.isNewline ? " " : $0 }) : row.name
        let text = NSMutableAttributedString(string: name, attributes: [.font: Self.nameFont, .foregroundColor: Self.text, .kern: -0.07])
        guard row.kind == .item, !query.isEmpty else { return text }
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
