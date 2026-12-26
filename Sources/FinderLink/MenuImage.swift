import AppKit

/// Pictures for Finder's menu, drawn at the one size it shows. Finder gets them as plain bitmaps: an app icon as it comes
/// holds every size up to 1,024 points, tens of megabytes, and Finder shows its menu without us before that arrives.
public enum MenuImage {
    private static let points = 16, pixels = 32

    /// An app's icon, to be sent along with an entry.
    public static func icon(_ icon: NSImage) -> Data? { draw(icon, tint: nil)?.representation(using: .png, properties: [:]) }

    /// Finder does not learn that a symbol should take the menu's colour, so it is drawn in it.
    public static func symbol(_ name: String, isDark: Bool) -> NSImage? {
        let style = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style),
            let bitmap = draw(symbol, tint: isDark ? .white : .black) else { return nil }
        return image(bitmap)
    }

    private static func image(_ bitmap: NSBitmapImageRep) -> NSImage {
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }

    /// Centred, in its own shape.
    private static func draw(_ picture: NSImage, tint: NSColor?) -> NSBitmapImageRep? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let side = CGFloat(points), scale = min(side / max(picture.size.width, 1), side / max(picture.size.height, 1), tint == nil ? .infinity : 1)
        let size = NSSize(width: picture.size.width * scale, height: picture.size.height * scale)
        bitmap.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        picture.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        if let tint {
            tint.set()
            NSRect(x: 0, y: 0, width: side, height: side).fill(using: .sourceAtop)
        }
        return bitmap
    }
}
