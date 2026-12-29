import AppKit
import WhippetCore

/// A Markdown file as it reads, for the same view that shows code.
enum MarkdownPage {
    /// Longer ones are shown as plain text: making a page of them takes too long.
    static let longest = 200_000

    static func make(_ text: String) -> NSAttributedString {
        let page = NSMutableAttributedString()
        for block in MarkdownBlock.read(text) {
            if page.length > 0 { page.append(NSAttributedString(string: "\n")) }
            page.append(part(block, isFirst: page.length == 0))
        }
        return page
    }

    private static func part(_ block: MarkdownBlock, isFirst: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.18
        style.paragraphSpacing = 8
        var (size, weight, color): (CGFloat, NSFont.Weight, NSColor) = (13.5, .regular, NSColor(Theme.text))
        var mark: (String, NSColor)?
        switch block.kind {
        case .heading(let level):
            (size, weight) = ([20, 17, 15][min(level, 3) - 1], .semibold)
            style.paragraphSpacingBefore = isFirst ? 0 : 10
        case .quote:
            color = NSColor(Theme.text2)
            (style.headIndent, style.firstLineHeadIndent) = (16, 16)
        case .item(let sign): mark = (sign, NSColor(Theme.text3))
        case .task(let isDone): mark = isDone ? ("\u{2713}", NSColor(Theme.accentText)) : ("\u{25A1}", NSColor(Theme.text3))
        case .rule: return NSAttributedString(string: "\u{2014}\u{2014}\u{2014}", attributes: [.foregroundColor: NSColor(Theme.text3), .font: NSFont.systemFont(ofSize: 13.5), .paragraphStyle: style])
        case .code:
            (style.headIndent, style.firstLineHeadIndent, style.paragraphSpacing) = (12, 12, 0)
            return NSAttributedString(string: block.text, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor(Theme.text2), .paragraphStyle: style,
            ])
        case .text: break
        }
        let left = CGFloat(min(block.depth, 6)) * 20
        let text = NSMutableAttributedString()
        if let mark {
            let end = left + 22
            style.paragraphSpacing = 4
            (style.firstLineHeadIndent, style.headIndent, style.tabStops) = (left, end, [NSTextTab(textAlignment: .left, location: end)])
            text.append(NSAttributedString(string: mark.0 + "\t", attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: mark.1]))
        } else if left > 0 {
            (style.firstLineHeadIndent, style.headIndent) = (left, left)
        }
        text.append(words(block.text, size, weight, color))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    /// Bold, slanted, code and links inside a line.
    private static func words(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        // Most lines have none of it, and reading them costs more than everything else here.
        let isPlain = !text.contains { "*_`[<~\\&!".contains($0) }
        guard !isPlain, let read = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        }
        for run in read.runs {
            let intent = run.inlinePresentationIntent ?? []
            var font = intent.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size - 1, weight: .regular)
                : NSFont.systemFont(ofSize: size, weight: intent.contains(.stronglyEmphasized) ? .semibold : weight)
            if intent.contains(.emphasized) { font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: run.link == nil ? color : NSColor(Theme.accentText)]
            if intent.contains(.code) { attributes[.backgroundColor] = NSColor(Theme.stripe) }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string: String(read[run.range].characters), attributes: attributes))
        }
        return result
    }
}
