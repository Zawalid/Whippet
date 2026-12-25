import AppKit

enum FullDiskAccess {
    /// Only an app with Full Disk Access can open the user's TCC database. Trying does not prompt.
    static var isGranted: Bool {
        let path = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        try? handle.close()
        return true
    }

    static func openSettings() {
        openPrivacy("Privacy_AllFiles")
    }

    static func openAutomationSettings() {
        openPrivacy("Privacy_Automation")
    }

    private static func openPrivacy(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + anchor) {
            NSWorkspace.shared.open(url)
        }
    }
}
