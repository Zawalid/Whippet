import Carbon.HIToolbox
import WhippetCore

/// One system-wide shortcut, registered with Carbon, which needs no permission.
@MainActor
final class HotKey {
    private let handler: @MainActor () -> Void
    private var reference: EventHotKeyRef?
    private var registered: Shortcut?
    private let id: UInt32

    private static var installed: EventHandlerRef?
    private static var live: [UInt32: HotKey] = [:]
    private static var nextID: UInt32 = 1

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        id = Self.nextID
        Self.nextID += 1
    }

    /// False when macOS refuses the shortcut, usually because another app owns it.
    func register(_ shortcut: Shortcut) -> Bool {
        if registered == shortcut { return true }
        unregister()
        Self.installHandler()
        var new: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x5042_4152, id: id),
            GetApplicationEventTarget(), 0, &new)
        guard status == noErr, let new else { return false }
        reference = new
        registered = shortcut
        Self.live[id] = self
        return true
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        registered = nil
        Self.live[id] = nil
    }

    private static func installHandler() {
        guard installed == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                var pressed = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                guard status == noErr else { return status }
                // Application events arrive on the main thread.
                MainActor.assumeIsolated { HotKey.live[pressed.id]?.handler() }
                return noErr
            }, 1, &spec, nil, &installed)
    }
}
