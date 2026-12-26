import Foundation
import PathbarCore

/// Keeps what is used in a small file on this Mac.
@MainActor
final class UsageStore {
    var value: Usage { didSet { isChanged = isChanged || value != oldValue } }
    private var isChanged = false
    private let file: URL

    init(home: String, folder: URL) {
        file = folder.appending(path: "usage.json")
        value = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Usage.self, from: $0) } ?? Usage(home: home)
    }

    func save() {
        guard isChanged else { return }
        isChanged = false
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
