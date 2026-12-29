import WhippetCore
import SwiftUI

/// The home of a project: its name and where Git has it, then the files changed last, its scripts and its latest commits.
struct ProjectHome: View {
    let model: PreviewModel
    let icon: CGImage?

    /// For scrolling to where the keyboard is.
    static func id(_ place: Int) -> String { "home:\(place)" }

    var body: some View {
        let home = model.project, items = home.items
        VStack(alignment: .leading, spacing: 0) {
            title(items)
            ForEach(Array(items.enumerated()), id: \.offset) { place, item in
                line(item, place, items).id(Self.id(place)).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.15), value: items.count)
    }

    private var name: String { model.row?.name ?? "" }

    private func title(_ items: [ProjectOverview.Item]) -> some View {
        let words = model.gitWords
        return HStack(spacing: 10) {
            Group {
                if let icon { Image(decorative: icon, scale: 1).resizable().interpolation(.high) } else { Color.clear }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 21, weight: .semibold)).tracking(-0.25).lineLimit(1).truncationMode(.middle).help(name).accessibilityAddTraits(.isHeader)
                // There at once, so that nothing moves when Git answers.
                if case .project(_, _, _, true) = model.content {
                    words.enumerated().reduce(Text(words.isEmpty ? " " : "")) { line, word in
                        Text("\(line)\(Text((word.offset == 0 ? "" : "\u{2003}") + word.element.text).foregroundStyle(word.element.tone == .quiet ? Theme.text2 : Theme.git(word.element.tone)))")
                    }
                    .font(.system(size: 13)).lineLimit(2).truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            if !items.isEmpty, !model.isFocused {
                HStack(spacing: 3) {
                    KeyCap(text: "⇧", small: true)
                    KeyCap(text: "⇥", small: true)
                }
                .help("Go through these with the keyboard")
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
    }

    @ViewBuilder
    private func line(_ item: ProjectOverview.Item, _ place: Int, _ items: [ProjectOverview.Item]) -> some View {
        let isOn = model.isFocused && model.spot == place
        // Every other row of a group, from its first.
        let isStriped = (place - (items[..<place].lastIndex { $0.isHeading } ?? 0)) % 2 == 1
        switch item {
        case .heading(let group):
            HomeHeading(title: group.title, key: group == .scripts ? "E" : group == .history && model.row.map(model.isOnKey) == true ? "T" : nil, isOn: isOn) { model.openItem(item) }
        case .file(let file):
            HomeRow(isStriped: isStriped, isOn: isOn, help: file.path) { model.openItem(item) } content: {
                Image(nsImage: Icons.cached(file.path) ?? Icons.byType(name: file.name, isFolder: false)).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
                Text(file.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(file.folder).font(.system(size: 12.5)).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.head)
                Spacer(minLength: 8)
                when(file.when)
            }
        case .script(let row):
            if let script = row.script {
                let words = script.words, place = script.script.depth > 0 ? script.script.place : ""
                let said = [place, script.script.summary].first { !$0.isEmpty } ?? ""
                HomeRow(isStriped: isStriped, isOn: isOn, help: script.script.command(words)) { model.openItem(item) } content: {
                    PromptSign().foregroundStyle(Theme.text2).frame(width: 16)
                    // What it is run with is never left unsaid.
                    Text(words.isEmpty ? row.name : row.name + " " + words).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(said).font(.system(size: 12.5)).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    when(script.when)
                }
            }
        case .commit(let commit):
            HomeRow(isStriped: isStriped, isOn: isOn, help: commit.subject) { model.openItem(item) } content: {
                CommitWords(words: commit.subject).fontWeight(.medium).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                when(commit.when)
            }
        }
    }

    private func when(_ words: String) -> some View {
        Text(words).font(.system(size: 12.5)).foregroundStyle(Theme.text3).monospacedDigit().lineLimit(1).fixedSize()
    }
}

/// The name of a group, which leads to all of it.
private struct HomeHeading: View {
    let title: String
    let key: String?
    let isOn: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                Spacer(minLength: 8)
                if let key {
                    HStack(spacing: 3) {
                        KeyCap(text: "⌘", small: true)
                        KeyCap(text: key, small: true)
                    }
                    .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isOn || isHovered ? Theme.text : Theme.text3)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(isOn || isHovered ? Theme.highlight : .clear, in: shape)
            .overlay { if isOn { shape.strokeBorder(Theme.accentText, lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .padding(.top, 8)
        .padding(.bottom, 2)
        .accessibilityLabel("\(title), all of them")
        .accessibilityAddTraits(isOn ? [.isHeader, .isSelected] : .isHeader)
    }
}

private struct HomeRow<Content: View>: View {
    let isStriped: Bool
    let isOn: Bool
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
                .background(isOn || isHovered ? Theme.highlight : isStriped ? Theme.stripe : .clear, in: shape)
                .overlay { if isOn { shape.strokeBorder(Theme.accentText, lineWidth: 1.5) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
