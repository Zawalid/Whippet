import AppKit
import Quartz

/// Quick Look beside the launcher. macOS's own Quick Look window would take the keys, and the launcher would close.
@MainActor
final class PreviewPanel {
    private var panel: NSPanel?
    private var view: QLPreviewView?

    func show(_ path: String?, over launcher: NSWindow) {
        guard let path else {
            panel?.orderOut(nil)
            view?.previewItem = nil
            return
        }
        let panel = panel ?? make()
        view?.previewItem = URL(filePath: path) as NSURL
        let screen = launcher.screen?.visibleFrame ?? launcher.frame
        let size = NSSize(width: min(760, screen.width - 40), height: min(640, screen.height - 40))
        panel.setFrame(
            NSRect(x: launcher.frame.midX - size.width / 2, y: max(launcher.frame.midY - size.height / 2, screen.minY + 20), width: size.width, height: size.height),
            display: true)
        panel.orderFrontRegardless()
    }

    var isVisible: Bool { panel?.isVisible == true }

    private func make() -> NSPanel {
        let new = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        new.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 1)
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        new.isOpaque = false
        new.backgroundColor = .clear
        new.hasShadow = true
        new.becomesKeyOnlyIfNeeded = true
        new.isReleasedWhenClosed = false
        let back = NSVisualEffectView()
        back.material = .popover
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 18
        back.layer?.masksToBounds = true
        if let look = QLPreviewView(frame: .zero, style: .normal) {
            look.shouldCloseWithWindow = false
            look.autoresizingMask = [.width, .height]
            look.frame = back.bounds
            back.addSubview(look)
            view = look
        }
        new.contentView = back
        panel = new
        return new
    }
}
