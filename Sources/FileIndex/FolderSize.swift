import Foundation

/// How much room a folder takes on this Mac.
public enum FolderSize {
    public struct Total: Equatable, Sendable {
        /// Room really taken: copies that share it count once, and cloud files not on this Mac take nothing.
        public var bytes: Int64 = 0
        public var files = 0
        /// Folders that could not be read.
        public var unread = 0

        public init(bytes: Int64 = 0, files: Int = 0, unread: Int = 0) {
            (self.bytes, self.files, self.unread) = (bytes, files, unread)
        }
    }

    /// Links are not followed, and other disks inside the folder are left out. `progress` is called now and then, from
    /// any thread but never from two at once. Nil when stopped.
    public static func count(_ path: String, progress: @escaping @Sendable (Total) -> Void, isCancelled: @escaping @Sendable () -> Bool) -> Total? {
        let weigher = SpaceWeigher(path)
        let total: @Sendable () -> Total = { weigher.weight(of: path).map { Total(bytes: $0.bytes, files: $0.files, unread: $0.unread) } ?? Total() }
        return weigher.weigh({ progress(total()) }, isCancelled: isCancelled) ? total() : nil
    }
}
