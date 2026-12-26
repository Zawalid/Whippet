import Foundation

/// The files in a folder and below it, as the disk has them now. Leaves out what searching by name leaves out.
public enum FolderFiles {
    /// The nearest first. `isCut` says that there are more than `limit`. Folders that `omits` names, by path, are not gone into.
    public static func list(
        _ folder: String, endings: Set<String>, rules: IndexRules, limit: Int, omits: (String) -> Bool, isOutdated: () -> Bool = { false }
    ) -> (files: [IndexedFile], isCut: Bool) {
        let reader = FolderReader()
        var files: [IndexedFile] = []
        // A link is followed when it is the folder itself.
        var level = [reader.read(folder, rules: rules) == nil ? IndexRules.realPath(folder) ?? folder : folder]
        var seen = 0
        while !level.isEmpty {
            var next: [String] = []
            for folder in level {
                seen += 1
                if isOutdated() || seen > 20 * limit { return (files, true) }
                guard let listing = reader.read(folder, rules: rules) else { continue }
                let base = folder == "/" ? "/" : folder + "/"
                for item in listing.items {
                    let flags = ItemFlags(rawValue: item.flags)
                    if flags.isPlainFile {
                        let name = listing.name(item)
                        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, endings.contains(name[name.index(after: dot)...].lowercased()) else { continue }
                        if files.count >= limit { return (files, true) }
                        files.append(IndexedFile(path: base + name, changed: item.changed))
                    } else if flags.contains(.folder), !flags.contains(.closed) {
                        let path = base + listing.name(item)
                        if !omits(path) { next.append(path) }
                    }
                }
            }
            level = next
        }
        return (files, false)
    }
}
