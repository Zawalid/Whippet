import AppKit
import WhippetCore
import PDFKit
import Quartz
import SwiftUI

/// A preview that can be scrolled with the keyboard.
@MainActor
protocol PreviewScroller: AnyObject {
    /// What takes Command-A and Command-C.
    var responder: NSView { get }
    var scrolled: NSScrollView? { get }
}

extension PreviewScroller {
    func scroll(by points: CGFloat) {
        guard let scrolled, let document = scrolled.documentView else { return }
        let clip = scrolled.contentView
        var place = clip.bounds.origin
        place.y += document.isFlipped ? points : -points
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: place, size: clip.bounds.size)).origin)
        scrolled.reflectScrolledClipView(clip)
    }

    /// Leaves a little of what was there, to read on from.
    func page(_ step: Int) { scroll(by: CGFloat(step) * max((scrolled?.contentView.bounds.height ?? 0) - 40, 40)) }
}

/// Text or code, to read and to copy from, with the number of each line beside it.
struct TextPreview: NSViewRepresentable {
    let text: NSAttributedString
    let lineStarts: [Int]
    /// For lines that changed: what became of each one.
    var signs: [GitDiff.Line.Kind?] = []
    /// Lines to colour beside their numbers, and the one to begin with, both counted from 0.
    var added: [Int] = []
    var first: Int?
    let wraps: Bool
    let model: PreviewModel
    /// What was looked for, and which one of them is shown.
    var marks: [NSRange] = []
    var place = 0

    /// Text from a document that is not shown as it looks.
    nonisolated static func page(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        (style.lineHeightMultiple, style.paragraphSpacing) = (1.2, 5)
        return NSAttributedString(string: text.replacing("\u{0C}", with: ""), attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(Theme.text), .paragraphStyle: style])
    }

    nonisolated static func attributes(isCode: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.25
        style.defaultTabInterval = 28
        style.tabStops = []
        return [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor(Theme.text), .paragraphStyle: style]
    }

    func makeNSView(context: Context) -> CodeView { CodeView() }

    func updateNSView(_ view: CodeView, context: Context) {
        view.show(text, lineStarts, signs, added: added, first: first, wraps: wraps)
        view.mark(marks, place)
        model.scroller = view
    }

    static func dismantleNSView(_ view: CodeView, coordinator: ()) { view.empty() }
}

final class CodeView: NSScrollView, PreviewScroller {
    private let text: NSTextView
    private let numbers: LineNumbers
    private let lines: ColouredLines
    private var shown: NSAttributedString?
    private var marked: (ranges: [NSRange], place: Int) = ([], 0)
    private var wraps = false

    var responder: NSView { text }
    var scrolled: NSScrollView? { self }

    init() {
        // The older layout, which can lay out only the part in view and says where each line is.
        let (storage, layout) = (NSTextStorage(), ColouredLines())
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        layout.allowsNonContiguousLayout = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        text = NSTextView(frame: .zero, textContainer: container)
        numbers = LineNumbers(text)
        lines = layout
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 6, height: 12)
        text.isVerticallyResizable = true
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accentSoft)]
        text.setAccessibilityLabel("Preview")
        documentView = text
        verticalRulerView = numbers
        hasVerticalRuler = true
        rulersVisible = true
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func moved() { numbers.needsDisplay = true }

    func show(_ new: NSAttributedString, _ starts: [Int], _ signs: [GitDiff.Line.Kind?], added: [Int] = [], first: Int? = nil, wraps: Bool) {
        guard new !== shown else { return }
        shown = new
        // Long lines of code go on to the right, where the eye expects them; other text is read as it wraps.
        text.isHorizontallyResizable = !wraps
        self.wraps = wraps
        text.textContainer?.widthTracksTextView = wraps
        if wraps {
            text.setFrameSize(NSSize(width: contentSize.width, height: contentSize.height))
        } else {
            text.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        }
        text.textStorage?.setAttributedString(new)
        marked = ([], 0)
        let places = signs.isEmpty ? starts : Self.starts(of: new.string)
        lines.signs = Dictionary(zip(places, signs).compactMap { place, sign in sign.map { (place, $0) } }, uniquingKeysWith: { $1 })
        for line in added where places.indices.contains(line) { lines.signs[places[line]] = .added }
        (numbers.signs, numbers.added, numbers.starts) = (signs, Set(added), places)
        // A page to read has no numbers, and more room around it.
        rulersVisible = !places.isEmpty
        // Colours stop at the edge of the text, so beside signs its margin is part of the lines.
        text.textContainer?.lineFragmentPadding = signs.isEmpty && added.isEmpty ? 5 : 11
        text.textContainerInset = places.isEmpty ? NSSize(width: 14, height: 16) : NSSize(width: signs.isEmpty && added.isEmpty ? 6 : 0, height: 12)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        tile()
        contentView.scroll(to: NSPoint(x: start, y: 0))
        reflectScrolledClipView(contentView)
        numbers.needsDisplay = true
        guard let first, places.indices.contains(first) else { return }
        // Once it has its size.
        DispatchQueue.main.async { [weak self] in if self?.shown === new { self?.reveal(NSRange(location: places[first], length: 0)) } }
    }

    /// Text that wraps is as wide as what the numbers leave, or it would begin under them.
    override func tile() {
        super.tile()
        guard wraps else { return }
        let insets = contentView.contentInsets
        let width = max(contentView.bounds.width - insets.left - insets.right, 1)
        if text.frame.width != width { text.setFrameSize(NSSize(width: width, height: text.frame.height)) }
        if contentView.bounds.minX != start { contentView.scroll(to: NSPoint(x: start, y: contentView.bounds.minY)) }
    }

    /// Colours what was looked for and brings one of them into view.
    func mark(_ ranges: [NSRange], _ place: Int) {
        guard ranges != marked.ranges || place != marked.place else { return }
        let whole = NSRange(location: 0, length: text.textStorage?.length ?? 0)
        if ranges != marked.ranges { for range in marked.ranges { paint(range, nil, in: whole) } } else if ranges.indices.contains(marked.place) { paint(ranges[marked.place], false, in: whole) }
        if ranges != marked.ranges { for range in ranges { paint(range, false, in: whole) } }
        marked = (ranges, place)
        guard ranges.indices.contains(place) else { return }
        paint(ranges[place], true, in: whole)
        // Once it has its size.
        DispatchQueue.main.async { [weak self] in self?.reveal(ranges[place]) }
    }

    private func paint(_ range: NSRange, _ isShown: Bool?, in whole: NSRange) {
        guard NSMaxRange(range) <= whole.length else { return }
        lines.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
        lines.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        guard let isShown else { return }
        lines.addTemporaryAttributes(isShown ? [.backgroundColor: NSColor(Theme.accent), .foregroundColor: NSColor(Theme.accentInk)] : [.backgroundColor: NSColor(Theme.found)], forCharacterRange: range)
    }

    /// Where the text begins beside the numbers, which lie over its left side.
    private var start: CGFloat { -contentView.contentInsets.left }

    /// A third from the top, where the lines around it can be read too.
    private func reveal(_ range: NSRange) {
        guard let container = text.textContainer, NSMaxRange(range) <= text.textStorage?.length ?? 0 else { return }
        lines.ensureLayout(forCharacterRange: range)
        let frame = lines.boundingRect(forGlyphRange: lines.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
            .offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y)
        let clip = contentView
        var origin = clip.bounds.origin
        if frame.minY < origin.y + 24 || frame.maxY > origin.y + clip.bounds.height - 24 { origin.y = frame.minY - clip.bounds.height / 3 }
        let width = clip.bounds.width - (rulersVisible ? numbers.ruleThickness : 0)
        origin.x = frame.maxX > width - 16 ? frame.minX - width / 3 : start
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        reflectScrolledClipView(clip)
    }

    private static func starts(of text: String) -> [Int] {
        var (starts, at) = ([0], 0)
        for letter in text.utf16 {
            at += 1
            if letter == 0x0A { starts.append(at) }
        }
        return starts
    }

    /// Two megabytes of laid out text are given back at once, not when the view happens to go away.
    func empty() {
        shown = nil
        text.textStorage?.setAttributedString(NSAttributedString())
    }
}

/// Colours whole lines, from one side to the other, under what is selected.
private final class ColouredLines: NSLayoutManager {
    /// By the place where a line starts.
    var signs: [Int: GitDiff.Line.Kind] = [:]

    static func colour(_ kind: GitDiff.Line.Kind) -> NSColor? {
        switch kind {
        case .same: nil
        case .added: NSColor(Theme.added)
        case .removed: NSColor(Theme.removed)
        }
    }

    /// What was found has round corners, unlike what is selected.
    override func fillBackgroundRectArray(_ frames: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        guard temporaryAttribute(.backgroundColor, atCharacterIndex: range.location, effectiveRange: nil) as? NSColor == color else {
            return super.fillBackgroundRectArray(frames, count: count, forCharacterRange: range, color: color)
        }
        color.setFill()
        for frame in UnsafeBufferPointer(start: frames, count: count) {
            NSBezierPath(roundedRect: frame.insetBy(dx: -1.5, dy: min(1, frame.height / 10)), xRadius: 4, yRadius: 4).fill()
        }
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        if !signs.isEmpty {
            enumerateLineFragments(forGlyphRange: glyphs) { [signs] line, _, _, range, _ in
                guard let kind = signs[self.characterIndexForGlyph(at: range.location)], let colour = Self.colour(kind) else { return }
                colour.setFill()
                // Wider than any view of it, which cuts it off.
                NSRect(x: 0, y: line.minY + origin.y, width: 100_000, height: line.height).fill()
            }
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }
}

/// The number of each line, or whether it was added or taken away.
private final class LineNumbers: NSRulerView {
    private let text: NSTextView
    var signs: [GitDiff.Line.Kind?] = []
    /// Lines whose number is coloured with them.
    var added: Set<Int> = []
    /// Set after the signs.
    var starts: [Int] = [] { didSet { ruleThickness = signs.isEmpty ? CGFloat(max(String(starts.count).count, 2)) * 7.3 + 22 : 24 } }

    private static let sign: [GitDiff.Line.Kind: NSAttributedString] = [
        .added: NSAttributedString(string: "+", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(Theme.accentText)]),
        .removed: NSAttributedString(string: "\u{2212}", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(Theme.dangerText)]),
    ]

    private static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor(Theme.text3),
    ]

    init(_ text: NSTextView) {
        self.text = text
        super.init(scrollView: nil, orientation: .verticalRuler)
        clientView = text
        clipsToBounds = true
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }
    override func draw(_ dirty: NSRect) { drawHashMarksAndLabels(in: dirty) }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let layout = text.layoutManager, let container = text.textContainer, !starts.isEmpty else { return }
        let visible = text.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let letters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var (low, high) = (0, starts.count)
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= letters.location { low = middle + 1 } else { high = middle }
        }
        let length = text.textStorage?.length ?? 0
        for index in max(low - 1, 0)..<starts.count {
            let start = starts[index]
            if start > NSMaxRange(letters) || start >= length { break }
            let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil)
            if !signs.isEmpty {
                guard signs.indices.contains(index), let kind = signs[index], let sign = Self.sign[kind], let colour = ColouredLines.colour(kind) else { continue }
                let top = convert(NSPoint(x: 0, y: line.minY + text.textContainerOrigin.y), from: text).y
                colour.setFill()
                NSRect(x: 0, y: top, width: ruleThickness, height: line.height).fill()
                sign.draw(at: NSPoint(x: 11, y: top + (line.height - sign.size().height) - 1))
                continue
            }
            if added.contains(index), let colour = ColouredLines.colour(.added) {
                colour.setFill()
                NSRect(x: 0, y: convert(NSPoint(x: 0, y: line.minY + text.textContainerOrigin.y), from: text).y, width: ruleThickness, height: line.height).fill()
            }
            let label = NSAttributedString(string: String(index + 1), attributes: Self.attributes)
            let size = label.size()
            let y = convert(NSPoint(x: 0, y: line.maxY + text.textContainerOrigin.y), from: text).y - size.height - 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: y))
        }
    }
}

struct PDFPreview: NSViewRepresentable {
    let document: PDFDocument
    let model: PreviewModel
    var marks: [PreviewFinds.PagePlace] = []
    var place = 0

    func makeNSView(context: Context) -> PDFPages {
        let view = PDFPages()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .clear
        view.pageShadowsEnabled = false
        view.setAccessibilityLabel("Preview")
        return view
    }

    func updateNSView(_ view: PDFPages, context: Context) {
        view.pageChanged = { [weak model] in if model?.page != $0 { model?.page = $0 } }
        if view.document !== document {
            view.document = document
            view.goToFirstPage(nil)
            // Nothing is announced for the page it starts on.
            view.tell()
        }
        view.mark(marks, place)
        model.scroller = view
    }

    static func dismantleNSView(_ view: PDFPages, coordinator: ()) { view.document = nil }
}

final class PDFPages: PDFView, PreviewScroller {
    var responder: NSView { self }
    var scrolled: NSScrollView? { documentView?.enclosingScrollView }
    var pageChanged: ((String?) -> Void)?
    private var marked: (places: [PreviewFinds.PagePlace], place: Int) = ([], 0)
    /// The marks on the pages, for each place. They are never saved.
    private var notes: [[PDFAnnotation]] = []

    /// Pages are white, whatever the panel is.
    private static let (found, current) = (NSColor(srgbRed: 0.72, green: 0.95, blue: 0.86, alpha: 1), NSColor(srgbRed: 0.32, green: 0.86, blue: 0.67, alpha: 1))

    func mark(_ places: [PreviewFinds.PagePlace], _ place: Int) {
        let isNew = places.count != marked.places.count || zip(places, marked.places).contains { $0.page !== $1.page || $0.lines != $1.lines }
        guard isNew || place != marked.place else { return }
        if isNew {
            for note in notes.joined() { note.page?.removeAnnotation(note) }
            notes = places.map { place in
                place.lines.map { line in
                    let note = PDFAnnotation(bounds: line.insetBy(dx: -1, dy: 0), forType: .highlight, withProperties: nil)
                    note.color = Self.found
                    place.page.addAnnotation(note)
                    return note
                }
            }
        } else if notes.indices.contains(marked.place) {
            paint(marked.place, Self.found)
        }
        marked = (places, place)
        guard places.indices.contains(place) else { return }
        paint(place, Self.current)
        // Once it has its size.
        DispatchQueue.main.async { [weak self] in self?.reveal(places[place]) }
    }

    private func paint(_ place: Int, _ colour: NSColor) {
        for note in notes[place] {
            note.color = colour
            note.page.map(annotationsChanged)
        }
    }

    private func reveal(_ place: PreviewFinds.PagePlace) {
        guard place.page.document === document, let line = place.lines.first else { return }
        layoutDocumentView()
        let whole = place.page.bounds(for: displayBox)
        // With the lines above it in sight, but not the page before.
        let top = min(line.maxY + bounds.height / 3 / max(scaleFactor, 0.1), whole.maxY)
        go(to: PDFDestination(page: place.page, at: NSPoint(x: whole.minX, y: top)))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: .PDFViewPageChanged, object: self)
        if window != nil { NotificationCenter.default.addObserver(self, selector: #selector(tell), name: .PDFViewPageChanged, object: self) }
    }

    @objc func tell() {
        guard let document, document.pageCount > 1, let page = currentPage else { return }
        let text = "\(document.index(for: page) + 1) of \(document.pageCount)"
        // Not while the view is being drawn.
        DispatchQueue.main.async { [weak self] in self?.pageChanged?(text) }
    }
}

/// Films, sound, Office files and fonts.
struct QuickLookPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else { return NSView() }
        view.autostarts = false
        view.shouldCloseWithWindow = false
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? QLPreviewView, (view.previewItem as? NSURL) as URL? != url else { return }
        view.previewItem = url as NSURL
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? QLPreviewView)?.close() }
}
