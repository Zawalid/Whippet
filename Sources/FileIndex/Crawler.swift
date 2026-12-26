import CoreServices
import Foundation

struct ItemFlags: OptionSet {
    let rawValue: UInt8
    static let folder = ItemFlags(rawValue: 1)
    static let package = ItemFlags(rawValue: 2)
    static let dot = ItemFlags(rawValue: 4)
    /// A folder whose contents were not read.
    static let closed = ItemFlags(rawValue: 8)

    /// Not a folder, a package or something hidden.
    var isPlainFile: Bool { isDisjoint(with: [.folder, .package, .dot]) }
}

/// What one folder holds.
struct Listing: Sendable {
    struct Item: Sendable {
        var start: UInt32
        var length: UInt16
        var flags: UInt8
        /// The listing of this folder, once queued.
        var child: UInt32
        /// The disk's own number for a folder, which stays with it when it is renamed.
        var fileID: UInt64 = 0
        /// When it changed or came here, in seconds since 1970. Zero when the disk does not say.
        var changed: UInt32 = 0
    }

    static let none = UInt32.max
    var names: [UInt8] = []
    var items: [Item] = []

    func name(_ item: Item) -> String {
        let start = Int(item.start)
        return String(decoding: names[start..<start + Int(item.length)], as: UTF8.self)
    }
}

/// For everything this process and the ones it starts read, unless a thread says otherwise.
public func neverDownload() { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) }

/// Whether reading may bring in cloud items that are not on this Mac yet. The rule belongs to the thread, and queues
/// change threads, so it is set around each piece of work and put back after it.
public func withDownloads<T>(allowed: Bool, _ work: () throws -> T) rethrows -> T {
    let before = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
    let wanted = allowed ? IOPOL_MATERIALIZE_DATALESS_FILES_ON : IOPOL_MATERIALIZE_DATALESS_FILES_OFF
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, wanted)
    defer { if before >= 0 { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, before) } }
    return try work()
}

/// Lists folders with `getattrlistbulk`, which returns hundreds of names and types in one call.
final class FolderReader {
    private static let size = 256 * 1024
    private let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 8)

    deinit { buffer.deallocate() }

    private static func bit(_ value: some BinaryInteger) -> attrgroup_t { attrgroup_t(truncatingIfNeeded: value) }

    /// Nil when the folder cannot be opened or read. Listing a cloud folder here must never download it.
    func read(_ path: String, rules: IndexRules) -> Listing? {
        withDownloads(allowed: false) { list(path, rules: rules) }
    }

    private func list(_ path: String, rules: IndexRules) -> Listing? {
        let descriptor = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = Self.bit(ATTR_CMN_RETURNED_ATTRS) | Self.bit(ATTR_CMN_NAME) | Self.bit(ATTR_CMN_ERROR) | Self.bit(ATTR_CMN_OBJTYPE)
            | Self.bit(ATTR_CMN_MODTIME) | Self.bit(ATTR_CMN_FILEID) | Self.bit(ATTR_CMN_ADDEDTIME)
        wanted.dirattr = Self.bit(ATTR_DIR_MOUNTSTATUS)
        var listing = Listing()
        let noFiles = rules.omitsFile(in: path)
        while true {
            let count = getattrlistbulk(descriptor, &wanted, buffer.baseAddress!, buffer.count, 0)
            if count < 0, errno == EINTR { continue }
            if count < 0 { return nil }
            if count == 0 { return listing }
            var record = UnsafeRawPointer(buffer.baseAddress!)
            for _ in 0..<count {
                append(record, folder: path, rules: rules, noFiles: noFiles, to: &listing)
                record += Int(record.loadUnaligned(as: UInt32.self))
            }
        }
    }

    private func append(_ record: UnsafeRawPointer, folder: String, rules: IndexRules, noFiles: Bool, to listing: inout Listing) {
        let returned = record.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
        var field = record + 4 + MemoryLayout<attribute_set_t>.size
        if returned.commonattr & Self.bit(ATTR_CMN_ERROR) != 0 { field += 4 }
        guard returned.commonattr & Self.bit(ATTR_CMN_NAME) != 0 else { return }
        let reference = field.loadUnaligned(as: attrreference_t.self)
        let name = UnsafeRawBufferPointer(start: field + Int(reference.attr_dataoffset), count: max(Int(reference.attr_length) - 1, 0))
        field += MemoryLayout<attrreference_t>.size
        guard !name.isEmpty, name.count <= Int(UInt16.max) else { return }
        var type: UInt32 = 0
        if returned.commonattr & Self.bit(ATTR_CMN_OBJTYPE) != 0 {
            type = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        func seconds(_ attribute: Int32) -> UInt32 {
            guard returned.commonattr & Self.bit(attribute) != 0 else { return 0 }
            defer { field += MemoryLayout<timespec>.size }
            return UInt32(clamping: field.loadUnaligned(as: timespec.self).tv_sec)
        }
        // In the order the disk gives them.
        let modified = seconds(ATTR_CMN_MODTIME)
        var fileID: UInt64 = 0
        if returned.commonattr & Self.bit(ATTR_CMN_FILEID) != 0 {
            fileID = field.loadUnaligned(as: UInt64.self)
            field += 8
        }
        let changed = max(modified, seconds(ATTR_CMN_ADDEDTIME))
        var flags: ItemFlags = name[0] == UInt8(ascii: ".") ? .dot : []
        if type == VDIR.rawValue {
            let text = String(decoding: name, as: UTF8.self)
            if rules.omitsFolder(text, in: folder) { return }
            var treatment = rules.treatment(of: text, in: folder)
            if treatment == .omit { return }
            // Another drive mounted here is not this one's to search.
            if returned.dirattr & Self.bit(ATTR_DIR_MOUNTSTATUS) != 0,
                field.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT | DIR_MNTSTATUS_TRIGGER) != 0 { treatment = .list }
            if IndexRules.isPackage(text) {
                flags.insert(.package)
            } else {
                flags.insert(.folder)
                if treatment == .list { flags.insert(.closed) }
            }
        } else if noFiles {
            return
        }
        listing.items.append(.init(start: UInt32(listing.names.count), length: UInt16(name.count), flags: flags.rawValue, child: Listing.none,
            fileID: flags.contains(.folder) ? fileID : 0, changed: changed))
        listing.names.append(contentsOf: name)
    }
}

/// Reads every name once. Shallow folders come first, so what is read so far is already useful.
public final class Crawl: @unchecked Sendable {
    private let rules: IndexRules
    private let condition = NSCondition()
    // All guarded by `condition`.
    private var waiting: [(id: UInt32, path: String)]
    private var next = 0
    private var listings: [Listing?] = [nil]
    private var busy = 0
    private var cancelled = false
    private var found = 0

    public init(rules: IndexRules) {
        self.rules = rules
        waiting = [(0, rules.home)]
    }

    public var count: Int { condition.withLock { found } }

    public func cancel() {
        condition.withLock { cancelled = true }
        condition.broadcast()
    }

    /// Nil when cancelled, or when home itself cannot be read.
    public func run(threads: Int = 8) -> Snapshot? {
        // Noted before the first folder is read, so nothing that changes meanwhile is missed when following from here.
        let eventID = FSEventsGetCurrentEventId()
        DispatchQueue.concurrentPerform(iterations: max(threads, 1)) { _ in work() }
        let (result, stopped) = condition.withLock { (listings, cancelled) }
        guard !stopped, result[0] != nil else { return nil }
        return SnapshotBuilder.build(result, rules: rules, eventID: eventID)
    }

    /// Everything read so far.
    public func partial() -> Snapshot? {
        let result = condition.withLock { listings }
        guard result[0] != nil else { return nil }
        return SnapshotBuilder.build(result, rules: rules, eventID: 0)
    }

    private func work() {
        let reader = FolderReader()
        condition.lock()
        while !cancelled {
            guard next < waiting.count else {
                if busy == 0 { break }
                condition.wait()
                continue
            }
            let folder = waiting[next]
            waiting[next].path = ""
            next += 1
            busy += 1
            condition.unlock()

            var listing = reader.read(folder.path, rules: rules)
            var folders: [(index: Int, path: String)] = []
            if let listing {
                for (index, item) in listing.items.enumerated() {
                    let flags = ItemFlags(rawValue: item.flags)
                    if flags.contains(.folder), !flags.contains(.closed) { folders.append((index, folder.path + "/" + listing.name(item))) }
                }
            }

            condition.lock()
            for (index, path) in folders {
                listing?.items[index].child = UInt32(listings.count)
                waiting.append((UInt32(listings.count), path))
                listings.append(nil)
            }
            found += listing?.items.count ?? 0
            listings[Int(folder.id)] = listing
            busy -= 1
            if !folders.isEmpty || busy == 0 { condition.broadcast() }
        }
        condition.unlock()
        condition.broadcast()
    }
}
