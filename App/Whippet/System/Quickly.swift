import Foundation
import Synchronization

/// Does work away from the main thread, waiting a moment for it. Nearly always it is done within that moment, so the
/// screen never shows an in-between state; when a disk is slow, the answer comes later and nothing freezes.
@MainActor
func quickly<T: Sendable>(
    wait: DispatchTimeInterval = .milliseconds(40), _ work: @escaping @Sendable () -> T, then: @escaping @MainActor (T) -> Void
) {
    let handoff = Handoff<T>()
    DispatchQueue.global(qos: .userInteractive).async {
        let value = work()
        let isLate = handoff.stage.withLock { stage in
            if case .left = stage { return true }
            stage = .done(value)
            return false
        }
        if isLate { DispatchQueue.main.async { then(value) } } else { handoff.ready.signal() }
    }
    _ = handoff.ready.wait(timeout: .now() + wait)
    let value: T? = handoff.stage.withLock { stage in
        if case .done(let value) = stage { return value }
        stage = .left
        return nil
    }
    if let value { then(value) }
}

private final class Handoff<T: Sendable>: Sendable {
    enum Stage { case working, done(T), left }
    let stage = Mutex(Stage.working)
    let ready = DispatchSemaphore(value: 0)
}
