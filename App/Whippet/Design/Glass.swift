import AppKit
import SwiftUI

/// The glass look, from Apropos.
extension View {
    /// A glass surface in `shape`: material, the tint, a hairline whose top edge catches light, and no fill
    /// outside the shape.
    func glassSurface<S: InsettableShape>(in shape: S, tinted: Bool = true) -> some View {
        modifier(GlassSurface(shape: shape, tinted: tinted))
    }
}

private struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tinted: Bool

    func body(content: Content) -> some View {
        content
            .background { backing }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Theme.rimLit, location: 0),
                            .init(color: Theme.rimSide, location: 0.32),
                            .init(color: Theme.rimSide, location: 0.7),
                            .init(color: Theme.rimBottom, location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.15)
            }
            // A second, fainter line just inside the first: the edge of the glass catching light from within.
            .overlay {
                shape.inset(by: 1.5).strokeBorder(
                    LinearGradient(
                        colors: [Theme.rimInner, .clear, .clear], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
    }

    private var backing: some View {
        Color.clear.glassEffect(tinted ? .regular.tint(Theme.glassTint) : .regular, in: shape)
    }
}

/// A keyboard focus ring in the accent, drawn only while the view has focus.
private struct FocusRing<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused { shape.stroke(Theme.accentText, lineWidth: 2).padding(-2) }
        }
    }
}

extension View {
    func focusRing<S: Shape>(_ shape: S) -> some View {
        modifier(FocusRing(shape: shape))
    }
}
