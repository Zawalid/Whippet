import Foundation

/// What one folder holds itself, with the room it takes.
struct SpaceListing {
    struct File {
        var name: String
        /// Room taken on the disk, and how much of it is only this file's.
        var size: Int64
        var own: Int64
        var changed: UInt32
        /// The same for all that share its room. Nil when it is alone.
        var group: UInt64?
        /// Kept by a snapshot, and what of it is only in the cloud.
        var held: Int64 = 0
        var cloud: Int64 = 0
    }

    /// One name of a file that shares its room, with copies or with other names of itself.
    struct Member {
        /// The same for all that share.
        var group: UInt64
        var file: UInt64
        var size: Int64
        /// What comes free with the last of them.
        var own: Int64
        var links: UInt32
        var copies: UInt32
        var folder: Int32 = 0
    }

    var folders: [(name: String, id: UInt64, isCloudOnly: Bool)] = []
    var members: [Member] = []
    /// The large ones, or all of them when each was asked for.
    var files: [File] = []
    var names: [String] = []
    var signs: ProjectSigns = []
    /// What takes its own room.
    var bytes: Int64 = 0
    var free: Int64 = 0
    /// Every copy counted in full.
    var looks: Int64 = 0
    /// Held by a snapshot of Time Machine.
    var held: Int64 = 0
    var cloud: Int64 = 0
    var count: Int32 = 0
    var changed: UInt32 = 0
}

enum SpaceReader {
    /// Smaller ones are only counted.
    static let largeFile: Int64 = 1_000_000

    enum Wanted { case large, eachFile, names }
    enum Failure: Error { case missing, unreadable }

    /// Links are not followed, other disks left out and cloud folders not opened, since that would download them.
    static func list(_ path: String, _ wants: Wanted, _ buffer: UnsafeMutableRawBufferPointer) -> Result<SpaceListing, Failure> {
        let descriptor = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return .failure(errno == ENOENT || errno == ENOTDIR ? .missing : .unreadable) }
        defer { Darwin.close(descriptor) }
        func bit(_ value: some BinaryInteger) -> attrgroup_t { attrgroup_t(truncatingIfNeeded: value) }
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = bit(ATTR_CMN_RETURNED_ATTRS) | bit(ATTR_CMN_NAME) | bit(ATTR_CMN_ERROR) | bit(ATTR_CMN_OBJTYPE) | bit(ATTR_CMN_MODTIME) | bit(ATTR_CMN_FLAGS) | bit(ATTR_CMN_FILEID)
        wanted.dirattr = bit(ATTR_DIR_MOUNTSTATUS)
        wanted.fileattr = bit(ATTR_FILE_LINKCOUNT) | bit(ATTR_FILE_ALLOCSIZE) | bit(ATTR_FILE_DATALENGTH) | bit(ATTR_FILE_DATAALLOCSIZE)
        wanted.forkattr = bit(ATTR_CMNEXT_CLONEID) | bit(ATTR_CMNEXT_EXT_FLAGS) | bit(ATTR_CMNEXT_CLONE_REFCNT)
        var listing = SpaceListing()
        while true {
            let count = getattrlistbulk(descriptor, &wanted, buffer.baseAddress!, buffer.count, UInt64(FSOPT_ATTR_CMN_EXTENDED))
            if count < 0, errno == EINTR { continue }
            if count < 0 { return .failure(.unreadable) }
            if count == 0 { return .success(listing) }
            var record = UnsafeRawPointer(buffer.baseAddress!)
            for _ in 0..<count {
                defer { record += Int(record.loadUnaligned(as: UInt32.self)) }
                let returned = record.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
                var field = record + 4 + MemoryLayout<attribute_set_t>.size
                // In the order the disk gives them.
                func next<T: BitwiseCopyable>(_ type: T.Type, _ isThere: Bool) -> T? {
                    guard isThere else { return nil }
                    defer { field += MemoryLayout<T>.size }
                    return field.loadUnaligned(as: T.self)
                }
                func common(_ value: some BinaryInteger) -> Bool { returned.commonattr & bit(value) != 0 }
                func file(_ value: some BinaryInteger) -> Bool { returned.fileattr & bit(value) != 0 }
                func more(_ value: some BinaryInteger) -> Bool { returned.forkattr & bit(value) != 0 }
                _ = next(UInt32.self, common(ATTR_CMN_ERROR))
                let nameAt = field
                guard let place = next(attrreference_t.self, common(ATTR_CMN_NAME)), let type = next(UInt32.self, common(ATTR_CMN_OBJTYPE)) else { continue }
                let letters = UnsafeRawBufferPointer(start: nameAt + Int(place.attr_dataoffset), count: max(Int(place.attr_length) - 1, 0))
                func name() -> String { String(decoding: letters, as: UTF8.self) }
                let changed = next(timespec.self, common(ATTR_CMN_MODTIME)).map { UInt32(clamping: $0.tv_sec) } ?? 0
                let flags = next(UInt32.self, common(ATTR_CMN_FLAGS)) ?? 0
                let id = next(UInt64.self, common(ATTR_CMN_FILEID)) ?? 0
                let isCloudOnly = flags & UInt32(SF_DATALESS) != 0
                if type == VDIR.rawValue {
                    let mount = next(UInt32.self, returned.dirattr & bit(ATTR_DIR_MOUNTSTATUS) != 0) ?? 0
                    if mount & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0 { continue }
                    let name = name()
                    listing.signs.formUnion(ProjectSigns.of(folder: name))
                    listing.folders.append((name, id, isCloudOnly))
                    continue
                }
                let links = next(UInt32.self, file(ATTR_FILE_LINKCOUNT)) ?? 1
                let size = next(Int64.self, file(ATTR_FILE_ALLOCSIZE)) ?? 0
                let length = next(Int64.self, file(ATTR_FILE_DATALENGTH)) ?? 0
                // An icon of its own is kept beside the contents. What is asked below is only about those.
                let beside = size - (next(Int64.self, file(ATTR_FILE_DATAALLOCSIZE)) ?? size)
                let group = next(UInt64.self, more(ATTR_CMNEXT_CLONEID)) ?? 0
                let sharing = next(UInt64.self, more(ATTR_CMNEXT_EXT_FLAGS)) ?? 0
                let copies = next(UInt32.self, more(ATTR_CMNEXT_CLONE_REFCNT)) ?? 0
                listing.count += 1
                listing.changed = max(listing.changed, changed)
                listing.looks += size
                if isCloudOnly { listing.cloud += length }
                if wants == .names { listing.names.append(name()) }
                listing.signs.formUnion(ProjectSigns.of(file: letters))
                let isCopied = group != 0 && (copies > 1 || sharing & UInt64(EF_SHARES_ALL_BLOCKS) != 0)
                let mayShare = sharing & UInt64(EF_MAY_SHARE_BLOCKS) != 0
                // Asking this for every file takes half as long again. A small one can only be in a snapshot, which is as well.
                // Of what is packed macOS says that nothing is its own, which is not so.
                let isAsked = !isCopied && flags & UInt32(UF_COMPRESSED) == 0 && !isCloudOnly && (mayShare || size >= largeFile)
                let own = isCopied ? 0 : isAsked ? min(ownRoom(letters.baseAddress!, descriptor).map { $0 + max(beside, 0) } ?? size, size) : size
                // The number of a file and of a group of copies may be the same.
                let shared = isCopied ? group : links > 1 ? id | 1 << 63 : nil
                let held = shared == nil && own < size && !mayShare ? size - own : 0
                if let shared {
                    listing.members.append(.init(group: shared, file: id, size: size, own: isCopied ? size : own, links: links, copies: isCopied ? max(copies, 2) : 1))
                } else {
                    listing.bytes += size
                    listing.free += own
                    listing.held += held
                }
                if wants == .eachFile || wants == .large && size >= largeFile {
                    listing.files.append(.init(name: name(), size: size, own: shared == nil ? own : 0, changed: changed, group: shared, held: held, cloud: isCloudOnly ? length : 0))
                }
            }
        }
    }

    /// What only this file takes: not what a copy or a snapshot also has. Nil on disks that cannot say.
    /// The room that is only this file's, which for one of several copies is nothing.
    static func ownRoom(_ folder: String, _ name: String) -> Int64 {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 128 * 1024, alignment: 8)
        defer { buffer.deallocate() }
        return (try? list(folder, .eachFile, buffer).get())?.files.first { $0.name == name }?.own ?? 0
    }

    private static func ownRoom(_ name: UnsafeRawPointer, _ folder: Int32) -> Int64? {
        var wanted = attrlist(), answer = (length: UInt32(0), own: (Int32(0), Int32(0)))
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.forkattr = attrgroup_t(truncatingIfNeeded: ATTR_CMNEXT_PRIVATESIZE)
        let options = UInt(FSOPT_NOFOLLOW | FSOPT_ATTR_CMN_EXTENDED)
        guard getattrlistat(folder, name.assumingMemoryBound(to: CChar.self), &wanted, &answer, MemoryLayout.size(ofValue: answer), options) == 0, answer.length == 12 else { return nil }
        return withUnsafeBytes(of: answer.own) { $0.loadUnaligned(as: Int64.self) }
    }
}
