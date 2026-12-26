import AppKit
import PathbarCore
import SwiftUI

/// Shows and hides the panel.
@MainActor
final class LauncherController: NSObject, NSWindowDelegate {
    let model: LauncherModel
    let panel = LauncherPanel()
    /// Off in checks, where another program takes the picture.
    var closesOnFocusLoss = true
    private let usage: UsageStore
    private let preview = PreviewPanel()

    init(model: LauncherModel, usage: UsageStore) {
        (self.model, self.usage) = (model, usage)
        super.init()
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: LauncherView(model: model))
        panel.keyHandler = { [weak model] in model?.handle($0) ?? false }
        panel.text = { [weak model] in model?.nav.text ?? "" }
        model.close = { [weak self] in self?.close() }
        model.reopen = { [weak self] in self?.show() }
        model.showPreview = { [weak self] path in
            guard let self else { return }
            preview.show(path, over: panel)
        }
        warmUp()
    }

    /// The first showing of a window is the slow one, so it happens at launch, unseen.
    private func warmUp() {
        panel.alphaValue = 0
        model.refresh()
        place()
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    func toggle() {
        if panel.isVisible { close() } else { open() }
    }

    func open(overFinder: Bool? = nil) {
        let overFinder = overFinder ?? FinderBridge.isInFront
        let session = model.open(overFinder: overFinder)
        panel.isSelectedOnOpening = model.selection != nil
        show()
        guard overFinder else { return }
        Task {
            let answer: Result<FinderContext, any Error>
            do { answer = .success(try await FinderBridge.context()) } catch { answer = .failure(error) }
            model.finderAnswered(answer, session: session)
        }
    }

    /// In a folder chosen elsewhere.
    func open(in folder: String) {
        model.open(overFinder: false, in: folder)
        show()
    }

    func show() {
        place()
        // The field takes focus while it is laid out, so the first letter is not lost.
        panel.contentView?.layoutSubtreeIfNeeded()
        // Closing Settings hides the app, to give the keyboard back to the one before it.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        model.closed()
        usage.save()
    }

    /// The middle of the screen in use, a little high.
    private func place() {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let size = LauncherPanel.size
        let y = visible.maxY - max(visible.height * 0.46 - size.height / 2, 40) - size.height
        panel.setFrame(NSRect(x: (visible.midX - size.width / 2).rounded(), y: max(y, visible.minY).rounded(), width: size.width, height: size.height), display: false)
    }

    func windowDidResignKey(_ notification: Notification) {
        if closesOnFocusLoss { close() }
    }
}
