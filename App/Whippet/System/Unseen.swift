import AppKit

/// Checks run beside someone's work, so their windows are there but cannot be seen, clicked or typed into.
@MainActor
enum Unseen {
    static var isOn = false
}

extension NSWindow {
    /// Shows it above the others. Every window of this app is shown here.
    func present(asKey: Bool = true) {
        if Unseen.isOn {
            (alphaValue, ignoresMouseEvents) = (0, true)
            return orderFrontRegardless()
        }
        if asKey { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    }
}
