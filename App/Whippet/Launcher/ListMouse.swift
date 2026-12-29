import AppKit
import SwiftUI

/// The mouse over the list: moving, clicking with or without keys held, and dragging one or several files out.
/// It lies over all rows, since handlers on every row would slow down each key press.
struct ListMouse: NSViewRepresentable {
    let model: LauncherModel
    /// The pointer moved itself, to this place in the list.
    let moved: (CGPoint) -> Void

    func makeNSView(context: Context) -> MouseView { MouseView() }

    func updateNSView(_ view: MouseView, context: Context) { (view.model, view.moved) = (model, moved) }
}

final class MouseView: NSView, NSDraggingSource {
    weak var model: LauncherModel?
    var moved: ((CGPoint) -> Void)?
    /// The item, not its number: the list may be made again before the button is let go.
    private var press: (event: NSEvent, id: String)?

    override var isFlipped: Bool { true }

    /// The switch above a list by size has buttons of its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let place = convert(point, from: superview)
        if case .views? = model?.lines(from: place.y, to: place.y + 0.1).first?.content { return nil }
        return super.hitTest(point)
    }

    override func isAccessibilityElement() -> Bool { false }
    // The app is never the active one.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseMoved(with event: NSEvent) { moved?(place(event)) }
    override func mouseEntered(with event: NSEvent) { moved?(place(event)) }

    override func mouseDown(with event: NSEvent) {
        press = model.flatMap { model in model.row(at: place(event)).map { (event, model.rows[$0].id) } }
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        self.press = nil
        // Let go over another row: the person thought better of it.
        guard let model, let row = model.row(at: place(event)), model.rows[row].id == press.id else { return }
        // The sign that takes it off the shelf, at the end of its row.
        if model.rows[row].takesOff, place(event).x > bounds.width - RowDrawing.signRoom { return model.clickSign(row) }
        model.click(row, flags: press.event.modifierFlags)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let model, let row = model.rows.firstIndex(where: { $0.id == press.id }) else { return }
        let (from, to) = (press.event.locationInWindow, event.locationInWindow)
        guard hypot(to.x - from.x, to.y - from.y) > 4 else { return }
        self.press = nil
        let rows = model.dragged(row)
        guard !rows.isEmpty else { return }
        let start = convert(from, from: nil)
        let items = rows.enumerated().map { index, row in
            let item = NSDraggingItem(pasteboardWriter: URL(filePath: row.path) as NSURL)
            let shift = CGFloat(min(index, 4)) * 4
            // A picture is dragged as itself, small enough to see where it goes.
            let small = model.isGrid ? model.pictures[row.path].flatMap { $0.isIcon ? nil : $0.image } : nil
            let size = small.map { TileDrawing.place(of: CGSize(width: $0.width, height: $0.height), in: CGRect(x: 0, y: 0, width: 96, height: 96)).size } ?? CGSize(width: 32, height: 32)
            item.setDraggingFrame(
                NSRect(x: start.x - size.width / 2 + shift, y: start.y - size.height / 2 + shift, width: size.width, height: size.height),
                contents: small.map { NSImage(cgImage: $0, size: size) } ?? Icons.cached(row.path) ?? Icons.byType(name: row.name, isFolder: row.isFolder))
            return item
        }
        beginDraggingSession(with: items, event: press.event, source: self).animatesToStartingPositionsOnCancelOrFail = true
        model.isDraggingRows = true
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { model?.isDraggingRows = false }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Inside the panel only the shelf takes them, and no field or preview.
        context == .outsideApplication ? [.copy, .move, .link, .generic] : .private
    }
}
