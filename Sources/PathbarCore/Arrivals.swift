import FileIndex
import Foundation

/// The last things put on the Desktop, in Downloads and the like.
public enum Arrivals {
    private static let limit = 4
    /// Still being written by a browser, or only there while a document is open.
    private static let unfinished: Set = ["crdownload", "download", "part", "partial", "opdownload", "tmp"]

    public static func pick(_ places: [FolderContents], now: Date = .now) -> [LauncherRow] {
        let oldest = now.addingTimeInterval(-Double(DateGroups.week + 1) * 86_400)
        var found: [LauncherRow] = []
        for place in places {
            for item in place.items where !item.isHidden && !item.name.hasPrefix("~$") {
                guard let added = item.added, added > oldest, !unfinished.contains((item.name as NSString).pathExtension.lowercased()) else { continue }
                found.append(LauncherRow(path: place.path + "/" + item.name, name: item.name, isFolder: item.isFolder, size: item.size, date: added))
            }
        }
        return Array(found.sorted { $0.date! > $1.date! }.prefix(limit))
    }
}
