import FileIndex
import Foundation

/// The three ways to look at what takes up space in a folder.
public enum SpaceView: CaseIterable, Sendable {
    case here, files, builds

    public var title: String {
        switch self {
        case .here: "In here"
        case .files: "Largest files"
        case .builds: "Build folders"
        }
    }

    public var next: SpaceView {
        switch self {
        case .here: .files
        case .files: .builds
        case .builds: .here
        }
    }
}

/// What a row says about the room it takes.
public struct SpaceFacts: Equatable, Sendable {
    /// For what a build left behind.
    public struct Build: Equatable, Sendable {
        public var madeBy: String?
        public var reason: String
        public var projectChanged: Date?

        public init(madeBy: String?, reason: String, projectChanged: Date?) { (self.madeBy, self.reason, self.projectChanged) = (madeBy, reason, projectChanged) }
    }

    public var weight: SpaceWeigher.Weight
    /// Of the largest in the list.
    public var share: Double?
    /// Where it is, on a line of its own.
    public var place: String?
    public var isHidden = false
    public var build: Build?
    /// How many of the same file are in the folder shown.
    public var copies = 1

    public init(_ weight: SpaceWeigher.Weight, share: Double? = nil, place: String? = nil, isHidden: Bool = false, build: Build? = nil, copies: Int = 1) {
        (self.weight, self.share, self.place, self.isHidden, self.build, self.copies) = (weight, share, place, isHidden, build, copies)
    }

    /// Something in it is still to be weighed.
    public var isWaiting: Bool { !weight.isDone }
    /// Deleting it would give back less than half of what it takes.
    public var isLittle: Bool { weight.isDone && weight.isFreeKnown && weight.bytes > 0 && weight.free * 2 < weight.bytes }
    /// Nothing is known about it, and nothing will be.
    public var isUnread: Bool { weight.isDone && weight.bytes == 0 && weight.unread > 0 }
    public var size: String { isUnread ? "Not read" : isWaiting && weight.bytes == 0 ? "\u{2026}" : SpaceWords.size(weight.bytes) }
}

public enum SpaceWords {
    /// Short enough to compare at a glance: "177 GB", "7.9 GB", "610 MB", "4 KB".
    public static func size(_ bytes: Int64) -> String {
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits)).grouping(.never)) }
        var (value, units) = (Double(max(bytes, 0)) / 1000, ["KB", "MB", "GB", "TB"][...])
        // 999.6 MB is 1.0 GB, and not 1000 MB.
        while value.rounded() >= 1000, units.count > 1 {
            value /= 1000
            units.removeFirst()
        }
        let unit = units.first ?? "TB", isLarge = unit == "GB" || unit == "TB"
        if unit == "KB", bytes > 0 { value = max(value, 1) }
        return "\(number(value, isLarge && (value * 10).rounded() < 100 ? 1 : 0)) \(unit)"
    }

    static func count(_ number: Int, _ one: String, _ many: String) -> String { number == 1 ? "1 \(one)" : "\(number.formatted()) \(many)" }

    /// What of it is not on this Mac.
    static func cloud(_ path: String, home: String) -> String {
        let place = path + "/", drive = home + "/Library/Mobile Documents/"
        let isApples = ([drive] + ["Desktop", "Documents"].map { home + "/" + $0 + "/" }).contains(where: place.hasPrefix)
        return isApples ? "in iCloud" : "in the cloud"
    }
}

/// The list and what is said below it.
extension LauncherList {
    public struct Foot: Equatable, Sendable {
        public var strong: String
        public var rest: String

        public init(_ strong: String, _ rest: String) { (self.strong, self.rest) = (strong, rest) }
    }
}

/// What there is to know while a list is made.
public struct SpaceState: Sendable {
    /// Nothing more is to come.
    public var isDone: Bool
    /// "170 GB free on this Mac".
    public var free: String?
    /// The order the list has, which the person already uses.
    public var order: [String]?

    public init(isDone: Bool, free: String? = nil, order: [String]? = nil) { (self.isDone, self.free, self.order) = (isDone, free, order) }
}

extension ListBuilder {
    /// What is directly in a folder, hidden items too, the largest first.
    public func space(in contents: FolderContents, _ level: SpaceWeigher.Level?, _ state: SpaceState, reveal: String? = nil) -> LauncherList {
        var unknown = SpaceWeigher.Weight()
        (unknown.isDone, unknown.isFreeKnown) = (state.isDone, state.isDone)
        let largest = max(level?.items.values.map(\.bytes).max() ?? 0, 1)
        let base = contents.path == "/" ? "" : contents.path
        let rows = contents.items.map { item in
            let weight = level?.items[item.name] ?? unknown
            return LauncherRow(path: base + "/" + item.name, name: item.name, isFolder: item.isFolder, space: SpaceFacts(weight, share: Double(weight.bytes) / Double(largest), isHidden: item.isHidden))
        }
        var list = space(.here, rows, in: contents.path, level?.total, state)
        list.initial = rows.isEmpty ? LauncherList.folderItself : reveal.flatMap { reveal in list.rows.firstIndex { $0.path == reveal } } ?? 0
        list.foot = LauncherList.Foot(SpaceWords.size(level?.total.bytes ?? 0), "in all" + (state.free.map { ", " + $0 } ?? ""))
        return list
    }

    /// The largest files anywhere below.
    public func space(_ largest: SpaceWeigher.Largest?, in folder: String, _ total: SpaceWeigher.Weight?, _ state: SpaceState) -> LauncherList {
        let rows = (largest?.files ?? []).map { file in
            LauncherRow(path: file.path, name: (file.path as NSString).lastPathComponent, isFolder: false, space: SpaceFacts(file.weight, place: place(of: file.path, in: folder), copies: file.copies))
        }
        var list = space(.files, rows, in: folder, total, state)
        let over = "over \(SpaceWords.size(largest?.over ?? 1_000_000))"
        if rows.isEmpty { list.note = state.isDone ? "No files \(over) in here" + (list.note.map { ". " + $0 } ?? "") : "None found so far" }
        list.foot = LauncherList.Foot(rows.isEmpty ? "No files \(over)" : SpaceWords.count(largest?.count ?? 0, "file", "files") + " " + over, state.free ?? "")
        return list
    }

    /// What builds and installs left behind anywhere below.
    public func space(_ builds: [BuildFolder], in folder: String, _ total: SpaceWeigher.Weight?, _ state: SpaceState) -> LauncherList {
        let rows = builds.map { one in
            LauncherRow(
                path: one.path, name: (one.path as NSString).lastPathComponent, isFolder: true,
                space: SpaceFacts(one.weight, place: place(of: one.path, in: folder), build: .init(madeBy: one.madeBy, reason: one.reason, projectChanged: one.projectChanged)))
        }
        var list = space(.builds, rows, in: folder, total, state)
        if rows.isEmpty { list.note = state.isDone ? "No build folders in here" + (list.note.map { ". " + $0 } ?? "") : "None found so far" }
        list.foot = LauncherList.Foot(rows.isEmpty ? "No build folders" : "\(SpaceWords.size(builds.reduce(0) { $0 + $1.weight.bytes })) in \(SpaceWords.count(rows.count, "folder", "folders"))", state.free ?? "")
        return list
    }

    private func space(_ view: SpaceView, _ rows: [LauncherRow], in folder: String, _ total: SpaceWeigher.Weight?, _ state: SpaceState) -> LauncherList {
        var list = LauncherList()
        var unknown = SpaceWeigher.Weight()
        (unknown.isDone, unknown.isFreeKnown) = (state.isDone, state.isDone)
        list.view = view
        list.this = LauncherRow(kind: .thisFolder, path: folder, name: title(folder), isFolder: true, space: SpaceFacts(total ?? unknown))
        // Those of the same size stay in the order they came in, which is by name.
        var sorted = rows.enumerated().sorted { ($1.element.space?.weight.bytes ?? 0, $0.offset) < ($0.element.space?.weight.bytes ?? 0, $1.offset) }.map(\.element)
        if let order = state.order {
            let places = Dictionary(order.enumerated().map { ($1, $0) }) { first, _ in first }
            sorted = sorted.enumerated().sorted { (places[$0.element.path] ?? .max, $0.offset) < (places[$1.element.path] ?? .max, $1.offset) }.map(\.element)
        }
        if !sorted.isEmpty { list.sections = [LauncherList.Section("", sorted, counted: false)] } else { list.initial = LauncherList.folderItself }
        if state.isDone, let unread = total?.unread, unread > 0 { list.note = SpaceWords.count(unread, "folder", "folders") + " could not be read" }
        return list
    }

    /// The way from the folder shown to the one something is in.
    private func place(of path: String, in folder: String) -> String {
        let parent = PathForms.parent(path) ?? "/", base = folder == "/" ? "/" : folder + "/"
        return parent.hasPrefix(base) && parent != "/" ? String(parent.dropFirst(base.count)) : title(folder)
    }
}

/// What is said about one of them, or several, beside the list.
public struct SpaceSheet: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var name: String
        public var size: String
        /// Of all of it, for the strip.
        public var share: Double
        /// What is left after the largest.
        public var isRest = false
        public var isFolder = true
        public var path = ""
    }

    public struct Fact: Equatable, Sendable {
        public var label: String
        public var value: String
    }

    public var size: String
    public var line: String
    /// Less comes free than one would think.
    public var isCaution = false
    /// What it is made of, or the marked ones.
    public var parts: [Part] = []
    public var isSeveral = false
    public var heading = "Details"
    public var facts: [Fact] = []
    /// It has nothing in it to show, so its icon is.
    public var showsIcon = false

    private static let notSure = "Not sure, look inside first"

    /// `whole` is the folder shown, `parts` the largest things in this one.
    public init(_ row: LauncherRow, in whole: LauncherRow?, _ view: SpaceView, parts inside: [SpaceWeigher.Part], isGroup: Bool, changed: Date?, home: String) {
        let facts = row.space ?? SpaceFacts(.init()), weight = facts.weight
        size = facts.size
        let all = whole?.space?.weight.bytes ?? 0, isWhole = whole?.path == row.path
        if facts.isWaiting {
            line = Self.soFar
        } else if facts.isUnread {
            line = "macOS does not let Pathbar read it"
        } else if !weight.isFreeKnown, isGroup {
            // Which copies are elsewhere too is only known when everything was seen.
            line = facts.build != nil ? "what comes free is known at the end" : "of \(SpaceWords.size(all)) so far in \(whole?.name ?? "")"
        } else if weight.isInCloud {
            let place = SpaceWords.cloud(row.path, home: home)
            line = weight.cloud > 0 ? "on this Mac, and \(SpaceWords.size(weight.cloud)) \(place)" : "on this Mac, the rest is \(place)"
        } else if facts.isLittle {
            (line, isCaution) = ("but deleting it frees \(weight.free == 0 ? "nothing" : "only " + SpaceWords.size(weight.free))", true)
        } else if facts.build != nil {
            line = "\(Double(weight.free) >= Double(weight.bytes) * 0.97 ? "all of it" : SpaceWords.size(weight.free)) comes free by deleting it"
        } else if let place = facts.place {
            line = "in \(place)"
        } else if isWhole {
            line = "in all"
        } else {
            line = all > 0 && weight.bytes * 1000 < all ? "next to nothing" : "of \(SpaceWords.size(all)) in \(whole?.name ?? "")"
        }
        if weight.bytes > 0, !facts.isWaiting {
            parts = inside.map { Part(name: $0.name, size: SpaceWords.size($0.bytes), share: Double($0.bytes) / Double(weight.bytes), isFolder: $0.isFolder, path: row.path + "/" + $0.name) }
            let rest = weight.bytes - inside.reduce(0) { $0 + $1.bytes }
            if !parts.isEmpty, rest * 50 > weight.bytes { parts.append(Part(name: "Everything else", size: SpaceWords.size(rest), share: Double(rest) / Double(weight.bytes), isRest: true)) }
        }
        showsIcon = parts.isEmpty && !facts.isWaiting
        func add(_ label: String, _ value: String?) { if let value { self.facts.append(Fact(label: label, value: value)) } }
        if let build = facts.build {
            if let madeBy = build.madeBy { add("Made again by", madeBy) } else {
                add("Why it is here", build.reason)
                add("Made again", Self.notSure)
            }
        }
        if isGroup { add("Files", facts.isWaiting || facts.isUnread ? nil : weight.files.formatted()) } else {
            add("Name", row.name)
            add("Where", PathForms.display(PathForms.parent(row.path) ?? "/", home: home))
        }
        if isGroup, !facts.isWaiting, weight.looks - weight.bytes > max(weight.bytes / 20, 1_000_000) { add("In Finder", SpaceWords.size(weight.looks) + ", copies counted in full") }
        if weight.isDone, weight.isFreeKnown {
            if weight.isShared { add("Shared with", isGroup ? "Copies outside this folder" : facts.copies > 1 ? SpaceWords.count(facts.copies - 1, "copy", "copies") + " of it in \(whole?.name ?? "")" : "Copies of it elsewhere") }
            if weight.held > max(weight.bytes / 100, 1_000_000) { add("Kept for now", "\(SpaceWords.size(weight.held)) by a Time Machine snapshot") }
            if weight.unread > 0 { add("Not read", SpaceWords.count(weight.unread, "folder", "folders")) }
        }
        add(facts.build == nil ? "Changed" : "Project changed", (facts.build == nil ? changed : facts.build?.projectChanged).map { DateGroups.sentence($0) })
        if !isGroup, weight.isDone, weight.isFreeKnown { add("Comes free", SpaceWords.size(weight.free)) }
    }

    /// The marked ones together. Nil when there is one of which it is not known.
    public init?(_ rows: [LauncherRow], free: Int64? = nil) {
        guard rows.count > 1, let foot = Self.marked(rows, free: free) else { return nil }
        size = foot.strong
        let kind = rows.allSatisfy(\.isFolder) ? "folders" : rows.contains(where: \.isFolder) ? "items" : "files"
        line = foot.rest == Self.soFar ? foot.rest : "would come free by deleting these \(rows.count.formatted()) \(kind)"
        isSeveral = true
        func project(_ row: LauncherRow) -> String? { row.space?.place?.split(separator: "/").first.map(String.init) }
        parts = rows.map { row in Part(name: (project(row).map { $0 + "/" } ?? "") + row.name, size: row.space?.size ?? "", share: 0, isFolder: row.isFolder, path: row.path) }
        guard rows.allSatisfy({ $0.space?.build != nil }) else { return }
        heading = "Made again by"
        facts = rows.map { Fact(label: project($0) ?? $0.name, value: $0.space?.build?.madeBy ?? Self.notSure) }
    }

    private static let soFar = "so far, still weighing"

    /// What would come free with all of them. `free` is that when it was asked, since copies among them only come free together.
    public static func marked(_ rows: [LauncherRow], free: Int64? = nil) -> LauncherList.Foot? {
        guard rows.count > 1, rows.allSatisfy({ $0.space != nil }) else { return nil }
        // What is inside another marked one goes with it.
        let paths = Set(FileWork.outermost(rows.map(\.path)))
        let isKnown = rows.allSatisfy { $0.space?.weight.isDone == true && $0.space?.weight.isFreeKnown == true }
        let sum = isKnown ? free : nil
        return .init(SpaceWords.size(sum ?? rows.filter { paths.contains($0.path) }.reduce(0) { $0 + ($1.space?.weight.free ?? 0) }), isKnown ? "would come free" : soFar)
    }
}
