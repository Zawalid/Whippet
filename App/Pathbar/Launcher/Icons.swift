import AppKit
import FileIndex
import SwiftUI
import UniformTypeIdentifiers

/// Real macOS icons. The icon of the type is there at once; an app's or folder's own icon is read from the disk
/// afterwards, away from the main thread.
@MainActor
enum Icons {
    private static var types: [String: NSImage] = [:]
    private static let own = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 600
        return cache
    }()
    private static let queue = DispatchQueue(label: "com.zawalid.pathbar.icons", qos: .userInitiated, attributes: .concurrent)

    static func byType(name: String, isFolder: Bool) -> NSImage {
        let type = isFolder ? "/" : (name as NSString).pathExtension.lowercased()
        if let icon = types[type] { return icon }
        let kind: UTType = isFolder ? .folder : UTType(filenameExtension: type) ?? .data
        let icon = drawn(NSWorkspace.shared.icon(for: kind)) ?? NSImage()
        types[type] = icon
        return icon
    }

    /// For the grid.
    static func largeByType(name: String, isFolder: Bool) -> NSImage {
        let type = isFolder ? "/" : (name as NSString).pathExtension.lowercased()
        if let icon = types["large:" + type] { return icon }
        let kind: UTType = isFolder ? .folder : UTType(filenameExtension: type) ?? .data
        let icon = drawn(NSWorkspace.shared.icon(for: kind), side: 168) ?? NSImage()
        types["large:" + type] = icon
        return icon
    }

    static func cached(_ path: String) -> NSImage? { own.object(forKey: path as NSString) }

    static func hasOwn(name: String, isFolder: Bool) -> Bool { isFolder || IndexRules.isPackage(name) }

    static func load(_ path: String) async -> NSImage? {
        if let icon = cached(path) { return icon }
        let icon = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: drawn(NSWorkspace.shared.icon(forFile: path))) }
        }
        if let icon { own.setObject(icon, forKey: path as NSString) }
        return icon
    }

    static func app(_ bundleID: String) -> NSImage? {
        let key = "app:" + bundleID
        if let icon = types[key] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = drawn(NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
        types[key] = icon
        return icon
    }

    /// One small picture instead of an icon file with every size, which is drawn again and again while scrolling.
    nonisolated private static func drawn(_ icon: NSImage, side: CGFloat = 48) -> NSImage? {
        var frame = NSRect(x: 0, y: 0, width: side, height: side)
        return icon.cgImage(forProposedRect: &frame, context: nil, hints: nil).map { NSImage(cgImage: $0, size: NSSize(width: side / 2, height: side / 2)) }
    }
}

struct ItemIcon: View {
    let path: String
    let name: String
    let isFolder: Bool
    var size = Theme.iconSize
    @State private var own: (path: String, image: NSImage?)?

    var body: some View {
        Image(nsImage: (own?.path == path ? own?.image : nil) ?? Icons.cached(path) ?? Icons.byType(name: name, isFolder: isFolder))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .task(id: path) {
                guard Icons.hasOwn(name: name, isFolder: isFolder), Icons.cached(path) == nil else { return }
                own = (path, await Icons.load(path))
            }
    }
}
