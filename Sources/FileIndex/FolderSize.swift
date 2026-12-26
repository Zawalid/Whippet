import Foundation

/// How much room a folder takes on this Mac, read from the disk by several threads at once.
public enum FolderSize {
    public struct Total: Equatable, Sendable {
        /// Room taken on the disk, which for cloud files not on this Mac is nothing.
        public var bytes: Int64 = 0
        public var files = 0
        /// Folders that could not be read.
        public var unread = 0

        public init(bytes: Int64 = 0, files: Int = 0, unread: Int = 0) {
            (self.bytes, self.files, self.unread) = (bytes, files, unread)
        }
    }

    /// Links are not followed, and other drives inside the folder are left out. `progress` is called now and then, from
    /// any thread but never from two at once. Nil when stopped.
    public static func count(_ path: String, progress: @escaping @Sendable (Total) -> Void, isCancelled: @escaping @Sendable () -> Bool) -> Total? {
        let walk = Walk(path)
        DispatchQueue.concurrentPerform(iterations: 6) { _ in
            withDownloads(allowed: false) { walk.work(progress, isCancelled) }
        }
        return isCancelled() ? nil : walk.total
    }

    /// One folder's own items.
    private struct Listing {
        var bytes: Int64 = 0
        var files = 0
        var folders: [String] = []
        /// Files with several names, which must count once.
        var shared: [(id: UInt64, bytes: Int64)] = []
    }

    private final class Walk: @unchecked Sendable {
        // Everything below is only touched while holding `lock`.
        private let lock = NSCondition()
        private var waiting: [String]
        private var busy = 0
        private var seen: Set<UInt64> = []
        private var told = ContinuousClock.now - .seconds(1)
        private(set) var total = Total()

        init(_ path: String) {
            // Only the folder asked for may be a link.
            let real = realpath(path, nil)
            defer { free(real) }
            waiting = [real.map { String(cString: $0) } ?? path]
        }

        func work(_ progress: (Total) -> Void, _ isCancelled: () -> Bool) {
            let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 128 * 1024, alignment: 8)
            defer { buffer.deallocate() }
            lock.lock()
            defer { lock.unlock() }
            while true {
                while waiting.isEmpty, busy > 0 { lock.wait() }
                guard !isCancelled(), let folder = waiting.popLast() else { break }
                busy += 1
                lock.unlock()
                let listing = FolderSize.list(folder, buffer)
                lock.lock()
                busy -= 1
                if let listing { add(listing) } else { total.unread += 1 }
                if ContinuousClock.now - told > .milliseconds(100) {
                    told = .now
                    progress(total)
                }
                lock.broadcast()
            }
            waiting = []
            lock.broadcast()
        }

        private func add(_ listing: Listing) {
            total.bytes += listing.bytes
            total.files += listing.files
            waiting += listing.folders
            for file in listing.shared where seen.insert(file.id).inserted { total.bytes += file.bytes }
        }
    }

    private static func list(_ path: String, _ buffer: UnsafeMutableRawBufferPointer) -> Listing? {
        let descriptor = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }
        func bit(_ value: some BinaryInteger) -> attrgroup_t { attrgroup_t(truncatingIfNeeded: value) }
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = bit(ATTR_CMN_RETURNED_ATTRS) | bit(ATTR_CMN_NAME) | bit(ATTR_CMN_ERROR) | bit(ATTR_CMN_OBJTYPE) | bit(ATTR_CMN_FILEID)
        wanted.dirattr = bit(ATTR_DIR_MOUNTSTATUS)
        wanted.fileattr = bit(ATTR_FILE_LINKCOUNT) | bit(ATTR_FILE_ALLOCSIZE)
        let base = path == "/" ? "/" : path + "/"
        var listing = Listing()
        while true {
            let count = getattrlistbulk(descriptor, &wanted, buffer.baseAddress!, buffer.count, 0)
            if count < 0, errno == EINTR { continue }
            if count < 0 { return nil }
            if count == 0 { return listing }
            var record = UnsafeRawPointer(buffer.baseAddress!)
            for _ in 0..<count {
                defer { record += Int(record.loadUnaligned(as: UInt32.self)) }
                let returned = record.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
                var field = record + 4 + MemoryLayout<attribute_set_t>.size
                func next<T: BitwiseCopyable>(_ type: T.Type, _ isThere: Bool) -> T? {
                    guard isThere else { return nil }
                    defer { field += MemoryLayout<T>.size }
                    return field.loadUnaligned(as: T.self)
                }
                _ = next(UInt32.self, returned.commonattr & bit(ATTR_CMN_ERROR) != 0)
                let nameAt = field
                guard let name = next(attrreference_t.self, returned.commonattr & bit(ATTR_CMN_NAME) != 0),
                    let type = next(UInt32.self, returned.commonattr & bit(ATTR_CMN_OBJTYPE) != 0) else { continue }
                let id = next(UInt64.self, returned.commonattr & bit(ATTR_CMN_FILEID) != 0) ?? 0
                if type == VDIR.rawValue {
                    let mount = next(UInt32.self, returned.dirattr & bit(ATTR_DIR_MOUNTSTATUS) != 0) ?? 0
                    if mount & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0 { continue }
                    let bytes = UnsafeRawBufferPointer(start: nameAt + Int(name.attr_dataoffset), count: max(Int(name.attr_length) - 1, 0))
                    listing.folders.append(base + String(decoding: bytes, as: UTF8.self))
                    continue
                }
                let links = next(UInt32.self, returned.fileattr & bit(ATTR_FILE_LINKCOUNT) != 0) ?? 1
                let size = next(Int64.self, returned.fileattr & bit(ATTR_FILE_ALLOCSIZE) != 0) ?? 0
                listing.files += 1
                if links > 1 { listing.shared.append((id, size)) } else { listing.bytes += size }
            }
        }
    }
}
