import AppKit
import Testing
@testable import FinderLink

@Suite struct MenuImages {
    /// Finder gets every picture as TIFF, and shows its menu without us when that takes too long.
    @Test func appIconsAreSmall() throws {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
        let data = try #require(MenuImage.icon(icon))
        #expect(data.count < 10_000)
        let image = try #require(NSImage(data: data))
        #expect(try #require(image.tiffRepresentation).count < 20_000)
        #expect(image.size == NSSize(width: 16, height: 16))
    }

    /// The colour has to be in the picture: that it is a template does not reach Finder.
    @Test func symbolsHaveTheColourOfTheMenu() throws {
        for (isDark, range) in [(true, 0.8...1.0), (false, 0.0...0.2)] {
            let image = try #require(MenuImage.symbol("doc.badge.plus", isDark: isDark))
            let data = try #require(image.tiffRepresentation), bitmap = try #require(NSBitmapImageRep(data: data))
            #expect(data.count < 20_000 && image.size == NSSize(width: 16, height: 16) && bitmap.pixelsWide == 32)
            let solid = (0..<32).flatMap { x in (0..<32).compactMap { bitmap.colorAt(x: x, y: $0) } }.filter { $0.alphaComponent > 0.7 }
            #expect(solid.count > 20 && solid.allSatisfy { range.contains(Double($0.redComponent)) })
        }
        #expect(MenuImage.symbol("no.such.symbol", isDark: true) == nil)
    }
}
