import AppKit
import PathbarCore
import SwiftUI

@MainActor
final class BarController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 700, height: 430)

    let model = BarModel()
    private let preferences: Preferences
    private let panel = BarPanel(size: BarController.size)
    private var holdOpen = false
    private var release: DispatchWorkItem?

    init(preferences: Preferences, openSettings: @escaping () -> Void) {
        self.preferences = preferences
        super.init()
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: BarView(model: model))
        panel.keyHandler = { [weak model] in model?.handle($0) }
        model.close = { [weak self] in self?.close() }
        model.openSettings = openSettings
        model.keepingOpen = { [weak self] work in
            guard let self else { return work() }
            holdOpen = true
            work()
            panel.makeKeyAndOrderFront(nil)
            // Finder reorders its windows after the script returns.
            release?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, holdOpen else { return }
                holdOpen = false
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
                    panel.makeKey()
                } else {
                    close()
                }
            }
            release = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
        }
    }

    func toggle() {
        if panel.isVisible { close() } else { open() }
    }

    /// False when Finder could not be read; the bar then says why.
    @discardableResult
    func open() -> Bool {
        do {
            show(try model.finder.context())
            return true
        } catch {
            show(FinderContext(), notice: notice(for: error))
            return false
        }
    }

    func openWarpHere() {
        do {
            let context = try model.finder.context()
            guard let folder = context.folder else { return show(context) }
            if let problem = Opener.run(Editors.warp, folder: folder) {
                show(context, notice: Notice(text: problem))
            } else {
                close()
            }
        } catch {
            show(FinderContext(), notice: notice(for: error))
        }
    }

    func copyCurrentPath() {
        if open() { model.copy(.plain) }
    }

    func close() {
        holdOpen = false
        panel.orderOut(nil)
    }

    func show(_ context: FinderContext, notice: Notice? = nil) {
        model.open(context: context, commands: preferences.commands, notice: notice)
        panel.setFrame(frame(over: context.frame), display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Centred over the Finder window, just below its toolbar, and kept on that screen.
    private func frame(over window: CGRect?) -> NSRect {
        let size = Self.size
        let screen = window.flatMap { rect in
            NSScreen.screens.first { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) }
        } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        let anchor = window ?? visible.insetBy(dx: 0, dy: visible.height * 0.12)
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        let y = min(max(anchor.maxY - 52 - size.height, visible.minY + 8), visible.maxY - size.height - 8)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func notice(for error: Error) -> Notice {
        switch error {
        case FinderError.notAllowed: .notAllowed
        case FinderError.failed(let message): Notice(text: message)
        default: Notice(text: error.localizedDescription)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if !holdOpen { close() }
    }
}
