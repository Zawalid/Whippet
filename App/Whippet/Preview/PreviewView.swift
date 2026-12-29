import FileIndex
import Inside
import WhippetCore
import PDFKit
import SwiftUI

/// The side at the right: what the highlighted item holds, and its details below. While it has the keyboard, what it holds
/// fills all of it.
struct PreviewView: View {
    let model: PreviewModel
    /// All there is, down to the panel's edge.
    let height: CGFloat
    @State private var position = ScrollPosition(edge: .top)

    /// Its lines take all of the side. The home of a project only gets a highlight.
    private var isReading: Bool { model.isFocused && !model.isProject }

    var body: some View {
        ScrollViewReader { reader in
            pane.onChange(of: model.isFocused && model.isProject ? model.spot : -1) { _, spot in if spot >= 0 { reader.scrollTo(ProjectHome.id(spot), anchor: .center) } }
        }
    }

    private var pane: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                shown.frame(maxWidth: .infinity)
                if !isReading {
                    if case .folder(let items, let count, _) = model.content, !items.isEmpty {
                        PreviewHeading(text: "Inside")
                        FolderPreview(folder: model.row?.path ?? "", items: items, count: count, lines: 3 + max(Int((height - 498) / 30), 0))
                    }
                    if case .project(_, let items, let count, _) = model.content, !items.isEmpty, model.project.isWhole {
                        PreviewHeading(text: "Inside")
                        FolderPreview(folder: model.row?.path ?? "", items: items, count: count, lines: 3)
                    }
                    if case .script(let sheet) = model.content, !sheet.ways.isEmpty {
                        PreviewHeading(text: "Ways to call it")
                        ScriptWays(ways: sheet.ways)
                    }
                    if let history = model.fileHistory, let row = model.row {
                        PreviewHeading(text: "History")
                        HistoryPart(history, hasKey: model.isOnKey(row)) { model.openHistory(row, $0) }
                    }
                    if !model.isProject, let log = model.folderLog, let row = model.row {
                        PreviewHeading(text: "History")
                        HistoryPart(log, hasKey: model.isOnKey(row)) { model.openHistory(row, $0) }
                    }
                    // What is still coming above would push it down.
                    if !model.details.isEmpty, !model.isProject || model.project.isWhole {
                        PreviewHeading(text: model.heading)
                        DetailsTable(details: model.shownDetails)
                    }
                }
            }
            // Its side stays as wide with nothing in it, or the list would move to the middle.
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, isReading ? 0 : 76)
        }
        .onHover { if $0 { model.pointerCame() } }
        .scrollDisabled(isReading)
        .scrollPosition($position)
        .mask { FooterFade(isOn: !isReading) }
        .onChange(of: model.subject) { position.scrollTo(edge: .top) }
        .onChange(of: model.isFocused) { position.scrollTo(edge: .top) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.title.isEmpty ? "Preview" : "Preview of \(model.title)")
    }

    /// How much of the side each kind takes, from the drawing: 276 and 264 of 498 points.
    private var wellHeight: CGFloat { model.isFocused ? height - 4 - Theme.footerHeight - 26 : (height * 0.554).rounded() }
    private var heroHeight: CGFloat { (height * 0.53).rounded() }

    @ViewBuilder
    private var shown: some View {
        switch model.content {
        case .nothing: EmptyView()
        case .icon(let image): hero(LargeIcon(image: image, row: model.row, side: min(heroHeight - 60, 200)), heroHeight)
        case .text(let text, let starts, let wraps):
            let marks = if case .text(let ranges) = model.finds?.marks { ranges } else { [NSRange]() }
            well(TextPreview(text: text, lineStarts: starts, wraps: wraps, model: model, marks: marks, place: model.place))
                .overlay(alignment: .topTrailing) { if model.finds != nil { FindsButton(model: model) } else if model.hasChanges { ChangesButton(title: "Changes", model: model) } }
        case .changes(let text, let signs):
            well(TextPreview(text: text, lineStarts: [], signs: signs, wraps: false, model: model)).overlay(alignment: .topTrailing) { ChangesButton(title: "Whole file", model: model) }
        case .project(let icon, _, _, _): ProjectHome(model: model, icon: icon)
        case .picture(let image):
            let frames = if case .picture(let frames) = model.finds?.marks { frames } else { [CGRect]() }
            PicturePreview(image: image, frames: frames, shown: model.place).frame(height: heroHeight).overlay(alignment: .topTrailing) { FindsButton(model: model) }
        case .pdf(let document):
            let marks = if case .pages(let places) = model.finds?.marks { places } else { [PreviewFinds.PagePlace]() }
            well(PDFPreview(document: document, model: model, marks: marks, place: model.place).padding(.top, 8).padding(.horizontal, 10))
                .overlay(alignment: .topTrailing) {
                    if model.finds != nil {
                        FindsButton(model: model)
                    } else if let page = model.page {
                        Text(page).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 9).frame(height: 20).background(.black.opacity(0.62), in: Capsule()).padding(12)
                    }
                }
        case .folder(_, _, let icon): hero(LargeIcon(image: icon, row: model.row, side: 152), 178)
        case .archive(let list): ArchivePreview(list: list, room: heroHeight + 6)
        case .quickLook(let url): well(QuickLookPreview(url: url))
        case .cloud(let size): hero(CloudPreview(size: size, isDownloading: model.isDownloading) { model.download() }, heroHeight)
        case .space(let sheet, let icon):
            VStack(alignment: .leading, spacing: 0) {
                SpacePreview(sheet: sheet)
                if sheet.showsIcon { hero(LargeIcon(image: icon, row: model.row, side: 152), 178) }
            }
        case .script(let sheet): ScriptPreview(sheet: sheet)
        case .version(let shown): version(shown)
        case .commit(let sheet): CommitView(sheet: sheet) { model.openFile($0) }
        case .several(let rows, let icons): hero(StackPreview(rows: rows, icons: icons), heroHeight)
        }
    }

    /// While it has the keyboard its lines take all of the side.
    @ViewBuilder
    private func version(_ shown: VersionShown) -> some View {
        let height = model.isFocused ? wellHeight : (height * 0.506).rounded()
        VStack(spacing: 0) {
            if !model.isFocused { VersionHead(shown: shown, look: model.chooseLook) }
            switch shown.body {
            case .waiting: well(Color.clear, height)
            case .lines(let text, let signs): well(TextPreview(text: text, lineStarts: [], signs: signs, wraps: false, model: model), height)
            case .whole(let text, let starts, let added, let first, let wraps): well(TextPreview(text: text, lineStarts: starts, added: added, first: first, wraps: wraps, model: model), height)
            case .words(let words): well(Text(words).font(.system(size: 14)).foregroundStyle(Theme.text2), height)
            case .pictures(let pictures): well(VersionPictures(pictures: pictures), height)
            case .none: EmptyView()
            }
        }
    }

    private func well(_ content: some View, _ height: CGFloat? = nil) -> some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: height ?? wellHeight)
            .background(Theme.well)
            .clipShape(shape)
            .overlay { if model.isFocused { shape.strokeBorder(Theme.accentText, lineWidth: 1.5) } }
    }

    private func hero(_ content: some View, _ height: CGFloat) -> some View {
        VStack(spacing: 12) {
            content
            if let problem = model.problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.text2) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
}

struct PreviewHeading: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
            .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 7)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Goes to the whole file and back.
private struct ChangesButton: View {
    let title: String
    let model: PreviewModel

    var body: some View {
        Button { _ = model.toggleChanges() } label: {
            HStack(spacing: 6) {
                Text(title).foregroundStyle(Theme.text2)
                Text("⌘G").foregroundStyle(Theme.text3)
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 9).frame(height: 22)
            .background(Theme.menuFill, in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.hairline) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(9)
        .help(title == "Changes" ? "Show the lines that changed since the last commit" : "Show the whole file")
    }
}

/// Which of the places is shown. A click goes to the next.
private struct FindsButton: View {
    let model: PreviewModel

    var body: some View {
        if let finds = model.finds, finds.count > 1 {
            Button { _ = model.step(1) } label: {
                HStack(spacing: 8) {
                    Text("\(model.place + 1) of \(finds.count >= InsideQuery.mostCounted ? "\(finds.count.formatted())+" : finds.count.formatted())").monospacedDigit().foregroundStyle(.white)
                    Text("⌘G").foregroundStyle(.white.opacity(0.6))
                }
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 10).frame(height: 24)
                .background(.black.opacity(0.66), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(11)
            .help("Next (⌘G), and back (⇧⌘G)")
            .accessibilityLabel("Place \(model.place + 1) of \(finds.count). Next")
        }
    }
}

private struct DetailsTable: View {
    let details: [PreviewModel.Detail]

    private func value(_ detail: PreviewModel.Detail) -> Text {
        switch detail.tint {
        case .none: return Text(detail.value)
        case .changed: return Text(detail.value).foregroundStyle(Theme.git(.changed))
        case .new: return Text(detail.value).foregroundStyle(Theme.git(.new))
        case .counts:
            var text = AttributedString()
            for words in detail.value.components(separatedBy: ", ") {
                var part = AttributedString((text.characters.isEmpty ? "" : "   ") + words)
                part.foregroundColor = words.hasSuffix("added") ? Theme.git(.new) : Theme.dangerText
                text += part
            }
            return Text(text)
        case .lines:
            // Each number in its colour.
            var text = AttributedString()
            for word in detail.value.split(separator: " ") {
                var part = AttributedString((text.characters.isEmpty ? "" : "  ") + word)
                part.foregroundColor = word.hasPrefix("+") ? Theme.git(.new) : word.hasPrefix("\u{2212}") ? Theme.dangerText : Theme.text2
                text += part
            }
            return Text(text)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(details.enumerated()), id: \.offset) { index, detail in
                HStack(spacing: 20) {
                    Text(detail.label).foregroundStyle(Theme.text2).fixedSize()
                    Spacer(minLength: 0)
                    value(detail).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(index.isMultiple(of: 2) ? Theme.stripe : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .help(detail.value)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct StackPreview: View {
    let rows: [LauncherRow]
    let icons: [CGImage]

    var body: some View {
        HStack(spacing: -32) {
            if icons.isEmpty {
                ForEach(rows.prefix(4)) { ItemIcon(path: $0.path, name: $0.name, isFolder: $0.isFolder, size: 120) }
            } else {
                ForEach(Array(icons.enumerated()), id: \.offset) { Image(decorative: $0.element, scale: 1).resizable().interpolation(.high).frame(width: 120, height: 120) }
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
    }
}

private struct LargeIcon: View {
    let image: CGImage?
    let row: LauncherRow?
    let side: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else if let row {
                // Until it is read.
                Image(nsImage: Icons.cached(row.path) ?? Icons.byType(name: row.name, isFolder: row.isFolder)).resizable().interpolation(.high)
            }
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.2), radius: 10, y: 6)
        .accessibilityHidden(true)
    }
}

private struct PicturePreview: View {
    let image: CGImage
    /// Parts to frame, from its lower left, and which one is shown.
    var frames: [CGRect] = []
    var shown = 0

    var body: some View {
        GeometryReader { place in
            let (width, height) = (CGFloat(image.width), CGFloat(image.height))
            // A small picture is not blown up.
            let scale = min(place.size.width / width, (place.size.height - 8) / height, 1)
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .frame(width: max(width * scale, 1), height: max(height * scale, 1))
                .overlay { ForEach(Array(frames.enumerated()), id: \.offset) { Frame(part: $0.element, isShown: $0.offset == shown, width: width * scale, height: height * scale) } }
                .clipShape(RoundedRectangle(cornerRadius: scale < 1 ? 12 : 0, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
                .position(x: place.size.width / 2, y: place.size.height / 2)
        }
    }
}

/// Around words in a picture of this size.
private struct Frame: View {
    let part: CGRect
    let isShown: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        shape.fill(Theme.onPicture.opacity(isShown ? 0.2 : 0.1))
            .overlay { shape.strokeBorder(Theme.onPicture, lineWidth: isShown ? 3 : 1.5) }
            .frame(width: part.width * width + 8, height: part.height * height + 6)
            .position(x: part.midX * width, y: (1 - part.midY) * height)
    }
}

/// The first things in a folder, in two columns.
private struct FolderPreview: View {
    let folder: String
    let items: [FolderContents.Item]
    let count: Int
    let lines: Int

    var body: some View {
        let places = lines * 2
        let shown = count <= places ? Array(items) : Array(items.prefix(places - 1))
        LazyVGrid(columns: [GridItem(spacing: 6), GridItem(spacing: 6)], spacing: 0) {
            ForEach(shown, id: \.name) { item in
                HStack(spacing: 9) {
                    ItemIcon(path: (folder == "/" ? "" : folder) + "/" + item.name, name: item.name, isFolder: item.isFolder, size: 19)
                    Text(item.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            }
            if count > shown.count {
                Text("and \((count - shown.count).formatted()) more").font(.system(size: 13)).foregroundStyle(Theme.text3)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            }
        }
    }
}

/// The first things in a ZIP file, with what is in its folders below them.
private struct ArchivePreview: View {
    let list: ArchiveList
    let room: CGFloat

    var body: some View {
        let places = max(Int((room - 34) / 32), 2)
        let shown = list.items.count <= places && list.count <= places ? list.items : Array(list.items.prefix(places - 1))
        VStack(alignment: .leading, spacing: 0) {
            Text(list.items.isEmpty ? "There is nothing in it" : "In it").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
                .padding(.horizontal, 10).frame(height: 30)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(shown.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 10) {
                    Image(nsImage: Icons.byType(name: item.name, isFolder: item.isFolder)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(item.name).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if !item.isFolder { Text(Making.size(item.size)).font(.system(size: 12)).foregroundStyle(Theme.text3).monospacedDigit().fixedSize() }
                }
                .font(.system(size: 13))
                .padding(.leading, item.isInside ? 34 : 10)
                .padding(.trailing, 10)
                .frame(height: 32)
                .background(index.isMultiple(of: 2) ? Theme.stripe : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            if list.count > shown.count {
                Text("and \((list.count - shown.count).formatted()) more").font(.system(size: 13)).foregroundStyle(Theme.text3).padding(.horizontal, 10).frame(height: 32)
            }
        }
    }
}

private struct CloudPreview: View {
    let size: Int64
    let isDownloading: Bool
    let download: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "icloud").font(.system(size: 36, weight: .light)).foregroundStyle(Theme.text3)
            Text("Only in the cloud, \(size.formatted(.byteCount(style: .file, spellsOutZero: false)))").font(.system(size: 13)).foregroundStyle(Theme.text2)
            if isDownloading {
                ProgressView().controlSize(.small).frame(height: 36)
            } else {
                Button("Download", action: download).buttonStyle(AccentButtonStyle())
            }
        }
    }
}
