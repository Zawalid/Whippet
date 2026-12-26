import AppKit
import SwiftUI

/// The mouse over the list: moving, clicking with or without keys held, and dragging one or several files out.
/// It lies over all rows, since handlers on every row would slow down each key press.
struct ListMouse: NSViewRepresentable {
    let model: LauncherModel
    /// The pointer moved itself, at this height in the list.
    let moved: (CGFloat) -> Void

    func makeNSView(context: Context) -> MouseView { MouseView() }

    func updateNSView(_ view: MouseView, context: Context) { (view.model, view.moved) = (model, moved) }
}

final class MouseView: NSView, NSDraggingSource {
    weak var model: LauncherModel?
    var moved: ((CGFloat) -> Void)?
    /// The item, not its number: the list may be made again before the button is let go.
    private var press: (event: NSEvent, id: String)?

    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    // The app is never the active one.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private func height(_ event: NSEvent) -> CGFloat { convert(event.locationInWindow, from: nil).y }

    override func mouseMoved(with event: NSEvent) { moved?(height(event)) }
    override func mouseEntered(with event: NSEvent) { moved?(height(event)) }

    override func mouseDown(with event: NSEvent) {
        press = model.flatMap { model in model.row(at: height(event)).map { (event, model.rows[$0].id) } }
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        self.press = nil
        // Let go over another row: the person thought better of it.
        guard let model, let row = model.row(at: height(event)), model.rows[row].id == press.id else { return }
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
            item.setDraggingFrame(
                NSRect(x: start.x - 16 + shift, y: start.y - 16 + shift, width: 32, height: 32),
                contents: Icons.cached(row.path) ?? Icons.byType(name: row.name, isFolder: row.isFolder))
            return item
        }
        beginDraggingSession(with: items, event: press.event, source: self).animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }
}
