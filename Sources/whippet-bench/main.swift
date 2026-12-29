import Darwin
import FileIndex
import Foundation
import Inside
import WhippetCore
import Synchronization

// Times the index on this Mac. Prints counts and times, never the names it finds.
// Leaves out ~/Library unless --cloud is given, so it does not ask to read other apps' data.

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Set(CommandLine.arguments.dropFirst())
let home = NSHomeDirectory()
let rules = IndexRules(home: home, cloud: arguments.contains("--cloud"))
let clock = ContinuousClock()

func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
}

/// What Activity Monitor calls memory.
func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
}

func line(_ title: String, _ value: String) { print(title.padding(toLength: 34, withPad: " ", startingAt: 0) + value) }

// `whippet-bench --size <folder>` only times the size of one folder.
// What projects can run, only read: `--scripts folder...`, and `--words` for what each of them says.
if let at = CommandLine.arguments.firstIndex(of: "--scripts") {
    let finder = ScriptFinder(home: home, rules: rules, git: GitReader.find(), hasAccess: true)
    for folder in CommandLine.arguments[(at + 1)...] where !folder.hasPrefix("--") {
        var start = clock.now
        let near = finder.find(in: folder, isWhole: false), first = clock.now - start
        start = clock.now
        let all = finder.find(in: folder, isWhole: true)
        line((folder as NSString).lastPathComponent, String(format: "%4d near in %4.0f ms, %4d in %4.0f ms", near.scripts.count, milliseconds(first), all.scripts.count, milliseconds(clock.now - start)))
        if !arguments.contains("--words") { continue }
        for script in all.scripts {
            print("  \(script.place) | \(script.command()) | \(script.about)\(script.warning.map { " | WARNS " + $0 } ?? "")\(script.asks().map { " | ASKS " + $0 } ?? "")\(script.needsWords ? " | NEEDS WORDS" : "")")
            for way in script.ways { print("      \(way.line) | \(way.note)") }
        }
    }
    exit(0)
}
if let at = CommandLine.arguments.firstIndex(of: "--size"), CommandLine.arguments.indices.contains(at + 1) {
    let start = clock.now
    let total = FolderSize.count(CommandLine.arguments[at + 1], progress: { _ in }, isCancelled: { false })!
    line("Folder size", "\(total.bytes / 1024) kB, \(total.files) files, \(total.unread) unread, \(Int(milliseconds(clock.now - start))) ms")
    exit(0)
}

// `whippet-bench --space <folder>` weighs it as the launcher does, and says how long each question takes after that.
if let at = CommandLine.arguments.firstIndex(of: "--space"), CommandLine.arguments.indices.contains(at + 1) {
    let folder = CommandLine.arguments[at + 1], weigher = SpaceWeigher(folder), told = Mutex((0, Duration.zero)), start = clock.now
    weigher.weigh {
        let before = clock.now
        _ = weigher.level(of: folder)
        told.withLock { $0 = ($0.0 + 1, max($0.1, clock.now - before)) }
    }
    let took = milliseconds(clock.now - start), total = weigher.weight(of: folder)!
    line("Weighed", "\(Int(took)) ms, \(total.files) files, \(total.unread) unread, memory \(Int(footprint())) MB")
    line("Real, comes free, copies in full", "\(total.bytes / 1_000_000) MB, \(total.free / 1_000_000) MB, \(total.looks / 1_000_000) MB, cloud \(total.cloud / 1_000_000) MB, snapshots \(total.held / 1_000_000) MB")
    func time(_ title: String, _ work: () -> String) {
        let before = clock.now, answer = work()
        line(title, String(format: "%.1f ms, ", milliseconds(clock.now - before)) + answer)
    }
    line("Asked on the way", told.withLock { "\($0.0) times, slowest \(Int(milliseconds($0.1))) ms" })
    time("In here") { "\(weigher.level(of: folder)!.items.count) items" }
    time("Largest files") { weigher.largest(in: folder).map { "\($0.count) over \($0.over / 1_000_000) MB" }! }
    time("Build folders") { weigher.buildFolders(in: folder).map { all in "\(all.count), \(all.filter { $0.madeBy != nil }.count) known how, \(all.reduce(0) { $0 + $1.weight.bytes } / 1_000_000) MB" }! }
    time("Left to Git") { "\(weigher.unsureOfGit().count)" }
    time("Asked Git") {
        let left = GitReader.find().map { $0.leftOut(weigher.unsureOfGit(), home: home) } ?? []
        weigher.leftOut(left)
        return "\(left.count) left out"
    }
    time("Build folders then") { weigher.buildFolders(in: folder).map { all in "\(all.count), \(all.filter { $0.madeBy != nil }.count) known how, \(all.reduce(0) { $0 + $1.weight.bytes } / 1_000_000) MB" }! }
    time("What it is made of") { "\(weigher.parts(of: folder, 5).count) parts" }
    time("Read again") {
        weigher.refresh([folder])
        return weigher.weight(of: folder) == total ? "the same" : "changed since"
    }
    exit(0)
}

/// Typed letter by letter, as a person would.
let texts = [
    "projects", "readme", "package.json", "invoice", "design", "screenshot", "index.html", "main.swift", "cv 2026", "contract", "notes",
    "report", "photo", "logo", "app icon", "config", "todo", "thesis", "slides", "budget", "client", "website", "portfolio", "letter",
    "docker", "schema", "test", "projects design", "docs readme", "src index", "video", "music", "backup", "archive", "x", "proejct", "qzxv",
    ".env", ".gitignore", "a b c",
]

func report(_ title: String, _ times: [Double]) {
    let sorted = times.sorted()
    func at(_ share: Double) -> String { String(format: "%.1f", sorted[min(Int(Double(sorted.count) * share), sorted.count - 1)]) }
    line(title, "half under \(at(0.5)) ms, 95% under \(at(0.95)) ms, worst \(at(1)) ms (\(sorted.count) key presses)")
}

let store = FileManager.default.temporaryDirectory.appending(path: "whippet-bench-\(getpid())")
defer { try? FileManager.default.removeItem(at: store) }
let file = store.appending(path: "names.bin")

func search(_ index: FileIndex) {
    for (title, folder) in [("Typing, start screen", nil), ("Typing, inside a folder", home + "/Personal/Projects")] as [(String, String?)] {
        var times: [Double] = []
        var byText: [String: Double] = [:]
        for round in 0..<2 {
            for text in texts {
                for length in 1...text.count {
                    let typed = String(text.prefix(length))
                    let time = milliseconds(clock.measure { _ = index.search(Query(typed), in: folder) })
                    if round > 0 {
                        times.append(time)
                        byText[typed] = min(byText[typed] ?? .infinity, time)
                    }
                    // A fast typist still leaves the cores idle between presses.
                    usleep(4000)
                }
            }
        }
        report(title, times)
        // The better of two tries, so a passing hiccup does not name the wrong text.
        let slow = byText.sorted { $0.value > $1.value }.prefix(6).map { "\"\($0.key)\" " + String(format: "%.1f", $0.value) }
        line("  slowest texts", slow.joined(separator: ", "))
    }
}

/// Filters ask the disk for dates, which the names alone do not need.
func filters(_ index: FileIndex) {
    let week = Date.now.addingTimeInterval(-7 * 86_400)
    let cases: [(String, String, SearchFilter)] = [
        (".png", "", SearchFilter(endings: ["png"])), ("sun .png", "sun", SearchFilter(endings: ["png"])), (".js", "", SearchFilter(endings: ["js"])),
        ("e week", "e", SearchFilter(since: week)), ("report week", "report", SearchFilter(since: week)), ("folder e", "e", SearchFilter(isFolder: true)),
        ("today, nothing typed", "", SearchFilter(since: Calendar.current.startOfDay(for: .now))), ("folder, nothing typed", "", SearchFilter(isFolder: true)),
        ("image a", "a", SearchFilter(isImage: true)),
    ]
    for (title, words, filter) in cases {
        let times = (0..<9).map { _ in
            usleep(20_000)
            return milliseconds(clock.measure { _ = index.search(Query(words), filter: filter) })
        }.sorted()
        line("Filter \"\(title)\"", String(format: "%.1f ms, slowest %.1f", times[4], times[8]))
    }
}

/// When nothing is found, the same keys on another keyboard and fewer words are searched too, all for one key press.
func misses(_ index: FileIndex) {
    for texts in [["qzxvk", "ضئءرن"], ["invoice qzxvk", "هىرخهؤث ضئءرن", "invoice", "qzxvk"], ["rent march qzxvk", "قثىف ةشقؤا ضئءرن", "rent march", "rent qzxvk", "march qzxvk", "qzxvk", "march"]] {
        let times = (0..<15).map { _ in
            usleep(20_000)
            return milliseconds(clock.measure { for text in texts { _ = index.search(Query(text)) } })
        }.sorted()
        line("Nothing for \"\(texts[0])\"", String(format: "%.1f ms, slowest %.1f, %d searches", times[7], times[14], texts.count))
    }
}

let index = FileIndex()
func readAndSave() {
    var snapshot: Snapshot?
    let read = clock.measure { snapshot = Crawl(rules: rules).run() }
    guard let snapshot else {
        print("Could not read \(home)")
        exit(1)
    }
    line("Files and folders", "\(snapshot.count), \(snapshot.nameCount) different names")
    line("First read", String(format: "%.1f s", milliseconds(read) / 1000))
    line("Memory right after", String(format: "%.0f MB", footprint()))
    let wrote = clock.measure { try! snapshot.write(to: file) }
    line("Saving", String(format: "%.0f ms, %.0f MB on disk", milliseconds(wrote), Double(snapshot.fileSize) / 1_048_576))
}
readAndSave()
let opened = clock.measure { index.replace(with: Snapshot.open(file, rules: rules)) }
line("Opening the saved index", String(format: "%.1f ms", milliseconds(opened)))
line("First search after opening", String(format: "%.1f ms", milliseconds(clock.measure { _ = index.search(Query("projects")) })))
/// How long it takes to look at every project, as the word `git` does.
func projects(_ index: FileIndex) {
    guard let reader = GitReader.find() else { return print("no git") }
    let clock = ContinuousClock()
    var roots: [String] = []
    for _ in 1...3 { print("finding projects", clock.measure { roots = index.folders(holding: ".git") }, "found", roots.count) }
    for round in 1...3 {
        let work = OperationQueue()
        work.maxConcurrentOperationCount = 4
        let counts = Mutex((read: 0, unfinished: 0, slowest: Duration.zero))
        let all = clock.measure {
            for root in roots {
                work.addOperation {
                    var project: GitProject?
                    let time = ContinuousClock().measure { project = reader.state(of: root).map(reader.project) }
                    counts.withLock { $0 = ($0.read + (project == nil ? 0 : 1), $0.unfinished + (project?.isUnfinished == true ? 1 : 0), max($0.slowest, time)) }
                }
            }
            work.waitUntilAllOperationsAreFinished()
        }
        print("round", round, "all", all, counts.withLock { "read \($0.read), unfinished \($0.unfinished), slowest \($0.slowest)" })
    }
}

/// Puts a part of the text and code files in an index of what they say, and times searching it. Prints counts and times only.
func insides(_ index: FileIndex, words: [String]) {
    let place = FileManager.default.temporaryDirectory.appending(path: "whippet-bench-inside.index")
    InsideStore.remove(place)
    defer { InsideStore.remove(place) }
    guard let store = InsideStore(file: place) else { return print("no store") }
    var files: [IndexedFile] = []
    line("Listing files to read", String(format: "%.0f ms", milliseconds(clock.measure { files = index.files(endingIn: InsideKind.textEndings) { InsideRules.isOthers($0, home: home) } })))
    let share = CommandLine.arguments.contains("whole") ? 1 : 8
    let chosen = files.enumerated().filter { $0.offset % share == 0 }.map(\.element)
    let start = clock.now
    var (count, letters) = (0, 0)
    for batch in stride(from: 0, to: chosen.count, by: 200).map({ Array(chosen[$0..<min($0 + 200, chosen.count)]) }) {
        let entries = Mutex<[InsideStore.Entry]>([])
        DispatchQueue.concurrentPerform(iterations: batch.count) { index in
            let file = batch[index]
            guard let text = FileText.read(file.path) else { return }
            entries.withLock { $0.append(.init(path: file.path, changed: file.changed, kind: InsideKind(file.path) ?? .code, text: text)) }
        }
        let all = entries.withLock { $0 }
        (count, letters) = (count + all.count, letters + all.reduce(0) { $0 + $1.text.utf8.count })
        store.put(all)
        if start.duration(to: .now) > .seconds(420) { break }
    }
    line("Read one in \(share) of \(files.count)", "\(count) files, \(letters / 1_000_000) MB in " + String(format: "%.1f s", milliseconds(start.duration(to: .now)) / 1000))
    line("Tidying", String(format: "%.1f s", milliseconds(clock.measure { store.tidy() }) / 1000))
    line("On disk", String(format: "%.0f MB", Double(store.size) / 1_048_576))
    time(words, store)
}

/// Reads everything as the app does the first time, into an index that is thrown away. Prints counts and times only.
func erase(_ keeper: InsideKeeper) {
    let done = DispatchSemaphore(value: 0)
    keeper.erase { done.signal() }
    done.wait()
}

func keeper(_ index: FileIndex) {
    let place = FileManager.default.temporaryDirectory.appending(path: "whippet-bench-inside.index")
    InsideStore.remove(place)
    let saved = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
    let status = Mutex(InsideStatus.off)
    let keeper = InsideKeeper(file: place, rules: InsideRules(home: home, screenshots: saved.map { NSString(string: $0).expandingTildeInPath } ?? home + "/Desktop"), report: { new in status.withLock { $0 = new } })
    keeper.start()
    keeper.follow(.all, of: index)
    let start = clock.now
    var last = -1
    while start.duration(to: .now) < .seconds(1500) {
        usleep(500_000)
        switch status.withLock({ $0 }) {
        case .reading(let percent) where percent / 10 != last / 10 || last < 0:
            last = percent
            line("\(percent) %", String(format: "%.0f s, %.0f MB on disk, %.0f MB of memory", milliseconds(start.duration(to: .now)) / 1000, Double(keeper.store?.size ?? 0) / 1_048_576, footprint()))
        case .ready(let count):
            line("Ready", String(format: "%.0f s, %d files, %.0f MB on disk, %.0f MB of memory", milliseconds(start.duration(to: .now)) / 1000, count, Double(keeper.store?.size ?? 0) / 1_048_576, footprint()))
            let kinds = keeper.store.map { store in Dictionary(grouping: store.all().keys) { ($0 as NSString).pathExtension.lowercased() }.mapValues(\.count).sorted { $0.value > $1.value }.prefix(12) }
            line("Kinds", kinds.map { $0.map { "\($0.key) \($0.value)" }.joined(separator: ", ") } ?? "")
            if let store = keeper.store { time(["the", "import", "invoice", "late fee", "sparks(at", "facture", "function return", "zqxwv", "deadline friday", "useState", "résumé", "contract", "error"], store) }
            erase(keeper)
            return
        default: break
        }
    }
    erase(keeper)
}

func time(_ words: [String], _ store: InsideStore) {
    for word in words {
        guard let query = InsideQuery(word) else { continue }
        var found: InsideFound?
        let times = (0..<7).map { _ in milliseconds(clock.measure { found = InsideSearch.everywhere(query, in: store, limit: 25, patience: .milliseconds(80)) }) }
        line("\"\(word)\"", String(format: "first %.0f ms, then %.0f ms; %d shown, %d possible", times[0], times.sorted()[3], found?.hits.count ?? 0, found?.possible ?? 0))
    }
}

if CommandLine.arguments.contains("keeper") {
    keeper(index)
    exit(0)
}
if CommandLine.arguments.contains("insides") {
    insides(index, words: ["the", "import", "invoice", "late fee", "sparks(at", "facture", "function return", "zqxwv", "deadline friday", "useState", "résumé"])
    exit(0)
}
if CommandLine.arguments.contains("projects") {
    projects(index)
    exit(0)
}
filters(index)
misses(index)
if CommandLine.arguments.contains("filters") { exit(0) }
search(index)
line("Memory at the end", String(format: "%.0f MB", footprint()))

/// Processor time this process has used, in seconds.
func processorTime() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1e6 }
    return seconds(usage.ru_utime) + seconds(usage.ru_stime)
}

// What following changes costs while nobody searches. Other programs keep writing files, as they do all day.
let keeper = IndexKeeper(rules: rules, file: file)
let started = clock.now
keeper.start()
while keeper.index.count == 0 { usleep(500) }
line("Launch to searchable", String(format: "%.0f ms", milliseconds(clock.now - started)))
sleep(3)
let used = processorTime()
sleep(20)
line("Following changes for 20 s", String(format: "%.2f%% of one core", (processorTime() - used) / 20 * 100))
keeper.stop()
