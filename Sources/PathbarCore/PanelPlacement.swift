import CoreGraphics

/// Where the panel goes and how large it is. Placing, clamping and the lines come from Apropos, so both feel the same.
/// Coordinates are AppKit's: the origin is at the bottom left.
public enum PanelPlacement {
    /// Where the panel is when it opens.
    public enum Mode: String, CaseIterable, Sendable {
        case remember, centered, underMenuBar
    }

    /// A place as fractions of a screen's usable area: the panel's middle, and its top edge from the bottom. Fractions
    /// keep it in the same place when a display changes resolution.
    public struct Anchor: Codable, Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
    }

    /// The result is always whole on the screen.
    public static func frame(in screen: CGRect, size: CGSize, mode: Mode, anchor: Anchor?) -> CGRect {
        let x = screen.midX - size.width / 2
        let frame = switch mode {
        case .underMenuBar: CGRect(x: x, y: screen.maxY - 12 - size.height, width: size.width, height: size.height)
        case .remember where anchor != nil:
            CGRect(
                x: screen.minX + screen.width * anchor!.x - size.width / 2, y: screen.minY + screen.height * anchor!.y - size.height,
                width: size.width, height: size.height)
        // A little above the true middle, which is where a centred thing looks centred.
        case .centered, .remember: CGRect(x: x, y: screen.maxY - screen.height * 0.46 - size.height / 2, width: size.width, height: size.height)
        }
        return clamp(CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width, height: frame.height), to: screen)
    }

    public static func anchor(for frame: CGRect, in screen: CGRect) -> Anchor {
        Anchor(x: Double((frame.midX - screen.minX) / max(screen.width, 1)), y: Double((frame.maxY - screen.minY) / max(screen.height, 1)))
    }

    /// Moves `frame` the least needed to lie on the screen.
    public static func clamp(_ frame: CGRect, to screen: CGRect) -> CGRect {
        var result = frame
        if result.maxX > screen.maxX { result.origin.x = screen.maxX - result.width }
        if result.minX < screen.minX { result.origin.x = screen.minX }
        if result.minY < screen.minY { result.origin.y = screen.minY }
        if result.maxY > screen.maxY { result.origin.y = screen.maxY - result.height }
        return result
    }

    /// A line shown while dragging: an edge of the panel's home place, bright while the panel is on it.
    public struct Guide: Equatable, Sendable {
        public enum Axis: Sendable { case vertical, horizontal }
        public let axis: Axis
        /// The x of a vertical line, or the y of a horizontal one.
        public let position: CGFloat
        public let isActive: Bool
    }

    /// Pulls the panel onto its home place when an edge comes close.
    public static func snap(_ frame: CGRect, in screen: CGRect, threshold: CGFloat = 12) -> (frame: CGRect, guides: [Guide]) {
        let home = Self.frame(in: screen, size: frame.size, mode: .centered, anchor: nil)
        var result = frame
        // Both sides are as far away, since the sizes are the same.
        let (across, up) = (home.minX - frame.minX, home.maxY - frame.maxY)
        let (isOnSide, isOnTop) = (abs(across) <= threshold, abs(up) <= threshold)
        if isOnSide { result.origin.x += across }
        if isOnTop { result.origin.y += up }
        return (result, [
            Guide(axis: .vertical, position: home.minX, isActive: isOnSide),
            Guide(axis: .vertical, position: home.maxX, isActive: isOnSide),
            Guide(axis: .horizontal, position: home.maxY, isActive: isOnTop),
        ])
    }

    // MARK: Size

    public static func normal(preview: Bool) -> CGSize { preview ? CGSize(width: 980, height: 560) : CGSize(width: 680, height: 460) }
    public static func smallest(preview: Bool) -> CGSize { CGSize(width: preview ? 760 : 520, height: 360) }

    /// Not too small to use, and never larger than the screen.
    public static func fit(_ size: CGSize, in screen: CGRect, preview: Bool) -> CGSize {
        let least = smallest(preview: preview)
        return CGSize(width: min(max(size.width, least.width), screen.width).rounded(), height: min(max(size.height, least.height), screen.height).rounded())
    }

    public struct Edges: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), top = Edges(rawValue: 4), bottom = Edges(rawValue: 8)
    }

    /// `start` with some edges moved. The others stay where they are.
    public static func resize(_ start: CGRect, edges: Edges, by change: CGSize, in screen: CGRect, preview: Bool) -> CGRect {
        let least = smallest(preview: preview)
        var (left, right, bottom, top) = (start.minX, start.maxX, start.minY, start.maxY)
        if edges.contains(.left) { left = max(min(left + change.width, right - least.width), screen.minX) }
        if edges.contains(.right) { right = min(max(right + change.width, left + least.width), screen.maxX) }
        if edges.contains(.bottom) { bottom = max(min(bottom + change.height, top - least.height), screen.minY) }
        if edges.contains(.top) { top = min(max(top + change.height, bottom + least.height), screen.maxY) }
        return CGRect(x: left.rounded(), y: bottom.rounded(), width: (right - left).rounded(), height: (top - bottom).rounded())
    }

    /// How wide the list is beside the preview.
    public static func listWidth(_ wanted: CGFloat, in width: CGFloat) -> CGFloat { max(min(wanted, width - 280), 300).rounded() }
}
