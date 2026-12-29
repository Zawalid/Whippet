import AppKit
import WhippetCore
import SwiftUI

/// Colours and sizes, taken from Apropos so the two apps read as one family: green-tinted glass, neutral selection and
/// one mint accent (deep emerald in light mode) used sparingly.
enum Theme {
    static let panelRadius: CGFloat = 24
    static let rowRadius: CGFloat = 10
    static let iconSize: CGFloat = 24
    static let rowHeight: CGFloat = 38
    /// A row with the line that says it.
    static let insideHeight: CGFloat = 56
    static let sectionHeight: CGFloat = 30
    /// The switch above a list by size, with the room around it.
    static let viewsHeight: CGFloat = 44
    /// What is free at the end of the list, so its last row can stand clear of the footer that floats over it.
    static let footerInset: CGFloat = 66
    static let footerHeight: CGFloat = 36

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            })
    }

    private static func rgba(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> NSColor {
        NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }

    // MARK: Text

    static let text = adaptive(light: rgba(18, 28, 24, 1), dark: rgba(242, 245, 243, 1))
    static let text2 = adaptive(light: rgba(18, 28, 24, 0.68), dark: rgba(242, 245, 243, 0.64))
    static let text3 = adaptive(light: rgba(18, 28, 24, 0.54), dark: rgba(242, 245, 243, 0.46))

    // MARK: Accent

    /// The accent as text or an icon.
    static let accentText = adaptive(light: rgba(10, 107, 80, 1), dark: rgba(140, 242, 204, 1))
    /// The fill of the primary button, carrying `accentInk`.
    static let accent = adaptive(light: rgba(10, 107, 80, 1), dark: rgba(140, 242, 204, 1))
    static let accentInk = adaptive(light: rgba(244, 251, 248, 1), dark: rgba(11, 16, 15, 1))
    static let accentSoft = adaptive(light: rgba(10, 107, 80, 0.13), dark: rgba(140, 242, 204, 0.16))

    /// Behind what was found inside a file, except the one that is shown.
    static let found = adaptive(light: rgba(10, 107, 80, 0.17), dark: rgba(140, 242, 204, 0.22))
    /// Around words in a picture, which can be of any colour.
    static let onPicture = Color(nsColor: rgba(20, 168, 122, 1))

    static let cautionText = adaptive(light: rgba(160, 74, 8, 1), dark: NSColor.systemOrange)
    /// Throwing away.
    static let dangerText = adaptive(light: rgba(179, 48, 28, 1), dark: rgba(255, 138, 122, 1))

    // MARK: Git

    /// Not committed yet.
    static let changedText = codeString
    static let added = adaptive(light: rgba(10, 107, 80, 0.11), dark: rgba(140, 242, 204, 0.13))
    static let removed = adaptive(light: rgba(179, 48, 28, 0.09), dark: rgba(255, 138, 122, 0.13))

    static func git(_ tone: GitMark.Tone) -> Color {
        switch tone {
        case .quiet: text3
        case .changed: changedText
        case .new: accentText
        case .conflict: dangerText
        }
    }

    // MARK: Code

    private static let codeWord = adaptive(light: rgba(168, 25, 90, 1), dark: rgba(255, 143, 182, 1))
    private static let codeNumber = adaptive(light: rgba(19, 97, 160, 1), dark: rgba(143, 208, 255, 1))
    private static let codeString = adaptive(light: rgba(154, 77, 0, 1), dark: rgba(255, 197, 138, 1))

    static func code(_ kind: CodeColors.Kind) -> NSColor {
        switch kind {
        case .comment: NSColor(text3)
        case .string: NSColor(codeString)
        case .number: NSColor(codeNumber)
        case .keyword: NSColor(codeWord)
        }
    }

    // MARK: Surfaces

    static let glassTint = adaptive(light: rgba(247, 249, 248, 0.66), dark: rgba(26, 29, 28, 0.62))
    /// A whisper of fill for the small glass controls floating over the list, so they read as glass and not as pills.
    static let floatFill = adaptive(light: rgba(255, 255, 255, 0.18), dark: rgba(255, 255, 255, 0.04))
    /// Under the action list, which lies over text.
    static let menuFill = adaptive(light: rgba(250, 252, 251, 0.98), dark: rgba(30, 35, 33, 0.98))
    /// The rim of a glass surface: a lit edge at the top left that fades along the sides and catches a little light again
    /// at the bottom, so the panel looks cut from glass and not drawn with a line.
    static let rimLit = adaptive(light: rgba(255, 255, 255, 0.95), dark: rgba(255, 255, 255, 0.42))
    static let rimSide = adaptive(light: rgba(0, 0, 0, 0.10), dark: rgba(255, 255, 255, 0.11))
    static let rimBottom = adaptive(light: rgba(0, 0, 0, 0.12), dark: rgba(255, 255, 255, 0.17))
    static let rimInner = adaptive(light: rgba(255, 255, 255, 0.8), dark: rgba(255, 255, 255, 0.05))
    static let highlight = adaptive(light: rgba(0, 0, 0, 0.06), dark: rgba(255, 255, 255, 0.09))
    static let chip = adaptive(light: rgba(0, 0, 0, 0.05), dark: rgba(255, 255, 255, 0.07))
    static let keyEdge = adaptive(light: rgba(0, 0, 0, 0.18), dark: rgba(255, 255, 255, 0.2))
    /// Under text and pages in the preview.
    static let well = adaptive(light: rgba(0, 0, 0, 0.045), dark: rgba(0, 0, 0, 0.24))
    /// Every other line of a table.
    static let stripe = adaptive(light: rgba(0, 0, 0, 0.03), dark: rgba(255, 255, 255, 0.035))
    static let hairline = adaptive(light: rgba(0, 0, 0, 0.11), dark: rgba(255, 255, 255, 0.11))
    static let divider = adaptive(light: rgba(0, 0, 0, 0.07), dark: rgba(255, 255, 255, 0.07))
}
