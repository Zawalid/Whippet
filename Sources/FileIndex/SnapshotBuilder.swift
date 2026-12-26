import Foundation

/// Lays the names out for searching. Items arrive parent first, each folder followed by everything under it.
struct SnapshotBuilder {
    private var nameID: [UInt32] = []
    private var parent: [UInt32] = []
    private var end: [UInt32] = []
    private var changed: [UInt32] = []
    private var flags: [UInt8] = []
    private var folderEntry: [UInt32] = []
    private var folderDepth: [UInt8] = []
    private var folderID: [UInt64] = []
    private var masks: [UInt64] = []
    private var foldedStart: [UInt32] = [0]
    private var originalStart: [UInt32] = [0]
    private var folded: [UInt8] = []
    private var original: [UInt8] = []

    /// Folders not closed yet: their entry and their folder number.
    private var open: [(entry: Int, folder: UInt32)] = []
    /// Name lookup: open addressing, holding name id plus one.
    private var table = [UInt32](repeating: 0, count: 1 << 16)
    private var scratch: [UInt8] = []

    /// `home` is entry 0 and has no name of its own.
    init() {
        begin(UnsafeBufferPointer(start: nil, count: 0), flags: [.folder], changed: 0)
    }

    mutating func add(_ name: UnsafeBufferPointer<UInt8>, flags: ItemFlags, fileID: UInt64 = 0, changed: UInt32) {
        append(name, flags, changed)
        if flags.contains(.folder) { number(nameID.count - 1, fileID) }
    }

    mutating func begin(_ name: UnsafeBufferPointer<UInt8>, flags: ItemFlags, fileID: UInt64 = 0, changed: UInt32) {
        append(name, flags, changed)
        number(nameID.count - 1, fileID)
        open.append((nameID.count - 1, UInt32(folderEntry.count - 1)))
    }

    mutating func finish() {
        end[open.removeLast().entry] = UInt32(nameID.count)
    }

    private mutating func number(_ entry: Int, _ fileID: UInt64) {
        folderID.append(fileID)
        folderEntry.append(UInt32(entry))
        folderDepth.append(UInt8(min(open.count, 255)))
    }

    private mutating func append(_ name: UnsafeBufferPointer<UInt8>, _ itemFlags: ItemFlags, _ date: UInt32) {
        changed.append(date)
        nameID.append(id(of: name))
        parent.append(open.last?.folder ?? 0)
        flags.append(itemFlags.rawValue)
        end.append(UInt32(nameID.count))
    }

    private func matches(_ id: Int, _ name: UnsafeBufferPointer<UInt8>) -> Bool {
        var (from, to) = (Int(originalStart[id]), Int(originalStart[id + 1]))
        if from == to {
            (from, to) = (Int(foldedStart[id]), Int(foldedStart[id + 1]))
            guard to - from == name.count else { return false }
            return name.isEmpty || folded.withUnsafeBytes { memcmp($0.baseAddress! + from, name.baseAddress!, name.count) == 0 }
        }
        guard to - from == name.count else { return false }
        return original.withUnsafeBytes { memcmp($0.baseAddress! + from, name.baseAddress!, name.count) == 0 }
    }

    private static func hash(_ name: UnsafeBufferPointer<UInt8>) -> Int {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in name { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return Int(truncatingIfNeeded: (value ^ (value >> 32)) & 0x7FFF_FFFF)
    }

    private mutating func id(of name: UnsafeBufferPointer<UInt8>) -> UInt32 {
        var slot = Self.hash(name) & (table.count - 1)
        while table[slot] != 0 {
            let known = table[slot] - 1
            if matches(Int(known), name) { return known }
            slot = (slot + 1) & (table.count - 1)
        }
        let id = UInt32(masks.count)
        table[slot] = id + 1
        Letters.fold(name, into: &scratch)
        folded.append(contentsOf: scratch)
        if !name.elementsEqual(scratch) { original.append(contentsOf: name) }
        foldedStart.append(UInt32(folded.count))
        originalStart.append(UInt32(original.count))
        masks.append(Letters.mask(scratch))
        if masks.count * 2 > table.count { grow() }
        return id
    }

    private mutating func grow() {
        table = [UInt32](repeating: 0, count: table.count * 2)
        for id in masks.indices {
            var slot = 0
            let isFolded = originalStart[id] == originalStart[id + 1]
            let bytes = isFolded ? folded : original
            let starts = isFolded ? foldedStart : originalStart
            bytes.withUnsafeBufferPointer { slot = Self.hash(UnsafeBufferPointer(rebasing: $0[Int(starts[id])..<Int(starts[id + 1])])) & (table.count - 1) }
            while table[slot] != 0 { slot = (slot + 1) & (table.count - 1) }
            table[slot] = UInt32(id) + 1
        }
    }

    mutating func snapshot(rules: IndexRules, eventID: UInt64) -> Snapshot {
        while !open.isEmpty { finish() }
        table = []
        let header = Snapshot.Header(
            rules: rules.fingerprint, eventID: eventID, entries: nameID.count, folders: folderEntry.count, names: masks.count,
            folded: folded.count, original: original.count)
        let memory = UnsafeMutableRawBufferPointer.allocate(byteCount: header.fileSize, alignment: 16)
        memory.initializeMemory(as: UInt8.self, repeating: 0)
        memory.storeBytes(of: header, as: Snapshot.Header.self)
        var offset = Snapshot.Header.size
        func put<T>(_ column: [T]) {
            column.withUnsafeBytes { UnsafeMutableRawBufferPointer(rebasing: memory[offset...]).copyMemory(from: $0) }
            offset += Snapshot.Header.padded(column.count * MemoryLayout<T>.stride)
        }
        put(masks); put(folderID); put(nameID); put(parent); put(end); put(changed); put(folderEntry); put(foldedStart); put(originalStart)
        put(flags); put(folderDepth); put(folded); put(original)
        let address = UInt(bitPattern: memory.baseAddress)
        return Snapshot(memory: UnsafeRawBufferPointer(memory), home: rules.home) { UnsafeMutableRawPointer(bitPattern: address)?.deallocate() }
    }

    static func build(_ listings: [Listing?], rules: IndexRules, eventID: UInt64) -> Snapshot {
        var builder = SnapshotBuilder()
        func fill(_ id: Int) {
            guard let listing = listings[id] else { return }
            listing.names.withUnsafeBufferPointer { names in
                for item in listing.items {
                    let name = UnsafeBufferPointer(rebasing: names[Int(item.start)..<Int(item.start) + Int(item.length)])
                    let flags = ItemFlags(rawValue: item.flags)
                    if item.child == Listing.none {
                        builder.add(name, flags: flags, fileID: item.fileID, changed: item.changed)
                    } else {
                        builder.begin(name, flags: flags, fileID: item.fileID, changed: item.changed)
                        fill(Int(item.child))
                        builder.finish()
                    }
                }
            }
        }
        fill(0)
        return builder.snapshot(rules: rules, eventID: eventID)
    }
}
