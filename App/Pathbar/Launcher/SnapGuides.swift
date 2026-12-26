import AppKit
import PathbarCore

/// A see-through window over the screen with the dashed blue lines the panel catches on while it is dragged. From Apropos.
@MainActor
final class SnapGuides {
    private let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let view = GuideView()

    init() {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        window.contentView = view
    }

    func show(_ guides: [PanelPlacement.Guide], in screen: CGRect) {
        window.setFrame(screen, display: false)
        view.origin = screen.origin
        view.guides = guides
        view.needsDisplay = true
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        if window.isVisible { window.orderOut(nil) }
    }

    private final class GuideView: NSView {
        var guides: [PanelPlacement.Guide] = []
        var origin = CGPoint.zero

        override func draw(_ dirty: NSRect) {
            for guide in guides {
                NSColor.systemBlue.withAlphaComponent(guide.isActive ? 0.95 : 0.55).setStroke()
                let path = NSBezierPath()
                switch guide.axis {
                case .vertical:
                    path.move(to: NSPoint(x: guide.position - origin.x, y: 0))
                    path.line(to: NSPoint(x: guide.position - origin.x, y: bounds.height))
                case .horizontal:
                    path.move(to: NSPoint(x: 0, y: guide.position - origin.y))
                    path.line(to: NSPoint(x: bounds.width, y: guide.position - origin.y))
                }
                path.lineWidth = guide.isActive ? 2 : 1.5
                path.setLineDash([7, 6], count: 2, phase: 0)
                path.stroke()
            }
        }
    }
}

extension NSScreen {
    /// A name that stays with this display, so a place is remembered for it and not for whichever screen comes first.
    var displayKey: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
            let text = CFUUIDCreateString(nil, uuid) as String? else { return localizedName }
        return text
    }
}
