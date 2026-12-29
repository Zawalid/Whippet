import WhippetCore
import SwiftUI

/// The words of a commit, with what only says which kind of change it is in a dimmer colour.
struct CommitWords: View {
    let words: String
    /// False for the name of a file.
    var hasKind = true

    var body: some View {
        let start = hasKind ? GitVersion.start(of: words) : ""
        Text("\(Text(start).foregroundStyle(Theme.text3))\(Text(words.dropFirst(start.count)))")
    }
}

/// The last versions of the file shown, or the last commits of the folder, and the way to all of them.
struct HistoryPart: View {
    struct Line {
        var hash: String
        var words: String
        var date: Date
    }

    let lines: [Line]
    let all: String
    let help: String
    /// The key shows the same.
    let hasKey: Bool
    let open: (String?) -> Void

    init(_ history: GitHistory, hasKey: Bool, open: @escaping (String?) -> Void) {
        lines = history.versions.prefix(2).map { Line(hash: $0.hash, words: $0.subject, date: $0.date) }
        (all, help) = (history.versions.count == 1 ? "The only version" : "All \(history.count)", "All versions of this file")
        (self.hasKey, self.open) = (hasKey, open)
    }

    init(_ log: GitLog, hasKey: Bool, open: @escaping (String?) -> Void) {
        lines = log.steps.prefix(2).map { Line(hash: $0.hash, words: $0.subject, date: $0.date) }
        (all, help) = (log.steps.count == 1 ? "The only commit" : "All \(log.count)", "All commits that changed something here")
        (self.hasKey, self.open) = (hasKey, open)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HistoryLine(isStriped: index == 0, help: "Show this one") { open(line.hash) } content: {
                    CommitWords(words: line.words).fontWeight(.medium).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(DateGroups.day(line.date)).font(.system(size: 12.5)).foregroundStyle(Theme.text3).fixedSize()
                }
            }
            HistoryLine(isStriped: lines.count > 1, help: help + (hasKey ? " (⌘T)" : "")) { open(nil) } content: {
                Image(systemName: HistoryButton.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text2).frame(width: 16)
                Text(all).fontWeight(.medium)
                Spacer(minLength: 8)
                if hasKey {
                    HStack(spacing: 3) {
                        KeyCap(text: "⌘", small: true)
                        KeyCap(text: "T", small: true)
                    }
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

/// What a commit says and did. A click on a file goes to it.
struct CommitView: View {
    let sheet: CommitSheet
    let open: (String?) -> Void
    /// Which one all words were asked for.
    @State private var whole: String?

    var body: some View {
        let start = whole == sheet.hash ? nil : sheet.start
        VStack(alignment: .leading, spacing: 0) {
            VersionTitle(title: sheet.title, said: sheet.said)
            if !sheet.words.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array((start ?? sheet.words).enumerated()), id: \.offset) { Text($0.element).fixedSize(horizontal: false, vertical: true) }
                }
                .font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.text2)
                .padding(.horizontal, 10).padding(.bottom, 4)
                .textSelection(.enabled)
            }
            if start != nil {
                HistoryLine(isStriped: false, help: "All that was written about it") { whole = sheet.hash } content: {
                    Text("Read all of it").fontWeight(.medium)
                    Spacer(minLength: 8)
                }
            }
            PreviewHeading(text: sheet.count)
            ForEach(Array(sheet.files.enumerated()), id: \.offset) { index, row in
                HistoryLine(isStriped: index.isMultiple(of: 2), help: row.name) { open(row.path) } content: {
                    let place = (row.version?.said ?? "")
                    Text(row.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    Text(place).font(.system(size: 12.5)).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.head)
                    Spacer(minLength: 8)
                    LineCounts(added: row.version?.added, removed: row.version?.removed)
                }
            }
            if sheet.hasMore {
                HistoryLine(isStriped: sheet.files.count.isMultiple(of: 2), help: "All files of this commit") { open(nil) } content: {
                    Text("All \(sheet.count)").fontWeight(.medium)
                    Spacer(minLength: 8)
                    KeyCap(text: "↩", small: true).accessibilityHidden(true)
                }
            }
        }
    }
}

/// How many lines came and went.
private struct LineCounts: View {
    let added: Int?
    let removed: Int?

    var body: some View {
        HStack(spacing: 7) {
            if let added, added > 0 { Text("+\(added.formatted())").foregroundStyle(Theme.git(.new)).accessibilityLabel("\(added) lines added") }
            if let removed, removed > 0 { Text("\u{2212}\(removed.formatted())").foregroundStyle(Theme.dangerText).accessibilityLabel("\(removed) lines removed") }
        }
        .font(.system(size: 12.5)).monospacedDigit().fixedSize()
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
    /// What it is about.
    var name: String?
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
        .help(isOn ? "Back to the files (⌘T)" : isDimmed ? "This was never committed (⌘T)" : "The history of \(name ?? "this") (⌘T)")
        .accessibilityLabel("History")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Beside the lit one, where only a part of a project is shown.
struct WholeHistoryButton: View {
    let project: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text("All of \(project)").font(.system(size: 14)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 190).fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(Theme.text2)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(isHovered ? Theme.highlight : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("The history of the whole project")
    }
}

/// The large words above, and what is known under them.
private struct VersionTitle: View {
    let title: String
    let said: String
    var hasKind = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CommitWords(words: title, hasKind: hasKind).font(.system(size: 21, weight: .semibold)).tracking(-0.25).lineSpacing(1).lineLimit(4).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true).help(title).accessibilityAddTraits(.isHeader)
            Text(said).font(.system(size: 13.5)).foregroundStyle(Theme.text2).lineLimit(2).truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What a version says it is, and the ways to look at it.
struct VersionHead: View {
    let shown: VersionShown
    let look: (VersionLook) -> Void

    var body: some View {
        VersionTitle(title: shown.sheet.title, said: shown.sheet.said, hasKind: !shown.sheet.isOneOfMany)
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
