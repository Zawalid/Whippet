import Foundation
import WhippetCore

/// Keeps what is used in a small file on this Mac.
@MainActor
final class UsageStore {
    var value: Usage { didSet { isChanged = isChanged || value != oldValue } }
    private var isChanged = false
    private let queue = DispatchQueue(label: "com.zawalid.whippet.usage", qos: .utility)
    private let file: URL

    init(home: String, folder: URL) {
        file = folder.appending(path: "usage.json")
        value = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Usage.self, from: $0) } ?? Usage(home: home)
    }

    /// Writing happens away from the main thread; `now` waits for it, for quitting.
    func save(now: Bool = false) {
        if isChanged {
            isChanged = false
            let (value, file) = (value, file)
            queue.async {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(value).write(to: file, options: .atomic)
            }
        }
        if now { queue.sync {} }
    }
}
