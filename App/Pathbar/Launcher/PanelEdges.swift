import AppKit
import PathbarCore

/// The edges and corners of the panel, for resizing. A window without a title bar has none of its own.
final class PanelEdges: NSView {
    /// Given the frame when the drag began, the edges held and how far the pointer went since.
    var resize: ((_ start: NSRect, _ edges: PanelPlacement.Edges, _ change: NSSize) -> Void)?
    var ended: (() -> Void)?
    private var drag: (mouse: NSPoint, frame: NSRect, edges: PanelPlacement.Edges)?

    private static let reach: CGFloat = 5
    private static let corner: CGFloat = 14

    override func hitTest(_ point: NSPoint) -> NSView? { edges(at: convert(point, from: superview)).isEmpty ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func edges(at point: NSPoint) -> PanelPlacement.Edges {
        guard bounds.contains(point) else { return [] }
        let (left, right, bottom, top) = (point.x, bounds.maxX - point.x, point.y, bounds.maxY - point.y)
        guard min(left, right, bottom, top) < Self.reach else { return [] }
        var edges: PanelPlacement.Edges = []
        // Near a corner both edges are held.
        if left < Self.corner { edges.insert(.left) } else if right < Self.corner { edges.insert(.right) }
        if bottom < Self.corner { edges.insert(.bottom) } else if top < Self.corner { edges.insert(.top) }
        if edges.contains(.left) || edges.contains(.right), min(left, right) >= Self.reach, min(bottom, top) >= Self.corner { return [] }
        return edges
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        drag = (NSEvent.mouseLocation, window.frame, edges(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let mouse = NSEvent.mouseLocation
        resize?(drag.frame, drag.edges, NSSize(width: mouse.x - drag.mouse.x, height: mouse.y - drag.mouse.y))
    }

    override func mouseUp(with event: NSEvent) {
        if drag != nil { ended?() }
        drag = nil
    }

    override func resetCursorRects() {
        let (reach, corner, size) = (Self.reach, Self.corner, bounds.size)
        let (long, high) = (size.width - 2 * corner, size.height - 2 * corner)
        func add(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ position: NSCursor.FrameResizePosition) {
            addCursorRect(NSRect(x: x, y: y, width: width, height: height), cursor: .frameResize(position: position, directions: .all))
        }
        add(corner, 0, long, reach, .bottom)
        add(corner, size.height - reach, long, reach, .top)
        add(0, corner, reach, high, .left)
        add(size.width - reach, corner, reach, high, .right)
        add(0, 0, corner, reach, .bottomLeft)
        add(0, 0, reach, corner, .bottomLeft)
        add(size.width - corner, 0, corner, reach, .bottomRight)
        add(size.width - reach, 0, reach, corner, .bottomRight)
        add(0, size.height - reach, corner, reach, .topLeft)
        add(0, size.height - corner, reach, corner, .topLeft)
        add(size.width - corner, size.height - reach, corner, reach, .topRight)
        add(size.width - reach, size.height - corner, reach, corner, .topRight)
    }
}
