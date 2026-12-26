import Foundation

/// What is directly in a folder, read from the disk. Browsing uses this and never the index.
public struct FolderContents: Sendable {
    public struct Item: Equatable, Sendable {
        public let name: String
        /// Something to go into. Apps and other packages are not.
        public let isFolder: Bool
        /// For files.
        public let size: Int64?
        public let modified: Date?
        /// When it was put in this folder.
        public let added: Date?
        /// What sorting by date goes by: a file saved long ago but moved here now is new here.
        public var changed: Date? { later((modified, added)) }
        let folded: [UInt8]
        let mask: UInt64

        public init(name: String, isFolder: Bool, size: Int64? = nil, modified: Date? = nil, added: Date? = nil) {
            (self.name, self.isFolder, self.size, self.modified, self.added) = (name, isFolder, size, modified, added)
            folded = Letters.fold(name)
            mask = Letters.mask(folded)
        }

        public var isHidden: Bool { name.hasPrefix(".") || name == "Icon\r" }
    }

    public enum Failure: Error, Equatable, Sendable {
        case missing, notAllowed, unreadable
    }

    /// With the names as the disk spells them, whatever case was asked for.
    public let path: String
    /// Folders first, then by name as Finder orders them.
    public let items: [Item]

    public init(path: String, items: [Item]) {
        self.path = path
        self.items = Self.sorted(items)
    }

    /// A folder the person asked for is fetched when it is only in the cloud.
    public static func read(_ path: String, downloads: Bool = true) throws(Failure) -> FolderContents {
        let result: Result<FolderContents, Failure> = withDownloads(allowed: downloads) {
            do throws(Failure) { return .success(try list(path)) } catch { return .failure(error) }
        }
        return try result.get()
    }

    private static func list(_ path: String) throws(Failure) -> FolderContents {
        let descriptor = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw switch errno {
            case ENOENT, ENOTDIR: .missing
            case EACCES, EPERM: .notAllowed
            default: .unreadable
            }
        }
        defer { Darwin.close(descriptor) }
        func bit(_ value: some BinaryInteger) -> attrgroup_t { attrgroup_t(truncatingIfNeeded: value) }
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = bit(ATTR_CMN_RETURNED_ATTRS) | bit(ATTR_CMN_NAME) | bit(ATTR_CMN_ERROR) | bit(ATTR_CMN_OBJTYPE)
            | bit(ATTR_CMN_MODTIME) | bit(ATTR_CMN_ADDEDTIME)
        wanted.fileattr = bit(ATTR_FILE_DATALENGTH)
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 128 * 1024, alignment: 8)
        defer { buffer.deallocate() }
        var items: [Item] = []
        while true {
            let count = getattrlistbulk(descriptor, &wanted, buffer.baseAddress!, buffer.count, 0)
            if count < 0, errno == EINTR { continue }
            if count < 0 { throw errno == EACCES || errno == EPERM ? .notAllowed : .unreadable }
            if count == 0 { break }
            var record = UnsafeRawPointer(buffer.baseAddress!)
            for _ in 0..<count {
                defer { record += Int(record.loadUnaligned(as: UInt32.self)) }
                let returned = record.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
                var field = record + 4 + MemoryLayout<attribute_set_t>.size
                if returned.commonattr & bit(ATTR_CMN_ERROR) != 0 { field += 4 }
                guard returned.commonattr & bit(ATTR_CMN_NAME) != 0 else { continue }
                let reference = field.loadUnaligned(as: attrreference_t.self)
                let bytes = UnsafeRawBufferPointer(start: field + Int(reference.attr_dataoffset), count: max(Int(reference.attr_length) - 1, 0))
                let name = String(decoding: bytes, as: UTF8.self)
                field += MemoryLayout<attrreference_t>.size
                var type: UInt32 = 0
                if returned.commonattr & bit(ATTR_CMN_OBJTYPE) != 0 {
                    type = field.loadUnaligned(as: UInt32.self)
                    field += 4
                }
                var (modified, added) = readDates(returned, &field)
                var size: Int64?
                if returned.fileattr & bit(ATTR_FILE_DATALENGTH) != 0 { size = field.loadUnaligned(as: Int64.self) }
                var isDirectory = type == VDIR.rawValue
                if type == VLNK.rawValue {
                    // A link behaves as what it leads to.
                    var info = stat()
                    size = nil
                    if fstatat(descriptor, name, &info, 0) == 0 {
                        isDirectory = info.st_mode & S_IFMT == S_IFDIR
                        modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec))
                        if !isDirectory { size = Int64(info.st_size) }
                    }
                }
                items.append(Item(name: name, isFolder: isDirectory && !IndexRules.isPackage(name), size: isDirectory ? nil : size, modified: modified, added: added))
            }
        }
        return FolderContents(path: spelled(path, descriptor), items: items)
    }

    /// The disk ignores case, so a typed path may be spelled differently. Links keep the path they were reached by.
    private static func spelled(_ path: String, _ descriptor: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return path }
        let real = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return real.compare(path, options: .caseInsensitive) == .orderedSame ? real : path
    }

    private static func sorted(_ items: [Item]) -> [Item] {
        items.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
