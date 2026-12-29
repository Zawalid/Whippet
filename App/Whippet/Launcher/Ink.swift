import AppKit

/// Drawn directly, in flipped views: SwiftUI's text costs several times more.
@MainActor
enum Ink {
    /// Returns the width used. Core Text lays the text out once, for both its width and its drawing.
    /// `align` is 0 at the start of the room, 0.5 in its middle and 1 at its end.
    @discardableResult
    static func put(_ text: NSAttributedString, at x: CGFloat, room: CGFloat, middle: CGFloat, align: CGFloat = 0, cut place: CTLineTruncationType = .middle) -> CGFloat {
        guard room > 8, text.length > 0, let context = NSGraphicsContext.current?.cgContext else { return 0 }
        var line = CTLineCreateWithAttributedString(text)
        var (ascent, descent): (CGFloat, CGFloat) = (0, 0)
        var width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        if width > room {
            let dots = NSAttributedString(string: "\u{2026}", attributes: text.attributes(at: 0, effectiveRange: nil))
            guard let cut = CTLineCreateTruncatedLine(line, room, place, CTLineCreateWithAttributedString(dots)) else { return 0 }
            line = cut
            width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x + max(room - width, 0) * align, y: (middle + (ascent - descent) / 2).rounded())
        CTLineDraw(line, context)
        return width
    }

    /// The sign of a marked item.
    static func tick(in circle: NSRect) {
        NSColor(Theme.accentText).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let unit = circle.width / 17
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: circle.minX + 4.6 * unit, y: circle.midY + 0.3 * unit))
        tick.line(to: NSPoint(x: circle.minX + 7 * unit, y: circle.midY + 2.7 * unit))
        tick.line(to: NSPoint(x: circle.minX + 11.6 * unit, y: circle.midY - 2.6 * unit))
        (tick.lineWidth, tick.lineCapStyle, tick.lineJoinStyle) = (1.8 * unit, .round, .round)
        NSColor(Theme.accentInk).setStroke()
        tick.stroke()
    }
}
