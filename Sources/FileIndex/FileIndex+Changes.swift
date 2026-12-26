import Foundation

/// A folder with the same name but another number is another folder, with other contents.
private struct Child: Equatable {
    var flags: ItemFlags
    var fileID: UInt64
}

extension FileIndex.State {
    var changeCount: Int { deadCount + addedCount }

    fileprivate mutating func kill(_ entry: Int, in snapshot: Snapshot) {
        for entry in entry..<Int(snapshot.end[entry]) where !isDead(entry) {
            dead[entry >> 6] |= 1 << UInt64(entry & 63)
            deadCount += 1
        }
    }

    /// Takes away an item and everything under it.
    fileprivate mutating func remove(_ path: String) {
        if let snapshot, let entry = find(path) { kill(entry, in: snapshot) }
        let (folder, name) = split(path)
        guard let item = added[folder]?.removeValue(forKey: name) else {
            // A folder that was read earlier may still hold items added since.
            removeAdded(under: path)
            return
        }
        addedCount -= 1
        if added[folder]?.isEmpty == true { added[folder] = nil }
        if item.flags.contains(.folder) { removeAdded(under: path) }
    }

    private mutating func removeAdded(under path: String) {
        for folder in added.keys where folder == path || folder.hasPrefix(path + "/") {
            addedCount -= added.removeValue(forKey: folder)?.count ?? 0
        }
    }

    fileprivate mutating func add(_ item: FileIndex.Added) {
        if added[item.folder, default: [:]].updateValue(item, forKey: item.name) == nil { addedCount += 1 }
    }

    /// What the index believes is directly in a folder.
    fileprivate func children(of folder: String) -> [String: Child] {
        var result = added[folder]?.mapValues { Child(flags: $0.flags, fileID: $0.fileID) } ?? [:]
        if let snapshot, let entry = find(folder) {
            var child = entry + 1
            while child < Int(snapshot.end[entry]) {
                if !isDead(child) { result[snapshot.name(child)] = Child(flags: snapshot.itemFlags(child), fileID: snapshot.fileID(child)) }
                child = Int(snapshot.end[child])
            }
        }
        return result
    }
}

extension FileIndex {
    /// Compares a folder with the disk and takes over what changed. `deep` does the same for everything under it.
    /// Only one caller at a time.
    func refresh(folder: String, deep: Bool = false, rules: IndexRules, reader: FolderReader) {
        var pending = [folder]
        while let folder = pending.popLast() {
            let before = state.withLock { $0 }
            guard before.snapshot != nil, rules.covers(folder) else { continue }
            // A folder the index does not know is read when the change in its own parent arrives.
            guard folder == rules.home || before.flags(folder)?.contains(.folder) == true else { continue }
            guard let listing = reader.read(folder, rules: rules) else { continue }
            var old = before.children(of: folder)
            var new: [Added] = []
            for item in listing.items {
                let name = listing.name(item)
                let flags = ItemFlags(rawValue: item.flags)
                if old[name] == Child(flags: flags, fileID: item.fileID) {
                    old[name] = nil
                    if deep, flags.contains(.folder), !flags.contains(.closed) { pending.append(folder + "/" + name) }
                } else {
                    // Stays in `old` when it was something else before, so that goes first.
                    new.append(Added(folder: folder, name: name, flags: flags, fileID: item.fileID, home: rules.home))
                }
            }
            guard !old.isEmpty || !new.isEmpty else { continue }
            var inside: [Added] = []
            for item in new { walk(item, rules: rules, reader: reader, into: &inside) }
            let gone = old.keys.map { folder + "/" + $0 }
            state.withLock { state in
                gone.forEach { state.remove($0) }
                (new + inside).forEach { state.add($0) }
            }
        }
    }

    private func walk(_ item: Added, rules: IndexRules, reader: FolderReader, into result: inout [Added]) {
        var pending = [item]
        while let item = pending.popLast() {
            guard item.flags.contains(.folder), !item.flags.contains(.closed), let listing = reader.read(item.path, rules: rules) else { continue }
            let folder = item.path
            let found = listing.items.map { Added(folder: folder, name: listing.name($0), flags: ItemFlags(rawValue: $0.flags), fileID: $0.fileID, home: rules.home) }
            result += found
            pending += found
        }
    }

    var changeCount: Int { state.withLock { $0.changeCount } }

    /// The index and its changes as one, without reading the disk.
    func compacted(rules: IndexRules, eventID: UInt64) -> Snapshot? {
        let state = state.withLock { $0 }
        guard let snapshot = state.snapshot else { return nil }
        var builder = SnapshotBuilder()
        func put(_ name: UnsafeBufferPointer<UInt8>, _ flags: ItemFlags, _ fileID: UInt64, entry: Int?, path: () -> String) {
            guard flags.contains(.folder), !flags.contains(.closed) else { return builder.add(name, flags: flags, fileID: fileID) }
            builder.begin(name, flags: flags, fileID: fileID)
            fill(entry, path())
            builder.finish()
        }
        func fill(_ entry: Int?, _ path: String) {
            if let entry {
                var child = entry + 1
                while child < Int(snapshot.end[entry]) {
                    if !state.isDead(child) {
                        put(snapshot.originalName(Int(snapshot.nameID[child])), snapshot.itemFlags(child), snapshot.fileID(child), entry: child) {
                            path + "/" + snapshot.name(child)
                        }
                    }
                    child = Int(snapshot.end[child])
                }
            }
            for item in (state.added[path] ?? [:]).values {
                var name = item.name
                name.withUTF8 { put($0, item.flags, item.fileID, entry: nil) { item.path } }
            }
        }
        fill(0, snapshot.home)
        return builder.snapshot(rules: rules, eventID: eventID)
    }
}
