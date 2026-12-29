import AppKit
import WhippetCore

/// The only code that opens a sharing window. It is never reached in checks, which replace what calls it.
///
/// A service and its delegate must live until it is done, which may be long after the panel went away, so they are kept
/// here. macOS sends the window up from one of ours: an unseen one where the panel was.
@MainActor
final class ShareDesk: NSObject {
    static let shared = ShareDesk()

    private var jobs: [Job] = []
    private var picking: Picking?
    private static var icons: [Sharing.Place: NSImage] = [:]

    private static func name(_ place: Sharing.Place) -> NSSharingService.Name {
        switch place {
        case .airDrop: .sendViaAirDrop
        case .mail: .composeEmail
        case .messages: .composeMessage
        // The name is from iPhoto's time; it adds to Photos.
        case .photos: .addToIPhoto
        }
    }

    private static func urls(_ paths: [String]) -> [URL] { paths.map { URL(filePath: $0) } }

    static func places(_ paths: [String]) -> [Sharing.Place] {
        let urls = urls(paths)
        return Sharing.Place.allCases.filter { NSSharingService(named: name($0))?.canPerform(withItems: urls) == true }
    }

    static func icon(_ place: Sharing.Place) -> NSImage? {
        if let icon = icons[place] { return icon }
        let icon = NSSharingService(named: name(place))?.image
        icons[place] = icon
        return icon
    }

    private var panel: NSWindow? { NSApp.windows.first { $0 is LauncherPanel } }

    /// The app has no Dock icon, so it has to come forward for its window to be in front and take typing.
    private func comeForward() {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
    }

    func share(_ place: Sharing.Place, _ paths: [String], ended: @escaping @MainActor ((any Error)?) -> Void) -> Bool {
        let urls = Self.urls(paths)
        guard let service = NSSharingService(named: Self.name(place)), service.canPerform(withItems: urls) else { return false }
        comeForward()
        service.delegate = job(service, ended: ended)
        service.perform(withItems: urls)
        return true
    }

    private func job(_ service: NSSharingService, ended: @escaping @MainActor ((any Error)?) -> Void) -> Job {
        let job = Job(service: service, window: ShareWindow(over: panel?.frame ?? NSScreen.main?.visibleFrame ?? .zero), ended: ended)
        job.done = { [weak self] job in self?.finish(job) }
        // A service that never says it is done must not pile up.
        if jobs.count >= 8 { jobs.removeFirst().window.orderOut(nil) }
        jobs.append(job)
        job.window.makeKeyAndOrderFront(nil)
        return job
    }

    private func finish(_ job: Job) {
        job.window.orderOut(nil)
        jobs.removeAll { $0 === job }
        // Gives the keyboard back to the app before, unless something of ours is still up.
        if jobs.isEmpty, !NSApp.windows.contains(where: { $0.isVisible && ($0 is LauncherPanel || $0.styleMask.contains(.titled)) }) { NSApp.hide(nil) }
    }

    func pick(_ paths: [String], chosen: @escaping @MainActor (Bool) -> Void, ended: @escaping @MainActor ((any Error)?) -> Void) {
        guard let view = panel?.contentView else { return chosen(false) }
        let picking = Picking(picker: NSSharingServicePicker(items: Self.urls(paths)), chosen: chosen)
        picking.job = { [weak self] service in self?.job(service, ended: ended) }
        picking.picker.delegate = picking
        self.picking = picking
        comeForward()
        // Over the bottom right corner, where the menu was.
        let corner = NSRect(x: view.bounds.maxX - 150, y: view.isFlipped ? view.bounds.maxY - 60 : 60, width: 1, height: 1)
        picking.picker.show(relativeTo: corner, of: view, preferredEdge: view.isFlipped ? .minY : .maxY)
    }

    /// Unseen, and only there for the sharing window to belong to. It goes to whatever space the person is on, also
    /// one of a full screen app.
    private final class ShareWindow: NSPanel {
        init(over frame: NSRect) {
            super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            (isOpaque, backgroundColor, hasShadow) = (false, .clear, false)
            (hidesOnDeactivate, isReleasedWhenClosed, ignoresMouseEvents) = (false, false, true)
        }

        override var canBecomeKey: Bool { true }
    }

    private final class Job: NSObject, NSSharingServiceDelegate {
        let service: NSSharingService
        let window: ShareWindow
        private let ended: @MainActor ((any Error)?) -> Void
        var done: (Job) -> Void = { _ in }

        init(service: NSSharingService, window: ShareWindow, ended: @escaping @MainActor ((any Error)?) -> Void) {
            (self.service, self.window, self.ended) = (service, window, ended)
        }

        func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any], sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
            window
        }

        func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
            ended(nil)
            done(self)
        }

        func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
            ended(error)
            done(self)
        }
    }

    private final class Picking: NSObject, NSSharingServicePickerDelegate {
        let picker: NSSharingServicePicker
        private let chosen: @MainActor (Bool) -> Void
        var job: (NSSharingService) -> Job? = { _ in nil }

        init(picker: NSSharingServicePicker, chosen: @escaping @MainActor (Bool) -> Void) { (self.picker, self.chosen) = (picker, chosen) }

        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, delegateFor sharingService: NSSharingService) -> (any NSSharingServiceDelegate)? {
            job(sharingService)
        }

        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            // After the service has been started, which the panel going away must not come before.
            let (chosen, isChosen) = (chosen, service != nil)
            DispatchQueue.main.async { chosen(isChosen) }
        }
    }
}
