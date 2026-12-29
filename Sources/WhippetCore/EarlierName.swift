import Foundation

/// The app was called Pathbar until 29 December 2026. macOS takes the new name for another app, so what the earlier one
/// kept is copied over once. The earlier one's own files stay as they are.
public enum EarlierName {
    public static let folder = "Pathbar"
    public static let settings = "com.zawalid.pathbar"

    /// Whether there was something to bring over. Never over anything the app has kept under its new name.
    @discardableResult
    public static func bring(from old: URL, to new: URL) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path) else { return false }
        // Under another name until all of it is there, so that a copy cut short is not taken for the whole.
        let half = new.deletingLastPathComponent().appending(path: new.lastPathComponent + "-" + UUID().uuidString)
        do {
            try files.copyItem(at: old, to: half)
            try files.moveItem(at: half, to: new)
            return true
        } catch {
            try? files.removeItem(at: half)
            return false
        }
    }

    /// What is set under the new name already wins.
    public static func settings(_ old: [String: Any], under new: [String: Any]) -> [String: Any] { old.filter { new[$0.key] == nil } }
}
