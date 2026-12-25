import AppKit
import PathbarCore

/// Where windows are on screen. Owner, layer, number and bounds need no permission.
enum FinderWindows {
    static func onScreen() -> (candidates: [Int], frames: [Int: CGRect]) {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var frames: [Int: CGRect] = [:]
        let windows = info.compactMap { entry -> ScreenWindow? in
            guard let number = entry[kCGWindowNumber as String] as? Int,
                  let owner = entry[kCGWindowOwnerName as String] as? String,
                  let layer = entry[kCGWindowLayer as String] as? Int else { return nil }
            if let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
               let frame = CGRect(dictionaryRepresentation: bounds) {
                frames[number] = frame
            }
            return ScreenWindow(number: number, owner: owner, layer: layer)
        }
        return (finderCandidates(windows), frames)
    }
}
