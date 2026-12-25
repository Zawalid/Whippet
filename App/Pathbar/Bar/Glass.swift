import SwiftUI

/// Colours from the mockup, for both appearances.
enum Theme {
    static let text = dynamic(dark: (244, 247, 246, 1), light: (20, 26, 24, 1))
    static let dim = dynamic(dark: (235, 245, 240, 0.52), light: (20, 35, 30, 0.52))
    static let line = dynamic(dark: (255, 255, 255, 0.10), light: (10, 30, 20, 0.10))
    static let fill = dynamic(dark: (255, 255, 255, 0.075), light: (20, 40, 30, 0.065))
    static let glass = dynamic(dark: (16, 28, 26, 0.50), light: (244, 249, 247, 0.58))
    static let mint = dynamic(dark: (164, 240, 207, 1), light: (31, 107, 80, 1))
    static let onMint = dynamic(dark: (12, 36, 26, 1), light: (255, 255, 255, 1))
    static let selection = NSColor(srgbRed: 120 / 255, green: 220 / 255, blue: 180 / 255, alpha: 0.28)
    static let rimLit = dynamic(dark: (255, 255, 255, 0.30), light: (255, 255, 255, 0.90))
    static let rimSide = dynamic(dark: (255, 255, 255, 0.13), light: (10, 30, 20, 0.14))

    private static func dynamic(dark: (Int, Int, Int, Double), light: (Int, Int, Int, Double)) -> Color {
        Color(nsColor: nsColor(dark: dark, light: light))
    }

    static func nsColor(dark: (Int, Int, Int, Double), light: (Int, Int, Int, Double)) -> NSColor {
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: c.3)
        }
    }
}

extension View {
    /// Liquid Glass with the mockup's tint and a hairline whose top edge catches light.
    func pathbarGlass(radius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background { Color.clear.glassEffect(.regular.tint(Theme.glass), in: shape) }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [Theme.rimLit, Theme.rimSide, Theme.rimSide], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
    }
}

struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys.indices, id: \.self) { index in
                Text(keys[index])
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line) }
            }
        }
    }
}
