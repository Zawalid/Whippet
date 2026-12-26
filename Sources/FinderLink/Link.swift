import Foundation

/// Answers messages from the Finder extension. A sandboxed program can only reach it when its own entitlement names it.
public final class LinkServer: @unchecked Sendable {
    private let port: CFMessagePort
    // Only read after `init`.
    private let box: Box

    private final class Box: Sendable {
        let answer: @Sendable (Data) -> Data?
        init(_ answer: @escaping @Sendable (Data) -> Data?) { self.answer = answer }
    }

    /// Nil when another program already answers under this name. `answer` runs on a queue of its own, one at a time.
    public init?(name: String, answer: @escaping @Sendable (Data) -> Data?) {
        box = Box(answer)
        // The port keeps the box for as long as it may still call it.
        var context = CFMessagePortContext(
            version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { info in info.map { UnsafeRawPointer(Unmanaged<Box>.fromOpaque($0).retain().toOpaque()) } },
            release: { info in info.map { Unmanaged<Box>.fromOpaque($0).release() } }, copyDescription: nil)
        let made = CFMessagePortCreateLocal(nil, name as CFString, { _, _, data, info in
            guard let data, let info else { return nil }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            return box.answer(data as Data).map { Unmanaged.passRetained($0 as CFData) }
        }, &context, nil)
        guard let made else { return nil }
        // Within one program macOS hands out the port that is already there.
        CFMessagePortGetContext(made, &context)
        guard context.info == Unmanaged.passUnretained(box).toOpaque() else { return nil }
        port = made
        CFMessagePortSetDispatchQueue(port, DispatchQueue(label: "com.zawalid.pathbar.link", qos: .userInteractive))
    }

    public func stop() { CFMessagePortInvalidate(port) }
    deinit { stop() }
}

public enum LinkClient {
    /// Nil when nobody answers within `wait`.
    public static func send(_ message: Data, to name: String, wait: TimeInterval) -> Data? {
        guard let port = CFMessagePortCreateRemote(nil, name as CFString) else { return nil }
        defer { CFMessagePortInvalidate(port) }
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, 0, message as CFData, wait, wait, CFRunLoopMode.defaultMode.rawValue, &reply)
        let data = reply?.takeRetainedValue()
        return status == kCFMessagePortSuccess ? data as Data? : nil
    }
}
