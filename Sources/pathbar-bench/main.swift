import Darwin
import FileIndex
import Foundation
import PathbarCore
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

// `pathbar-bench --size <folder>` only times the size of one folder.
if let at = CommandLine.arguments.firstIndex(of: "--size"), CommandLine.arguments.indices.contains(at + 1) {
    let start = clock.now
    let total = FolderSize.count(CommandLine.arguments[at + 1], progress: { _ in }, isCancelled: { false })!
    line("Folder size", "\(total.bytes / 1024) kB, \(total.files) files, \(total.unread) unread, \(Int(milliseconds(clock.now - start))) ms")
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

let store = FileManager.default.temporaryDirectory.appending(path: "pathbar-bench-\(getpid())")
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
