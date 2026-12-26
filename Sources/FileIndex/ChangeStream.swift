import CoreServices
import Foundation

/// The system's report of which folders changed, including while the app was not running.
final class ChangeStream {
    struct Change: Sendable {
        var folder: String
        var flags: Int
        func has(_ flag: Int) -> Bool { flags & flag != 0 }
    }

    private final class Handler: Sendable {
        let handle: @Sendable ([Change], UInt64) -> Void
        init(_ handle: @escaping @Sendable ([Change], UInt64) -> Void) { self.handle = handle }
    }

    private let stream: FSEventStreamRef

    /// `handler` gets the changed folders and the id of the last one, on `queue`.
    init?(_ folders: [String], except: [String] = [], since: UInt64, queue: DispatchQueue, handler: @escaping @Sendable ([Change], UInt64) -> Void) {
        let retained = Unmanaged.passRetained(Handler(handler))
        var context = FSEventStreamContext(
            version: 0, info: retained.toOpaque(), retain: nil,
            release: { $0.map { Unmanaged<Handler>.fromOpaque($0).release() } }, copyDescription: nil)
        let created = FSEventStreamCreate(
            nil,
            { _, info, count, paths, flags, ids in
                guard let info, count > 0, let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] else { return }
                let changes = zip(paths, 0..<count).map { path, index in
                    Change(folder: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path, flags: Int(flags[index]))
                }
                Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue().handle(changes, (0..<count).map { ids[$0] }.max() ?? 0)
            },
            &context, folders as CFArray, since, 0.3,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot))
        guard let created else {
            retained.release()
            return nil
        }
        stream = created
        if !except.isEmpty { FSEventStreamSetExclusionPaths(stream, except as CFArray) }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
