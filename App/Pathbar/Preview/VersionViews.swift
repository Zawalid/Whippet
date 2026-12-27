import PathbarCore
import SwiftUI

/// The words of a commit, with what only says which kind of change it is in a dimmer colour.
struct CommitWords: View {
    let words: String

    var body: some View {
        let start = GitVersion.start(of: words)
        Text("\(Text(start).foregroundStyle(Theme.text3))\(Text(words.dropFirst(start.count)))")
    }
}

/// The last versions of the file shown, and the way to all of them.
struct HistoryPart: View {
    let history: GitHistory
    let open: (String?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(history.versions.prefix(2).enumerated()), id: \.offset) { index, version in
                HistoryLine(isStriped: index == 0, help: "Show this version") { open(version.hash) } content: {
                    CommitWords(words: version.subject).fontWeight(.medium).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(DateGroups.day(version.date)).font(.system(size: 12.5)).foregroundStyle(Theme.text3).fixedSize()
                }
            }
            HistoryLine(isStriped: history.versions.count > 1, help: "All versions of this file (⌘T)") { open(nil) } content: {
                Image(systemName: HistoryButton.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text2).frame(width: 16)
                Text(history.versions.count == 1 ? "The only version" : "All \(history.count)").fontWeight(.medium)
                Spacer(minLength: 8)
                HStack(spacing: 3) {
                    KeyCap(text: "⌘", small: true)
                    KeyCap(text: "T", small: true)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

private struct HistoryLine<Content: View>: View {
    let isStriped: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 9) { content }
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(isHovered ? Theme.highlight : isStriped ? Theme.stripe : .clear, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

/// In the top bar of a project. Lit while a history is shown, and then goes back to the files.
struct HistoryButton: View {
    static let symbol = "clock.arrow.circlepath"
    let isOn: Bool
    /// What is highlighted has none. Pressing it says so.
    var isDimmed = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol).font(.system(size: 14, weight: .medium))
                Text("History").font(.system(size: 14)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(isOn ? Theme.accentText : isDimmed ? Theme.text3 : Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOn ? "Back to the files (⌘T)" : isDimmed ? "Highlight a file to see its versions (⌘T)" : "All versions of this file (⌘T)")
        .accessibilityLabel("History")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What a version says it is, and the ways to look at it.
struct VersionHead: View {
    let shown: VersionShown
    let look: (VersionLook) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CommitWords(words: shown.sheet.title).font(.system(size: 21, weight: .semibold)).tracking(-0.25).lineSpacing(1).lineLimit(4).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true).help(shown.sheet.title).accessibilityAddTraits(.isHeader)
            Text(shown.sheet.said).font(.system(size: 13.5)).foregroundStyle(Theme.text2).lineLimit(2).truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        if shown.hasLooks { LookSwitch(chosen: shown.look, choose: look).padding(.bottom, 10) }
    }
}

/// Three ways, each as wide as the others.
private struct LookSwitch: View {
    let chosen: VersionLook
    let choose: (VersionLook) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(VersionLook.allCases, id: \.self) { look in
                let isOn = look == chosen, shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                Button { choose(look) } label: {
                    Text(look.title).font(.system(size: 12.5, weight: isOn ? .medium : .regular)).lineLimit(1)
                        .foregroundStyle(isOn ? Theme.text : Theme.text2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(isOn ? Theme.highlight : .clear, in: shape)
                        .overlay { if isOn { shape.strokeBorder(Theme.keyEdge, lineWidth: 0.5) } }
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 32)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .help("The next one with ⌘G")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ways to look at it")
    }
}

/// Then and now, beside each other.
struct VersionPictures: View {
    let pictures: [VersionShown.Picture]

    var body: some View {
        HStack(spacing: 18) {
            ForEach(Array(pictures.enumerated()), id: \.offset) { _, picture in
                VStack(spacing: 10) {
                    // A small one is not blown up.
                    Image(decorative: picture.image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(maxWidth: min(CGFloat(picture.image.width), 172), maxHeight: min(CGFloat(picture.image.height), 172))
                        .frame(width: 172, height: 172)
                    Text(picture.words).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.text2).lineLimit(1).fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
