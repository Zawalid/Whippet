import SwiftUI

/// Opening and closing have no motion, since the panel is used all day. It is kept for what explains a change: the
/// highlight moving.
enum Motion {
    /// Fast start, long gentle settle.
    static func easeOut(_ duration: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: duration) }
    static let selection = easeOut(0.16)
}
