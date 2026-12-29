import AppKit
import WhippetCore
import SwiftUI

/// Shows and hides the panel.
@MainActor
final class LauncherController: NSObject, NSWindowDelegate {
    let model: LauncherModel
    let panel = LauncherPanel()
    /// Off in checks, where another program takes the picture.
    var closesOnFocusLoss = true
    private let usage: UsageStore
    private let large = PreviewPanel()
    private var layout: PanelLayout { model.layout }
    private let guides = SnapGuides()
    private var wasSnapped = false

    init(model: LauncherModel, usage: UsageStore) {
        (self.model, self.usage) = (model, usage)
        super.init()
        panel.delegate = self
        panel.contentView = content()
        panel.dragAdjust = { [weak self] in self?.adjust($0) ?? $0 }
        panel.dragEnded = { [weak self] in self?.finishDrag($0) }
        panel.stripDoubleClicked = { [weak self] in self?.resetPlace() }
        panel.keyHandler = { [weak model] in model?.handle($0) ?? false }
        panel.isGrid = { [weak model] in model?.goesFourWays ?? false }
        panel.hasActions = { [weak model] in model?.menu != nil }
        panel.isOnSwitch = { [weak model] in model?.batch.map { !$0.focus.isText } ?? false }
        model.releaseField = { [weak self] in _ = self?.panel.makeFirstResponder(nil) }
        panel.text = { [weak model] in model?.fieldText ?? "" }
        model.close = { [weak self] in self?.close() }
        model.pickerDismissed = { [weak self] in
            guard let self, panel.isVisible else { return }
            // Dismissed by clicking somewhere else, or with Escape.
            if panel.isKeyWindow || !closesOnFocusLoss || model.isKept { panel.present() } else { close() }
        }
        model.reopen = { [weak self] in self?.show() }
        layout.changed = { [weak self] in self?.follow() }
        model.showLarge = { [weak self] path in
            guard let self else { return }
            large.show(path, over: panel)
        }
        panel.isInPreview = { [weak model] in model?.preview.isFocused == true && model?.menu == nil && model?.dropMenu == nil && model?.asking == nil }
        panel.focusMoved = { [weak model] isInPreview in
            // The field takes the focus while it is drawn, when nothing may change that did not.
            if let model, model.preview.isFocused != isInPreview { model.preview.isFocused = isInPreview }
        }
        model.pasteText = { [weak self] in
            self?.panel.focusField()
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
        }
        model.focusField = { [weak self] in self?.panel.focusField() }
        model.preview.returnFocus = { [weak self] in self?.panel.focusField() }
        model.focusPreview = { [weak self] in
            if let self, let view = self.model.preview.scroller?.responder { _ = self.panel.makeFirstResponder(view) }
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
        if !panel.isVisible { return open() }
        // Kept open while another app has the keyboard: the shortcut brings the keyboard back.
        if panel.isKeyWindow { return close() }
        model.lookFrontAgain(isOverFinder: FinderBridge.isInFront)
        panel.present()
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
        // One that is kept open stays where it is.
        if !panel.isVisible { place() }
        // The field takes focus while it is laid out, so the first letter is not lost.
        panel.contentView?.layoutSubtreeIfNeeded()
        // Closing Settings hides the app, to give the keyboard back to the one before it.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.present()
    }

    func close() {
        guard panel.isVisible else { return }
        guides.hide()
        panel.orderOut(nil)
        model.closed()
        usage.save()
    }

    func windowDidBecomeKey(_ notification: Notification) { model.offerAgain() }

    func windowDidResignKey(_ notification: Notification) {
        if closesOnFocusLoss, !model.isKept, !model.isPicking { close() }
    }

    // MARK: Place and size

    /// The edges lie over everything else.
    private func content() -> NSView {
        let content = NSView(frame: NSRect(origin: .zero, size: layout.size))
        let host = NSHostingView(rootView: LauncherView(model: model))
        // The panel decides its size, not what is in it.
        host.sizingOptions = []
        let edges = PanelEdges()
        edges.resize = { [weak self] in self?.resize(from: $0, $1, by: $2) }
        edges.ended = { [weak self] in self?.finishResize() }
        for view in [host, edges] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        return content
    }

    private func set(_ frame: NSRect, display: Bool) {
        if layout.size != frame.size { layout.size = frame.size }
        panel.setFrame(frame, display: display)
    }

    private func place() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        set(layout.frame(on: screen.visibleFrame, screen.displayKey), display: false)
    }

    /// The size, the place or the preview changed while the panel may be open.
    private func follow() {
        guard panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }
        set(layout.frame(on: screen.visibleFrame, screen.displayKey), display: true)
    }

    private func resetPlace() {
        layout.reset()
        follow()
    }

    private func screen(under frame: NSRect) -> NSScreen? {
        func shared(_ screen: NSScreen) -> CGFloat {
            let part = screen.frame.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return NSScreen.screens.max { shared($0) < shared($1) }
    }

    private func adjust(_ wanted: NSRect) -> NSRect {
        guard let screen = screen(under: wanted) else { return wanted }
        let snapped = PanelPlacement.snap(wanted, in: screen.visibleFrame)
        guides.show(snapped.guides, in: screen.visibleFrame)
        // A tick on the trackpad each time the panel catches a line, as when aligning things in other Mac apps.
        let isSnapped = snapped.guides.contains(where: \.isActive)
        if isSnapped, !wasSnapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        wasSnapped = isSnapped
        return PanelPlacement.clamp(snapped.frame, to: screen.visibleFrame)
    }

    private func finishDrag(_ frame: NSRect) {
        guides.hide()
        wasSnapped = false
        if let screen = screen(under: frame) { layout.rememberPlace(frame, on: screen.visibleFrame, screen.displayKey) }
    }

    private func resize(from start: NSRect, _ edges: PanelPlacement.Edges, by change: NSSize) {
        guard let screen = screen(under: start) else { return }
        set(PanelPlacement.resize(start, edges: edges, by: change, in: screen.visibleFrame, preview: layout.isWide), display: true)
    }

    private func finishResize() {
        layout.rememberSize(panel.frame.size)
        finishDrag(panel.frame)
    }
}
