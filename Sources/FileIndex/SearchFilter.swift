import Foundation

/// What a search keeps, beside the words in the names.
public struct SearchFilter: Equatable, Sendable {
    /// In small letters, without the dot. Any of them will do.
    public var endings: [String]
    public var isFolder: Bool
    public var isImage: Bool
    /// Changed from then on, and before then.
    public var since: Date?
    public var before: Date?

    public init(endings: [String] = [], isFolder: Bool = false, isImage: Bool = false, since: Date? = nil, before: Date? = nil) {
        (self.endings, self.isFolder, self.isImage, self.since, self.before) = (endings, isFolder, isImage, since, before)
    }

    static let pictures = [
        "png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "avif", "tif", "tiff", "bmp", "svg", "psd", "ico", "icns", "raw", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf",
    ]

    private static let pictureEndings = Set(pictures)

    /// By the ending of its name.
    public static func isPicture(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return pictureEndings.contains(name[name.index(after: dot)...].lowercased())
    }

    func contains(_ date: Date) -> Bool { date >= since ?? .distantPast && date < before ?? .distantFuture }
}

/// A filter ready for millions of names. Plain pointers, like `Query`, and valid while this is.
final class NameFilter: @unchecked Sendable {
    let filter: SearchFilter
    /// Each with its dot. Every list must have one that fits.
    private let lists: [[Query]]
    /// The dates in seconds since 1970.
    private let (from, to): (UInt32, UInt32)
    private let raw: UnsafeMutableBufferPointer<UnsafeMutableBufferPointer<Query.Term>>

    init(_ filter: SearchFilter) {
        self.filter = filter
        func seconds(_ date: Date?, or other: UInt32) -> UInt32 { date.map { UInt32(clamping: Int64(min(max($0.timeIntervalSince1970, 0), 1e10))) } ?? other }
        (from, to) = (seconds(filter.since, or: 0), seconds(filter.before, or: .max))
        lists = [filter.endings, filter.isImage ? SearchFilter.pictures : []].filter { !$0.isEmpty }.map { $0.map { Query("." + $0) } }
        raw = .allocate(capacity: lists.count)
        for (index, list) in lists.enumerated() {
            let terms = UnsafeMutableBufferPointer<Query.Term>.allocate(capacity: list.count)
            for (place, query) in list.enumerated() { terms.initializeElement(at: place, to: query.raw.whole) }
            raw.initializeElement(at: index, to: terms)
        }
    }

    deinit {
        raw.forEach { $0.deallocate() }
        raw.deallocate()
    }

    /// Whether the end of a name fits. A file named only `.env` counts for that ending.
    @inline(__always)
    func fits(_ folded: UnsafeBufferPointer<UInt8>) -> Bool {
        for list in raw {
            var isIn = false
            for ending in list where ending.count <= folded.count && memcmp(folded.baseAddress! + folded.count - ending.count, ending.bytes, ending.count) == 0 {
                isIn = true
                break
            }
            if !isIn { return false }
        }
        return true
    }

    func fits(_ folded: [UInt8]) -> Bool { folded.withUnsafeBufferPointer(fits) }

    /// An ending is of a file, unless folders are asked for.
    @inline(__always)
    func fits(isFolder: Bool) -> Bool { filter.isFolder ? isFolder : !(isFolder && !raw.isEmpty) }

    /// To the second, so what is right at the edge stays for the disk to decide.
    @inline(__always)
    func fits(changed: UInt32) -> Bool { changed >= from && changed <= to }

    func isWhole(_ folded: [UInt8]) -> Bool { folded.withUnsafeBufferPointer { !$0.isEmpty && isWhole($0) } }

    /// With a dot in front, a name is only found when the ending is all of it.
    @inline(__always)
    func isWhole(_ folded: UnsafeBufferPointer<UInt8>) -> Bool {
        raw.contains { $0.contains { $0.count == folded.count && memcmp(folded.baseAddress!, $0.bytes, $0.count) == 0 } }
    }
}

/// When something last changed or came to where it is, whichever is later. Nil when it is gone.
func changedDate(_ path: String) -> Date? {
    var wanted = attrlist()
    wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    wanted.commonattr = attrgroup_t(truncatingIfNeeded: ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_ADDEDTIME)
    return withUnsafeTemporaryAllocation(byteCount: 64, alignment: 8) { buffer in
        guard getattrlist(path, &wanted, buffer.baseAddress!, buffer.count, UInt32(FSOPT_NOFOLLOW)) == 0 else { return nil }
        let returned = buffer.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
        var field = UnsafeRawPointer(buffer.baseAddress!) + 4 + MemoryLayout<attribute_set_t>.size
        return later(readDates(returned, &field))
    }
}

/// The two dates, in the order the disk gives them.
func readDates(_ returned: attribute_set_t, _ field: inout UnsafeRawPointer) -> (modified: Date?, added: Date?) {
    func next(_ attribute: Int32) -> Date? {
        guard returned.commonattr & attrgroup_t(attribute) != 0 else { return nil }
        let time = field.loadUnaligned(as: timespec.self)
        field += MemoryLayout<timespec>.size
        return time.tv_sec > 0 ? Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9) : nil
    }
    let modified = next(ATTR_CMN_MODTIME)
    return (modified, next(ATTR_CMN_ADDEDTIME))
}

func later(_ dates: (modified: Date?, added: Date?)) -> Date? {
    guard let modified = dates.modified, let added = dates.added else { return dates.modified ?? dates.added }
    return max(modified, added)
}
