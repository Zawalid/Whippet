import AppKit
import WhippetCore
import SwiftUI

/// One place in the grid: the whole picture, and below it a short name or the line that was looked for.
struct TileCanvas: NSViewRepresentable {
    var shown: TileDrawing.Shown
    let pictures: SmallPictures

    func makeNSView(context: Context) -> TileDrawing {
        let view = TileDrawing()
        view.pictures = pictures
        pictures.add(view)
        return view
    }

    func updateNSView(_ view: TileDrawing, context: Context) { view.show(shown) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TileDrawing, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class TileDrawing: NSView {
    struct Shown: Equatable {
        var row: LauncherRow
        var caption: String
        var query: String
        var tile: PictureGrid.Tile
        var isSelected: Bool
        var isMarked: Bool
        var isRenaming: Bool
    }

    weak var pictures: SmallPictures?
    private var shown: Shown?
    var path: String? { shown?.row.path }

    private static let nameFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private static let chosenFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let foundFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private static let dayFont = NSFont.systemFont(ofSize: 11.5)
    private static let lengthFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let (text, soft, dim, accent) = (NSColor(Theme.text), NSColor(Theme.text2), NSColor(Theme.text3), NSColor(Theme.accentText))
    private static let (stripe, marked, edge, frame) = (NSColor(Theme.stripe), NSColor(Theme.accentSoft), NSColor(Theme.keyEdge), NSColor(Theme.onPicture))
    private static let cloud = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 20, weight: .regular).applying(.init(paletteColors: [dim])))

    static func radius(_ isBare: Bool) -> CGFloat { isBare ? 9 : 12 }

    override var isFlipped: Bool { true }
    /// The list handles the mouse.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    func show(_ new: Shown) {
        guard new != shown else { return }
        shown = new
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { needsDisplay = true }
        super.setFrameSize(size)
    }

    // A new image each time. Drawing over the one on the screen waits until that is not used any more, and a whole row of
    // pictures changes at once.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        let space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.displayP3)
        let (width, height) = (Int((bounds.width * scale).rounded(.up)), Int((bounds.height * scale).rounded(.up)))
        guard width > 0, height > 0, let space, space.model == .rgb, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        paint(context)
        NSGraphicsContext.current = before
        layer?.contentsScale = scale
        layer?.contents = context.makeImage()
    }

    private func paint(_ context: CGContext) {
        guard let shown else { return }
        let (row, tile) = (shown.row, shown.tile)
        if !shown.isSelected {
            // The highlight is a view of its own, below this one, and moves.
            let area = shown.isMarked ? bounds : tile.cell
            let radius: CGFloat = shown.isMarked ? Self.radius(tile.isBare) : tile.isBare ? 6 : 8
            (shown.isMarked ? Self.marked : Self.stripe).setFill()
            NSBezierPath(roundedRect: area, xRadius: radius, yRadius: radius).fill()
        }
        let small = pictures?[row.path]
        let isPicture = PictureGrid.sort(of: row.name) != .other && !row.isFolder
        if let small, small.isCloudOnly, isPicture {
            if let cloud = Self.cloud { put(cloud, cloud.size, in: tile.cell) }
        } else if let small, let image = small.image, !small.isIcon {
            draw(image, small, tile, context)
        } else if small == nil, isPicture {
            // On its way. An icon first would only flash.
        } else {
            let side = min((tile.cell.height * 0.72).rounded(), 84)
            let icon = small?.image.map { NSImage(cgImage: $0, size: NSSize(width: side, height: side)) } ?? Icons.largeByType(name: row.name, isFolder: row.isFolder)
            put(icon, CGSize(width: side, height: side), in: tile.cell)
        }
        if shown.isMarked { Ink.tick(in: NSRect(x: tile.cell.maxX - 24, y: tile.cell.minY + 5, width: 19, height: 19)) }
        if !tile.isBare, !shown.isRenaming { write(shown) }
    }

    private func put(_ image: NSImage, _ size: CGSize, in area: CGRect) {
        image.draw(
            in: NSRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    /// Where a picture of this size goes. A small one is not blown up.
    static func place(of size: CGSize, in cell: CGRect) -> CGRect {
        let scale = min(cell.width / max(size.width, 1), cell.height / max(size.height, 1), 1)
        let fit = CGSize(width: max(size.width * scale, 1), height: max(size.height * scale, 1))
        return CGRect(x: cell.midX - fit.width / 2, y: cell.midY - fit.height / 2, width: fit.width, height: fit.height)
    }

    private func draw(_ image: CGImage, _ small: SmallPicture, _ tile: PictureGrid.Tile, _ context: CGContext) {
        let place = Self.place(of: small.size ?? CGSize(width: image.width, height: image.height), in: tile.cell)
        let radius = min(tile.isBare ? 3 : 5, place.width / 2, place.height / 2)
        let outline = CGPath(roundedRect: place, cornerWidth: radius, cornerHeight: radius, transform: nil)
        // The shadow only around it, since a picture may have holes.
        context.saveGState()
        context.addRect(place.insetBy(dx: -12, dy: -12))
        context.addPath(outline)
        context.clip(using: .evenOdd)
        context.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 5, color: CGColor(gray: 0, alpha: 0.22))
        context.setFillColor(.black)
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(outline)
        context.clip()
        context.interpolationQuality = .high
        context.translateBy(x: place.minX, y: place.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: place.size))
        for part in pictures?.frames(in: small.isCloudOnly ? "" : shown?.row.path ?? "") ?? [] {
            let box = CGRect(x: part.minX * place.width, y: part.minY * place.height, width: part.width * place.width, height: part.height * place.height).insetBy(dx: -2, dy: -1.5)
            let around = CGPath(roundedRect: box, cornerWidth: min(2, box.width / 2), cornerHeight: min(2, box.height / 2), transform: nil)
            context.addPath(around)
            context.setFillColor(Self.frame.withAlphaComponent(0.22).cgColor)
            context.fillPath()
            context.addPath(around)
            context.setStrokeColor(Self.frame.cgColor)
            context.setLineWidth(1.3)
            context.strokePath()
        }
        context.restoreGState()
        context.addPath(outline)
        context.setStrokeColor(Self.edge.cgColor)
        context.setLineWidth(0.5)
        context.strokePath()

        guard let time = small.time else { return }
        let label = NSAttributedString(string: time, attributes: [.font: Self.lengthFont, .foregroundColor: NSColor.white])
        let width = label.size().width.rounded(.up) + 12
        let pill = NSRect(x: place.maxX - width - 6, y: place.maxY - 24, width: width, height: 17)
        guard pill.minX >= place.minX else { return }
        NSColor(white: 0, alpha: 0.62).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
        Ink.put(label, at: pill.minX, room: pill.width, middle: pill.midY, align: 0.5)
    }

    /// From the bottom of the picture to the middle of each line below it.
    static let (firstLine, secondLine): (CGFloat, CGFloat) = (13, 29)

    private func write(_ shown: Shown) {
        let (cell, isSelected) = (shown.tile.cell, shown.isSelected)
        let font = isSelected ? Self.chosenFont : Self.nameFont
        func put(_ text: NSAttributedString, _ line: CGFloat, cut: CTLineTruncationType) { Ink.put(text, at: cell.minX, room: cell.width, middle: cell.maxY + line, align: 0.5, cut: cut) }
        guard let hit = shown.row.hit else {
            let name = NSMutableAttributedString(string: shown.caption, attributes: [.font: font, .foregroundColor: isSelected ? Self.text : Self.soft])
            for range in Self.found(shown.query, in: shown.caption) { name.addAttributes([.foregroundColor: Self.accent, .font: Self.foundFont], range: range) }
            return put(name, Self.firstLine, cut: .middle)
        }
        let (said, marks) = Self.around(hit, in: cell.width)
        let line = NSMutableAttributedString(string: said, attributes: [.font: font, .foregroundColor: Self.text])
        for mark in marks where NSMaxRange(mark) <= line.length { line.addAttributes([.font: Self.foundFont, .foregroundColor: Self.accent], range: mark) }
        put(line, Self.firstLine, cut: .end)
        put(NSAttributedString(string: DateGroups.day(hit.changed), attributes: [.font: Self.dayFont, .foregroundColor: Self.dim]), Self.secondLine, cut: .end)
    }

    private static func found(_ query: String, in name: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        func range(_ word: String) -> NSRange? {
            let found = (name as NSString).range(of: word, options: [.caseInsensitive, .diacriticInsensitive])
            return found.location == NSNotFound ? nil : found
        }
        return range(query).map { [$0] } ?? query.split(separator: " ").compactMap { range(String($0)) }
    }

    /// The line from a few words before what was found, where all of it would not fit.
    private static func around(_ hit: InsideHit, in room: CGFloat) -> (String, [NSRange]) {
        let text = hit.text as NSString
        guard let first = hit.marks.map(\.location).min(), first <= text.length else { return (hit.text, hit.marks) }
        // About as many letters as there is room for.
        let letters = Int(room / 6)
        guard text.length > letters, first > letters / 3 else { return (hit.text, hit.marks) }
        let from = min(first, max(first - letters / 4, text.length - letters))
        let space = text.range(of: " ", options: [], range: NSRange(location: from, length: first - from))
        let start = text.rangeOfComposedCharacterSequence(at: space.location == NSNotFound ? from : space.location + 1).location
        return ("\u{2026}" + text.substring(from: start), hit.marks.filter { $0.location >= start }.map { NSRange(location: $0.location - start + 1, length: $0.length) })
    }
}
