import AppKit
import PathbarCore

/// Finder's windows on screen, front first. Owner, layer and number need no permission.
enum FinderWindows {
    static func onScreen() -> [Int] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return finderCandidates(info.compactMap { entry in
            guard let number = entry[kCGWindowNumber as String] as? Int,
                  let owner = entry[kCGWindowOwnerName as String] as? String,
                  let layer = entry[kCGWindowLayer as String] as? Int else { return nil }
            return ScreenWindow(number: number, owner: owner, layer: layer)
        })
    }
}
