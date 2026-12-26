import FileIndex
import Foundation

/// The one index of the app, and what it is doing.
@MainActor
@Observable
final class SearchService {
    var status = IndexStatus.reading(0)
    /// There is no list of names yet, not even an older one.
    var isFirstReading = false
    private(set) var isErased = false
    @ObservationIgnored private(set) var rules: IndexRules
    @ObservationIgnored private var keeper: IndexKeeper
    @ObservationIgnored private let file: URL
    /// Hears what changed on the disk.
    @ObservationIgnored private let follow: @Sendable (IndexChange, FileIndex) -> Void
    @ObservationIgnored var changed: () -> Void = {}

    /// In a few words, for the menu bar.
    var summary: String {
        if isErased { return "List of files deleted" }
        return switch status {
        case .reading(let count): "Reading, \(count.formatted()) names so far"
        case .ready(let count): "\(count.formatted()) names searched"
        case .failed: "Home folder cannot be read"
        }
    }

    var index: FileIndex { keeper.index }

    init(rules: IndexRules, folder: URL, follow: @escaping @Sendable (IndexChange, FileIndex) -> Void) {
        (self.rules, self.follow) = (rules, follow)
        file = folder.appending(path: "names.index")
        keeper = IndexKeeper(rules: rules, file: file)
        make()
    }

    /// Other rules mean another index, so everything is read again.
    func use(_ rules: IndexRules) {
        guard rules != self.rules else { return }
        keeper.stop()
        self.rules = rules
        make()
    }

    func rebuild() {
        if isErased { return make() }
        keeper.rebuild()
    }

    func erase() {
        keeper.erase()
        isErased = true
        status = .ready(0)
        changed()
    }

    func stop() { keeper.stop() }

    /// These were just renamed, moved, made or thrown away here.
    func changed(_ paths: [String]) { keeper.look(in: Set(paths.map { ($0 as NSString).deletingLastPathComponent })) }

    private func make() {
        isErased = false
        isFirstReading = false
        status = .reading(0)
        hasReported = false
        let id = UUID()
        current = id
        keeper = IndexKeeper(rules: rules, file: file, report: { [weak self] status in
            DispatchQueue.main.async {
                // A stopped keeper may still have something to say.
                guard let self, self.current == id, !self.isErased else { return }
                self.status = status
                // The first word is that it is ready, unless there was nothing to open.
                if case .reading = status { if !self.hasReported { self.isFirstReading = true } } else { self.isFirstReading = false }
                self.hasReported = true
                self.changed()
            }
        }, changes: follow)
        keeper.start()
    }

    @ObservationIgnored private var current = UUID()
    @ObservationIgnored private var hasReported = false
}
