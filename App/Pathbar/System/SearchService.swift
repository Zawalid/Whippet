import FileIndex
import Foundation

/// The one index of the app, and what it is doing.
@MainActor
@Observable
final class SearchService {
    private(set) var status = IndexStatus.reading(0)
    private(set) var isErased = false
    @ObservationIgnored private(set) var rules: IndexRules
    @ObservationIgnored private var keeper: IndexKeeper
    @ObservationIgnored private let file: URL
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

    init(rules: IndexRules, folder: URL) {
        self.rules = rules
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

    private func make() {
        isErased = false
        status = .reading(0)
        let id = UUID()
        current = id
        keeper = IndexKeeper(rules: rules, file: file) { [weak self] status in
            DispatchQueue.main.async {
                // A stopped keeper may still have something to say.
                guard let self, self.current == id, !self.isErased else { return }
                self.status = status
                self.changed()
            }
        }
        keeper.start()
    }

    @ObservationIgnored private var current = UUID()
}
