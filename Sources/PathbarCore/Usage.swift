import FileIndex
import Foundation

/// What the person uses, kept on this Mac only: it lifts items in searches and fills the start screen.
public struct Usage: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        /// How much it is used, as of `date`. Halves every 21 days.
        var weight: Double
        var date: Date
        var isFolder: Bool
        /// When it was last opened or acted on, not only walked through.
        var opened: Date?
    }

    public struct Place: Codable, Equatable, Sendable {
        public var path: String
        public var isFolder: Bool

        public init(path: String, isFolder: Bool) {
            (self.path, self.isFolder) = (path, isFolder)
        }
    }

    static let halfLife: TimeInterval = 21 * 24 * 3600
    private static let itemLimit = 1500
    private static let pickLimit = 1000

    var items: [String: Item] = [:]
    /// For each typed text, how often each item was chosen for it. A newer habit takes over from an older one.
    var picks: [String: [String: Double]] = [:]
    public private(set) var pinned: [Place]
    /// Not there in what was kept before there were any.
    var ran: ScriptRuns?
    var shelved: Shelf?

    /// What was put aside to be moved, copied or shared together.
    public var shelf: Shelf {
        get { shelved ?? Shelf() }
        set { shelved = newValue.isEmpty ? nil : newValue }
    }

    public init(home: String) {
        pinned = [home, home + "/Desktop", home + "/Documents", home + "/Downloads"].map { Place(path: $0, isFolder: true) }
    }

    // MARK: Learning

    /// `opened` is false for a folder only walked through: it ranks, but is not listed under Recent.
    public mutating func record(_ path: String, isFolder: Bool, opened: Bool, typed: String, now: Date = .now) {
        let before = items[path]
        items[path] = Item(
            weight: (before.map { Self.weight($0, now: now) } ?? 0) + (opened ? 1 : 0.5), date: now, isFolder: isFolder,
            opened: opened ? now : before?.opened)
        let key = Self.key(typed)
        if !key.isEmpty {
            var chosen = (picks[key] ?? [:]).mapValues { $0 / 2 }.filter { $0.value > 0.1 }
            chosen[path] = (picks[key]?[path] ?? 0) + 1
            if picks[key] == nil, picks.count >= Self.pickLimit, let any = picks.min(by: { ($0.value.values.max() ?? 0) < ($1.value.values.max() ?? 0) }) {
                picks[any.key] = nil
            }
            picks[key] = chosen
        }
        if items.count > Self.itemLimit {
            let least = items.sorted { Self.weight($0.value, now: now) < Self.weight($1.value, now: now) }.prefix(items.count - Self.itemLimit + 100)
            least.forEach { items[$0.key] = nil }
        }
    }

    /// What was forgotten, should it come back.
    public struct Memory: Sendable {
        var items: [String: Item]
        var picks: [String: [String: Double]]
        var pinned: [(index: Int, place: Place)]
        var runs: [ScriptRuns.Run]
        public var shelf: Shelf.Memory
    }

    /// Something that is gone, with everything that was in it.
    @discardableResult
    public mutating func forget(_ path: String) -> Memory {
        func isGone(_ other: String) -> Bool { other == path || other.hasPrefix(path + "/") }
        let memory = Memory(
            items: items.filter { isGone($0.key) }, picks: picks.mapValues { $0.filter { isGone($0.key) } }.filter { !$0.value.isEmpty },
            pinned: pinned.enumerated().filter { isGone($0.element.path) }.map { ($0.offset, $0.element) },
            runs: ran?.forget(in: path) ?? [], shelf: shelf.leave([path]))
        items = items.filter { !isGone($0.key) }
        picks = picks.mapValues { $0.filter { !isGone($0.key) } }.filter { !$0.value.isEmpty }
        pinned.removeAll { isGone($0.path) }
        return memory
    }

    /// It came back. What was learned about its path since counts more.
    public mutating func remember(_ memory: Memory) {
        items.merge(memory.items) { new, _ in new }
        for (typed, chosen) in memory.picks { picks[typed, default: [:]].merge(chosen) { new, _ in new } }
        for (index, place) in memory.pinned where !isPinned(place.path) { pinned.insert(place, at: min(index, pinned.count)) }
        if !memory.runs.isEmpty { runs.remember(memory.runs) }
        shelf.restore(memory.shelf)
    }

    /// Something that has another path now, with everything in it.
    public mutating func moved(from old: String, to new: String) {
        moved({ $0 == old || $0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : $0 })
    }

    /// Many things at once, whose names may have passed between them: `path` says where something is now.
    public mutating func moved(_ path: (String) -> String) {
        // What was remembered for something else at the new path is over.
        items = Dictionary(items.map { (path($0.key), $0.value) }) { $0.date > $1.date ? $0 : $1 }
        picks = picks.mapValues { Dictionary($0.map { (path($0.key), $0.value) }) { max($0, $1) } }
        pinned = pinned.map { Place(path: path($0.path), isFolder: $0.isFolder) }
        ran?.moved(path)
        shelf.moved(path)
    }

    public func signal(for typed: String, now: Date = .now) -> UsageSignal {
        let best = picks[Self.key(typed)]?.max { ($0.value, $0.key) < ($1.value, $1.key) }
        return UsageSignal(
            items: items.mapValues { 1 - exp(-Self.weight($0, now: now) / 4) },
            picked: best.flatMap { $0.value >= 2 ? $0.key : nil })
    }

    /// Opened or acted on, newest first. Where pins are shown too, those are left out.
    public func recent(limit: Int = 30, withPinned: Bool = false) -> [Place] {
        let hidden = withPinned ? [] : Set(pinned.map(\.path))
        return items.filter { $0.value.opened != nil && !hidden.contains($0.key) }
            .sorted { $0.value.opened! > $1.value.opened! }.prefix(limit)
            .map { Place(path: $0.key, isFolder: $0.value.isFolder) }
    }

    /// Folders to put things in: the last used first, then the pinned ones.
    public func folders(limit: Int = 30) -> [Place] {
        let used = items.filter(\.value.isFolder).sorted { ($0.value.date, $1.key) > ($1.value.date, $0.key) }.prefix(limit).map { Place(path: $0.key, isFolder: true) }
        let known = Set(used.map(\.path))
        return used + pinned.filter { $0.isFolder && !known.contains($0.path) }
    }

    // MARK: Pins

    public func isPinned(_ path: String) -> Bool { pinned.contains { $0.path == path } }

    public mutating func setPinned(_ on: Bool, _ place: Place) {
        pinned.removeAll { $0.path == place.path }
        if on { pinned.append(place) }
    }

    private static func weight(_ item: Item, now: Date) -> Double {
        item.weight * pow(0.5, max(now.timeIntervalSince(item.date), 0) / halfLife)
    }

    private static func key(_ typed: String) -> String {
        typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
