import Foundation

public enum WarpLink {
    /// Warp's documented link for a new tab in a folder.
    public static func newTab(path: String) -> URL? {
        // Only unreserved characters and slashes stay, so `&`, `#`, `+` and `?` in names survive.
        var allowed = CharacterSet(charactersIn: "-._~/")
        allowed.formUnion(CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"))
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "warp://action/new_tab?path=" + encoded)
    }
}
