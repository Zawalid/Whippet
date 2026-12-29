import Foundation

/// What the disk says about an item at once, without opening it.
public struct ItemFacts: Equatable, Sendable {
    public var size: Int64
    public var changed: Date
    public var created: Date
    public var isFolder: Bool
    /// Its contents are only in the cloud. Opening it would download it.
    public var isCloudOnly: Bool

    /// A link says what it leads to, or itself when that is gone.
    public static func read(_ path: String) -> ItemFacts? {
        var info = stat()
        guard stat(path, &info) == 0 || lstat(path, &info) == 0 else { return nil }
        return ItemFacts(
            size: Int64(info.st_size), changed: Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)),
            created: Date(timeIntervalSince1970: Double(info.st_birthtimespec.tv_sec)),
            isFolder: info.st_mode & S_IFMT == S_IFDIR, isCloudOnly: info.st_flags & UInt32(SF_DATALESS) != 0)
    }
}
