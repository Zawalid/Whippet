import FileIndex
import Foundation
import IOKit.ps
import Inside
import WhippetCore

/// The one index of what files say, and what it is doing.
@MainActor
@Observable
final class InsideService {
    private(set) var status: InsideStatus
    /// On the disk, in bytes.
    private(set) var size: Int64 = 0
    /// More may be found now.
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored let keeper: InsideKeeper
    @ObservationIgnored private var telling: Task<Void, Never>?

    var progress: InsideProgress {
        switch status {
        case .off: .off
        case .reading(let percent): .reading(percent, isWaiting: false)
        case .waiting(let percent): .reading(percent, isWaiting: true)
        case .ready: .ready
        case .failed: .failed
        }
    }

    var isOn: Bool { status != .off }

    init(folder: URL, rules: InsideRules, isOn: Bool, hasPower: @escaping @Sendable () -> Bool = InsideService.hasPower) {
        status = isOn ? .reading(0) : .off
        let relay = Relay()
        keeper = InsideKeeper(file: folder.appending(path: "inside.index"), rules: rules, hasPower: hasPower) { status in
            DispatchQueue.main.async { relay.service?.heard(status) }
        }
        relay.service = self
        if isOn { keeper.start() } else { keeper.erase() }
        DispatchQueue.global(qos: .userInitiated).async { Folding.prepare() }
    }

    /// Made before the service it tells.
    private final class Relay: @unchecked Sendable { weak var service: InsideService? }

    private func heard(_ new: InsideStatus) {
        // One that was just turned off may still have something to say, and one that was just turned on may hear of that.
        guard isOn, new != .off else { return }
        status = new
        if telling != nil { return }
        telling = Task { [weak self] in
            // While it reads there is something new many times a second.
            try? await Task.sleep(for: .milliseconds(300))
            guard let self else { return }
            self.telling = nil
            self.measure()
            self.changed()
        }
    }

    private func measure() { size = keeper.store?.size ?? 0 }

    /// Turning it off takes what was read off the disk.
    func turn(on: Bool) {
        guard on != isOn else { return }
        status = on ? .reading(0) : .off
        if on { keeper.start() } else { keeper.erase() }
        size = 0
        changed()
    }

    func stop() { keeper.stop() }

    /// For checks.
    func pretend(_ new: InsideStatus) {
        status = new
        changed()
    }

    /// Reading everything the first time takes minutes of work, which a battery should not pay for when it is low.
    nonisolated static func hasPower() -> Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return false }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return true }
        if IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? != kIOPMBatteryPowerKey { return true }
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        return sources.contains { source in
            let facts = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            guard let now = facts?[kIOPSCurrentCapacityKey] as? Int, let full = facts?[kIOPSMaxCapacityKey] as? Int, full > 0 else { return false }
            return now * 2 > full
        }
    }
}
