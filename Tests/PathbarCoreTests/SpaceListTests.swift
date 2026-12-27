@testable import FileIndex
import Foundation
import Testing

@testable import PathbarCore

struct SpaceListTests {
    private typealias Weight = SpaceWeigher.Weight
    private let builder = ListBuilder(home: "/Users/me", rules: IndexRules(home: "/Users/me"))
    private func folder(_ names: String...) -> FolderContents {
        FolderContents(path: "/Users/me/Projects", items: names.map { FolderContents.Item(name: $0, isFolder: !$0.contains("md")) })
    }

    @Test(arguments: [
        (0, "0 KB"), (1, "1 KB"), (4096, "4 KB"), (999_400, "999 KB"), (999_600, "1 MB"), (21_000_000, "21 MB"), (999_700_000, "1.0 GB"), (7_940_000_000, "7.9 GB"), (9_960_000_000, "10 GB"),
        (57_800_000_000, "58 GB"), (177_000_000_000, "177 GB"), (1_200_000_000_000, "1.2 TB"),
    ] as [(Int64, String)])
    func sizes(_ bytes: Int64, _ words: String) {
        #expect(SpaceWords.size(bytes).replacingOccurrences(of: ",", with: ".") == words)
    }

    @Test func theLargestFirst() {
        var total = Weight(bytes: 300)
        total.unread = 2
        let level = SpaceWeigher.Level(total: total, items: ["Aright": Weight(bytes: 40), "Embers": Weight(bytes: 200, free: 60), ".cache": Weight(bytes: 60), "Ideas.md": Weight(bytes: 0)])
        let contents = folder("Aright", "Embers", ".cache", "Ideas.md", "Zebra")
        let list = builder.space(in: contents, level, SpaceState(isDone: true, free: "170 GB free on this Mac"))
        #expect(list.rows.map(\.name) == ["Embers", ".cache", "Aright", "Zebra", "Ideas.md"])
        #expect(list.rows.map { $0.space?.isHidden } == [false, true, false, false, false] && list.rows[1].space?.share == 0.3)
        #expect(list.rows[0].space?.isLittle == true && list.rows[1].space?.isLittle == false && list.rows[3].space?.isLittle == false)
        #expect(list.view == .here && list.initial == 0 && list.note == "2 folders could not be read" && list.foot == .init("1 KB", "in all, 170 GB free on this Mac"))
        #expect(list.this?.space?.weight.bytes == 300)
        let back = builder.space(in: contents, level, SpaceState(isDone: true), reveal: "/Users/me/Projects/Aright")
        #expect(back.initial == 2)
    }

    /// What is not known yet says so, and an order that is in use does not change.
    @Test func whileWeighing() {
        var half = Weight(bytes: 500)
        half.isDone = false
        let level = SpaceWeigher.Level(total: half, items: ["b": Weight(bytes: 100), "c": half])
        let list = builder.space(in: folder("a", "b", "c", "new"), level, SpaceState(isDone: false, order: ["b", "a", "c"].map { "/Users/me/Projects/" + $0 }))
        #expect(list.rows.map(\.name) == ["b", "a", "c", "new"] && list.rows.map { $0.space?.isWaiting } == [false, true, true, true])
        #expect(list.rows[1].space?.size == "\u{2026}" && list.note == nil)
        #expect(builder.space(in: folder("a"), nil, SpaceState(isDone: false)).this?.space?.isWaiting == true)
    }

    @Test func filesAndBuildFolders() {
        let root = "/Users/me/Projects"
        let file = { (path: String, bytes: Int64) in SpaceWeigher.Largest.File(path: root + path, weight: Weight(bytes: bytes, files: 1)) }
        let largest = SpaceWeigher.Largest(files: [file("/Veil/Recordings/tour.mov", 3_000_000_000), file("/top.zip", 200_000_000)], count: 797, over: 100_000_000, isDone: true)
        let files = builder.space(largest, in: root, Weight(bytes: 9), SpaceState(isDone: true, free: "170 GB free on this Mac"))
        #expect(files.rows.map { $0.space?.place } == ["Veil/Recordings", "Projects"] && files.rows.allSatisfy(\.isTall))
        #expect(files.foot == .init("797 files over 100 MB", "170 GB free on this Mac"))
        let builds = [
            BuildFolder(path: root + "/Aright/build", weight: Weight(bytes: 7_300_000_000), project: root + "/Aright", madeBy: "Building Aright in Xcode", reason: "", projectChanged: nil),
            BuildFolder(path: root + "/a/b/.build", weight: Weight(bytes: 1_900_000_000), project: root + "/a/b", madeBy: nil, reason: "Not in Git", projectChanged: nil),
        ]
        let list = builder.space(builds, in: root, nil, SpaceState(isDone: true))
        #expect(list.rows.map(\.name) == ["build", ".build"] && list.rows.map { $0.space?.place } == ["Aright", "a/b"])
        #expect(list.foot?.strong.replacingOccurrences(of: ",", with: ".") == "9.2 GB in 2 folders")
        let none = builder.space([], in: root, nil, SpaceState(isDone: true))
        #expect(none.note == "No build folders in here" && none.initial == LauncherList.folderItself && none.rows.isEmpty)
        var unread = Weight(bytes: 0)
        unread.unread = 2
        #expect(builder.space([], in: root, unread, SpaceState(isDone: true)).note == "No build folders in here. 2 folders could not be read")
        #expect(builder.space(nil, in: root, nil, SpaceState(isDone: true)).note == "No files over 1 MB in here")
    }

    private func row(_ weight: Weight, _ build: SpaceFacts.Build? = nil, name: String = "Embers", place: String? = nil, isFolder: Bool = true) -> LauncherRow {
        LauncherRow(path: "/Users/me/Projects/" + (place.map { $0 + "/" } ?? "") + name, name: name, isFolder: isFolder, space: SpaceFacts(weight, place: place, build: build))
    }
    private var whole: LauncherRow { LauncherRow(kind: .thisFolder, path: "/Users/me/Projects", name: "Projects", isFolder: true, space: SpaceFacts(Weight(bytes: 177_000_000_000))) }
    private func sheet(_ row: LauncherRow, _ parts: [SpaceWeigher.Part] = [], isWeighing: Bool = false, isGroup: Bool = true) -> SpaceSheet {
        var row = row
        if isWeighing { row.space?.weight.isFreeKnown = false }
        return SpaceSheet(row, in: whole, .here, parts: parts, isGroup: isGroup, changed: nil, home: "/Users/me")
    }

    @Test func aboutOne() {
        let parts = [SpaceWeigher.Part(name: "build", bytes: 57_000_000_000, isFolder: true), .init(name: "Assets", bytes: 1_900_000_000, isFolder: true)]
        let one = sheet(row(Weight(bytes: 61_000_000_000, free: 59_000_000_000, looks: 278_000_000_000, files: 7)), parts)
        #expect(one.size == "61 GB" && one.line == "of 177 GB in Projects" && !one.isCaution && one.parts.map(\.name) == ["build", "Assets", "Everything else"])
        #expect(one.facts.first { $0.label == "In Finder" }?.value == "278 GB, copies counted in full")
        #expect(sheet(row(Weight(bytes: 4000)), isGroup: false).line == "next to nothing")
        let copies = sheet(row(Weight(bytes: 1_400_000_000, free: 4_000_000), .init(madeBy: "pnpm install", reason: "", projectChanged: nil)))
        #expect(copies.line == "but deleting it frees only 4 MB" && copies.isCaution)
        #expect(copies.facts.map(\.label).prefix(3) == ["Made again by", "Files", "Shared with"])
        let unsure = sheet(row(Weight(bytes: 58_000_000_000), .init(madeBy: nil, reason: "Not in Git", projectChanged: nil)))
        #expect(unsure.line == "all of it comes free by deleting it" && unsure.facts.prefix(2).map(\.value) == ["Not in Git", "Not sure, look inside first"])
    }

    @Test func copiesOfOneFile() {
        let one = SpaceWeigher.Largest.File(path: "/Users/me/Projects/a/x.js", weight: Weight(bytes: 629_000_000, free: 0), copies: 37)
        let list = builder.space(SpaceWeigher.Largest(files: [one], count: 1, over: 100_000_000, isDone: true), in: "/Users/me/Projects", nil, SpaceState(isDone: true))
        #expect(list.rows[0].space?.copies == 37)
        #expect(sheet(list.rows[0], isGroup: false).facts.contains(.init(label: "Shared with", value: "36 copies of it in Projects")))
    }

    @Test func whatIsKeptElsewhere() {
        var weight = Weight(bytes: 900_000_000)
        weight.cloud = 38_000_000_000
        let drive = LauncherRow(path: "/Users/me/Library/Mobile Documents", name: "Mobile Documents", isFolder: true, space: SpaceFacts(weight))
        #expect(sheet(drive).line == "on this Mac, and 38 GB in iCloud")
        #expect(sheet(row(weight)).line == "on this Mac, and 38 GB in the cloud")
        // A snapshot is not a copy.
        var held = Weight(bytes: 900_000_000, free: 0)
        held.held = 900_000_000
        #expect(sheet(row(held)).facts.map(\.label).contains("Kept for now") && !sheet(row(held)).facts.map(\.label).contains("Shared with"))
    }

    @Test func beforeItIsKnown() {
        var half = Weight(bytes: 24_000_000_000)
        half.isDone = false
        let parts = [SpaceWeigher.Part(name: "a", bytes: 20_000_000_000, isFolder: true)]
        let waiting = sheet(row(half), parts, isWeighing: true)
        #expect(waiting.line == "so far, still weighing" && waiting.parts.isEmpty && !waiting.showsIcon && waiting.facts.isEmpty)
        #expect(sheet(row(Weight(bytes: 12_000_000_000)), parts, isWeighing: true).line == "of 177 GB so far in Projects")
        var locked = Weight(bytes: 0)
        locked.unread = 1
        #expect(sheet(row(locked)).size == "Not read" && sheet(row(Weight(bytes: 5_000_000, free: 0))).line == "but deleting it frees nothing")
    }

    @Test func several() {
        let build = SpaceFacts.Build(madeBy: "npm install", reason: "", projectChanged: nil), unsure = SpaceFacts.Build(madeBy: nil, reason: "", projectChanged: nil)
        let rows = [row(Weight(bytes: 5_000_000_000, free: 4_000_000_000), build, name: "node_modules", place: "Fasma/site"), row(Weight(bytes: 4_000_000_000), unsure, name: "build", place: "Aright")]
        let both = SpaceSheet(rows)
        #expect(both?.line == "would come free by deleting these 2 folders" && both?.parts.map(\.name) == ["Fasma/node_modules", "Aright/build"])
        #expect(both?.size.first == "8" && both?.heading == "Made again by" && both?.facts.map(\.value) == ["npm install", "Not sure, look inside first"])
        // One in the other counts once.
        let inner = row(Weight(bytes: 1_000_000_000), name: "deep", place: "Aright/build")
        #expect(SpaceSheet.marked(rows + [inner])?.strong == both?.size)
        // Copies of each other come free together, which only the one who weighed them knows.
        #expect(SpaceSheet.marked(rows, free: 9_000_000_000)?.strong.first == "9")
        // Nothing is promised before all is known.
        var early = rows
        early[0].space?.weight.isFreeKnown = false
        #expect(SpaceSheet.marked(early, free: 9_000_000_000)?.rest == "so far, still weighing" && SpaceSheet(early)?.line == "so far, still weighing")
        #expect(SpaceSheet(rows + [LauncherRow(path: "/x", name: "x", isFolder: false)]) == nil)
    }

    @Test func offeredForFolders() {
        let actions = ItemAction.available(for: LauncherRow(path: "/a", name: "a", isFolder: true), commands: [], isPinned: false, canChange: true)
        #expect(actions.contains(.space) && !ItemAction.available(for: LauncherRow(path: "/a.txt", name: "a.txt", isFolder: false), commands: [], isPinned: false, canChange: true).contains(.space))
    }

    @Test func whatWasLearnedComesBack() {
        var usage = Usage(home: "/Users/me")
        usage.record("/Users/me/a/deep", isFolder: false, opened: true, typed: "deep")
        usage.setPinned(true, .init(path: "/Users/me/a", isFolder: true))
        usage.setPinned(true, .init(path: "/Users/me/b", isFolder: true))
        let before = usage
        let memories = ["/Users/me/a", "/Users/me/b"].map { usage.forget($0) }
        #expect(usage.recent().isEmpty && !usage.isPinned("/Users/me/a"))
        // The last first, or the pins would change places.
        for memory in memories.reversed() { usage.remember(memory) }
        #expect(usage == before)
    }
}
