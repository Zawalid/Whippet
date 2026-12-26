import Foundation

/// A folder with the same name but another number is another folder, with other contents.
private struct Child: Equatable {
    var flags: ItemFlags
    var fileID: UInt64
    var changed: UInt32

    /// Whether it is still the same thing. Its date may be another.
    static func == (a: Child, b: Child) -> Bool { a.flags == b.flags && a.fileID == b.fileID }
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

    /// The dates of all entries as they are now.
    func dates(in snapshot: Snapshot) -> Column<UInt32> {
        let all = Column(copying: snapshot.changed, snapshot.header.entries)
        for (entry, date) in dates { all[entry] = date }
        return all
    }

    fileprivate func changed(_ path: String) -> UInt32? {
        if let snapshot, let entry = find(path) { return changed(entry, in: snapshot) }
        let (folder, name) = split(path)
        return added[folder]?[name]?.changed
    }

    func changed(_ entry: Int, in snapshot: Snapshot) -> UInt32 { dates[entry] ?? snapshot.changed[entry] }

    fileprivate mutating func date(_ path: String, _ changed: UInt32) {
        if let entry = find(path) { return dates[entry] = changed }
        let (folder, name) = split(path)
        added[folder]?[name]?.changed = changed
    }

    /// What the index believes is directly in a folder.
    fileprivate func children(of folder: String) -> [String: Child] {
        var result = added[folder]?.mapValues { Child(flags: $0.flags, fileID: $0.fileID, changed: $0.changed) } ?? [:]
        if let snapshot, let entry = find(folder) {
            var child = entry + 1
            while child < Int(snapshot.end[entry]) {
                if !isDead(child) { result[snapshot.name(child)] = Child(flags: snapshot.itemFlags(child), fileID: snapshot.fileID(child), changed: changed(child, in: snapshot)) }
                child = Int(snapshot.end[child])
            }
        }
        return result
    }
}

extension FileIndex {
    /// Compares a folder with the disk and takes over what changed. `deep` does the same for everything under it.
    /// Only one caller at a time.
    @discardableResult
    func refresh(folder: String, deep: Bool = false, rules: IndexRules, reader: FolderReader) -> (gone: [String], files: [IndexedFile]) {
        var pending = [folder]
        var all: (gone: [String], files: [IndexedFile]) = ([], [])
        while let folder = pending.popLast() {
            let before = state.withLock { $0 }
            guard before.snapshot != nil, rules.covers(folder) else { continue }
            // A folder the index does not know is read when the change in its own parent arrives.
            guard folder == rules.home || before.flags(folder)?.contains(.folder) == true else { continue }
            guard let listing = reader.read(folder, rules: rules) else { continue }
            var old = before.children(of: folder)
            var new: [Added] = []
            var dated: [(path: String, changed: UInt32)] = []
            for item in listing.items {
                let name = listing.name(item)
                let flags = ItemFlags(rawValue: item.flags)
                let child = Child(flags: flags, fileID: item.fileID, changed: item.changed)
                if let known = old[name], known == child {
                    if known.changed != item.changed {
                        dated.append((folder + "/" + name, item.changed))
                        if flags.isPlainFile { all.files.append(IndexedFile(path: folder + "/" + name, changed: item.changed)) }
                    }
                    old[name] = nil
                    if deep, flags.contains(.folder), !flags.contains(.closed) { pending.append(folder + "/" + name) }
                } else {
                    // Stays in `old` when it was something else before, so that goes first.
                    new.append(Added(folder: folder, name: name, flags: flags, fileID: item.fileID, changed: item.changed, home: rules.home))
                }
            }
            // What comes and goes changes the folder's own date, and nobody reports the folder above it for that.
            if folder != rules.home, let date = changedDate(folder).map({ UInt32(clamping: Int($0.timeIntervalSince1970)) }), date != before.changed(folder) {
                dated.append((folder, date))
            }
            guard !old.isEmpty || !new.isEmpty || !dated.isEmpty else { continue }
            var inside: [Added] = []
            for item in new { walk(item, rules: rules, reader: reader, into: &inside) }
            let gone = old.keys.map { folder + "/" + $0 }
            state.withLock { state in
                gone.forEach { state.remove($0) }
                (new + inside).forEach { state.add($0) }
                dated.forEach { state.date($0.path, $0.changed) }
            }
            all.gone += gone
            all.files += (new + inside).filter(\.flags.isPlainFile).map { IndexedFile(path: $0.path, changed: $0.changed) }
        }
        return all
    }

    private func walk(_ item: Added, rules: IndexRules, reader: FolderReader, into result: inout [Added]) {
        var pending = [item]
        while let item = pending.popLast() {
            guard item.flags.contains(.folder), !item.flags.contains(.closed), let listing = reader.read(item.path, rules: rules) else { continue }
            let folder = item.path
            let found = listing.items.map { Added(folder: folder, name: listing.name($0), flags: ItemFlags(rawValue: $0.flags), fileID: $0.fileID, changed: $0.changed, home: rules.home) }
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
        func put(_ name: UnsafeBufferPointer<UInt8>, _ flags: ItemFlags, _ fileID: UInt64, _ changed: UInt32, entry: Int?, path: () -> String) {
            guard flags.contains(.folder), !flags.contains(.closed) else { return builder.add(name, flags: flags, fileID: fileID, changed: changed) }
            builder.begin(name, flags: flags, fileID: fileID, changed: changed)
            fill(entry, path())
            builder.finish()
        }
        func fill(_ entry: Int?, _ path: String) {
            if let entry {
                var child = entry + 1
                while child < Int(snapshot.end[entry]) {
                    if !state.isDead(child) {
                        put(snapshot.originalName(Int(snapshot.nameID[child])), snapshot.itemFlags(child), snapshot.fileID(child), state.changed(child, in: snapshot), entry: child) {
                            path + "/" + snapshot.name(child)
                        }
                    }
                    child = Int(snapshot.end[child])
                }
            }
            for item in (state.added[path] ?? [:]).values {
                var name = item.name
                name.withUTF8 { put($0, item.flags, item.fileID, item.changed, entry: nil) { item.path } }
            }
        }
        fill(0, snapshot.home)
        return builder.snapshot(rules: rules, eventID: eventID)
    }
}
