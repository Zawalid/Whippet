import AVFoundation
import AppKit
import FileIndex
import PathbarCore

/// What the grid shows of one file, and what the footer says about it.
struct SmallPicture: Sendable {
    /// Nil when there is nothing to show but an icon.
    var image: CGImage?
    /// The icon of a folder or an app, which has no frame around it.
    var isIcon = false
    /// Of the whole picture, not of this small one.
    var size: CGSize?
    var bytes: Int64 = 0
    /// Of a film, in seconds.
    var length: Double?
    var isCloudOnly = false

    /// To notice that the file is another one now.
    var changed = Date.distantPast
    /// The longest side that was asked for.
    var side = 0

    var cost: Int { image.map { $0.bytesPerRow * $0.height } ?? 0 }

    /// "2400 × 1520"
    var dimensions: String? { size.map { "\(Int($0.width)) \u{D7} \(Int($0.height))" } }

    /// "0:18"
    var time: String? {
        guard let length, length.isFinite, length >= 0 else { return nil }
        let seconds = Int(length.rounded())
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60) : String(format: "%d:%02d", minutes, seconds % 60)
    }
}

/// One to be made, away from the main thread.
struct SmallPictureJob: Sendable {
    var path: String
    var name: String
    var isFolder: Bool
    /// The longest side in pixels.
    var side: Int
    /// The one there is, which stays when the file is still the same.
    var known: SmallPicture?
    var isCloudOnly: @Sendable (String, ItemFacts) -> Bool

    /// Nil when nothing changed.
    func run() async -> SmallPicture? {
        guard let facts = ItemFacts.read(path) else { return SmallPicture(side: side) }
        let isAway = isCloudOnly(name, facts)
        if let known, known.changed == facts.changed, known.bytes == facts.size, known.isCloudOnly == isAway, known.side >= side { return nil }
        var small = SmallPicture(bytes: facts.size, isCloudOnly: isAway, changed: facts.changed, side: side)
        // Reading it would download it.
        if isAway { return small }
        if isFolder || IndexRules.isPackage(name) {
            (small.image, small.isIcon) = (Self.icon(path), true)
            return small
        }
        switch PictureGrid.sort(of: name) {
        case .picture: (small.image, small.size) = withDownloads(allowed: false) { autoreleasepool { picture() } }
        case .film: (small.image, small.size, small.length) = await film()
        case .other: break
        }
        return small
    }

    private static func icon(_ path: String) -> CGImage? {
        autoreleasepool {
            var frame = NSRect(x: 0, y: 0, width: 168, height: 168)
            return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &frame, context: nil, hints: nil)
        }
    }

    private func picture() -> (CGImage?, CGSize?) {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0 else { return drawing() }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return drawing() }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let (width, height) = (facts?[kCGImagePropertyPixelWidth] as? Int ?? image.width, facts?[kCGImagePropertyPixelHeight] as? Int ?? image.height)
        // Taken with the camera on its side.
        let isTurned = (facts?[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return (image, isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
    }

    /// An SVG has no pixels of its own.
    private func drawing() -> (CGImage?, CGSize?) {
        guard (name as NSString).pathExtension.lowercased() == "svg", let image = NSImage(contentsOfFile: path), image.size.width > 0, image.size.height > 0 else { return (nil, nil) }
        let scale = CGFloat(side) / max(image.size.width, image.size.height)
        var frame = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        return (image.cgImage(forProposedRect: &frame, context: nil, hints: nil), image.size)
    }

    private func film() async -> (CGImage?, CGSize?, Double?) {
        let asset = AVURLAsset(url: URL(filePath: path))
        let length = (try? await asset.load(.duration)).map(\.seconds)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        // The very first is often black.
        let time = CMTime(seconds: min((length ?? 0) / 3, 1), preferredTimescale: 600)
        let image = try? await generator.image(at: time).image
        var size: CGSize?
        if let track = try? await asset.loadTracks(withMediaType: .video).first, let (natural, turn) = try? await track.load(.naturalSize, .preferredTransform) {
            let turned = natural.applying(turn)
            size = CGSize(width: abs(turned.width), height: abs(turned.height))
        }
        return (image, size, length)
    }
}
