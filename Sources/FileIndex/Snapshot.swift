import Darwin
import Foundation

/// Every name at one moment, laid out as it is stored: opening it from disk maps the file and reads nothing.
/// Never changes once made.
public final class Snapshot: @unchecked Sendable {
    struct Header {
        static let currentMagic: UInt64 = 0x3158_4449_5241_4250
        static let currentVersion: UInt64 = 3
        static let size = 128
        var magic = currentMagic
        var version = currentVersion
        var rules: UInt64
        var eventID: UInt64
        var entries: Int
        var folders: Int
        var names: Int
        var folded: Int
        var original: Int

        static func padded(_ size: Int) -> Int { (size + 7) & ~7 }

        var fileSize: Int {
            let p = Self.padded
            return Self.size + p(names * 8) + p(folders * 8) + 4 * p(entries * 4) + p(folders * 4) + 2 * p((names + 1) * 4)
                + p(entries) + p(folders) + p(folded) + p(original)
        }

        /// Sizes no real index reaches are damage, and would overflow the sum above.
        var isSane: Bool {
            magic == Self.currentMagic && version == Self.currentVersion && entries > 0 && folders > 0 && names > 0
                && [entries, folders, names, folded, original].allSatisfy { (0...Int(UInt32.max)).contains($0) }
        }
    }

    private let memory: UnsafeRawBufferPointer
    private let release: @Sendable () -> Void
    let header: Header
    let home: String

    let masks: UnsafePointer<UInt64>
    /// The disk's own number for each folder.
    let folderID: UnsafePointer<UInt64>
    let nameID: UnsafePointer<UInt32>
    /// The number of the folder holding each entry.
    let parent: UnsafePointer<UInt32>
    /// Where what is under each entry stops.
    let end: UnsafePointer<UInt32>
    /// When each one changed, in seconds since 1970. Zero when it is not known.
    let changed: UnsafePointer<UInt32>
    /// The entry of each folder number, ascending.
    let folderEntry: UnsafePointer<UInt32>
    let foldedStart: UnsafePointer<UInt32>
    let originalStart: UnsafePointer<UInt32>
    let flags: UnsafePointer<UInt8>
    let folderDepth: UnsafePointer<UInt8>
    let folded: UnsafePointer<UInt8>
    let original: UnsafePointer<UInt8>

    init(memory: UnsafeRawBufferPointer, home: String, release: @escaping @Sendable () -> Void) {
        self.memory = memory
        self.home = home
        self.release = release
        let header = memory.loadUnaligned(as: Header.self)
        self.header = header
        var offset = Header.size
        func column<T>(_ count: Int, _: T.Type) -> UnsafePointer<T> {
            defer { offset += Header.padded(count * MemoryLayout<T>.stride) }
            return (memory.baseAddress! + offset).assumingMemoryBound(to: T.self)
        }
        masks = column(header.names, UInt64.self)
        folderID = column(header.folders, UInt64.self)
        nameID = column(header.entries, UInt32.self)
        parent = column(header.entries, UInt32.self)
        end = column(header.entries, UInt32.self)
        changed = column(header.entries, UInt32.self)
        folderEntry = column(header.folders, UInt32.self)
        foldedStart = column(header.names + 1, UInt32.self)
        originalStart = column(header.names + 1, UInt32.self)
        flags = column(header.entries, UInt8.self)
        folderDepth = column(header.folders, UInt8.self)
        folded = column(header.folded, UInt8.self)
        original = column(header.original, UInt8.self)
    }

    deinit { release() }

    /// Files and folders, not counting home itself.
    public var count: Int { header.entries - 1 }
    public var nameCount: Int { header.names }
    public var fileSize: Int { memory.count }
    public var eventID: UInt64 { header.eventID }

    // MARK: On disk

    /// Written beside the old file and swapped in, so a crash leaves one or the other.
    public func write(to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appending(path: url.lastPathComponent + ".new")
        let descriptor = Darwin.open(temporary.path(percentEncoded: false), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var done = 0
        while done < memory.count {
            let wrote = Darwin.write(descriptor, memory.baseAddress! + done, min(memory.count - done, 1 << 26))
            if wrote < 0, errno == EINTR { continue }
            guard wrote > 0 else {
                let problem = POSIXError(.init(rawValue: errno) ?? .EIO)
                Darwin.close(descriptor)
                unlink(temporary.path(percentEncoded: false))
                throw problem
            }
            done += wrote
        }
        Darwin.close(descriptor)
        guard rename(temporary.path(percentEncoded: false), url.path(percentEncoded: false)) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
    }

    /// Nil when there is no usable index for these rules.
    public static func open(_ url: URL, rules: IndexRules) -> Snapshot? {
        let descriptor = Darwin.open(url.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_size >= Header.size else { return nil }
        let size = Int(info.st_size)
        guard let base = mmap(nil, size, PROT_READ, MAP_PRIVATE, descriptor, 0), base != MAP_FAILED else { return nil }
        let memory = UnsafeRawBufferPointer(start: base, count: size)
        let header = memory.loadUnaligned(as: Header.self)
        guard header.isSane, header.rules == rules.fingerprint, header.fileSize == size else {
            munmap(base, size)
            return nil
        }
        let address = UInt(bitPattern: base)
        return Snapshot(memory: memory, home: rules.home) { munmap(UnsafeMutableRawPointer(bitPattern: address), size) }
    }

    // MARK: Entries

    @inline(__always)
    func foldedName(_ id: Int) -> UnsafeBufferPointer<UInt8> {
        let start = Int(foldedStart[id])
        return UnsafeBufferPointer(start: folded + start, count: Int(foldedStart[id + 1]) - start)
    }

    /// The name as it is on disk.
    @inline(__always)
    func originalName(_ id: Int) -> UnsafeBufferPointer<UInt8> {
        let start = Int(originalStart[id])
        let count = Int(originalStart[id + 1]) - start
        return count == 0 ? foldedName(id) : UnsafeBufferPointer(start: original + start, count: count)
    }

    func name(_ entry: Int) -> String { String(decoding: originalName(Int(nameID[entry])), as: UTF8.self) }
    func itemFlags(_ entry: Int) -> ItemFlags { ItemFlags(rawValue: flags[entry]) }

    func fileID(_ entry: Int) -> UInt64 { itemFlags(entry).contains(.folder) ? folderNumber(entry).map { folderID[$0] } ?? 0 : 0 }

    func path(_ entry: Int) -> String {
        var parts: [String] = []
        var entry = entry
        while entry != 0 {
            parts.append(name(entry))
            entry = Int(folderEntry[Int(parent[entry])])
        }
        return parts.isEmpty ? home : home + "/" + parts.reversed().joined(separator: "/")
    }

    func find(_ path: String) -> Int? {
        if path == home { return 0 }
        guard path.hasPrefix(home + "/") else { return nil }
        var entry = 0
        for part in path.dropFirst(home.count + 1).split(separator: "/") {
            guard let child = child(String(part), of: entry) else { return nil }
            entry = child
        }
        return entry
    }

    private func child(_ name: String, of folder: Int) -> Int? {
        var name = name
        return name.withUTF8 { wanted in
            var entry = folder + 1
            let stop = Int(end[folder])
            while entry < stop {
                let candidate = originalName(Int(nameID[entry]))
                if candidate.count == wanted.count, memcmp(candidate.baseAddress!, wanted.baseAddress!, wanted.count) == 0 { return entry }
                entry = Int(end[entry])
            }
            return nil
        }
    }

    /// The number of a folder, from its entry.
    func folderNumber(_ entry: Int) -> Int? {
        var (low, high) = (0, header.folders)
        while low < high {
            let middle = (low + high) / 2
            if Int(folderEntry[middle]) < entry { low = middle + 1 } else { high = middle }
        }
        return low < header.folders && Int(folderEntry[low]) == entry ? low : nil
    }
}
