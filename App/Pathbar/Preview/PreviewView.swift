import FileIndex
import PathbarCore
import SwiftUI

/// The side at the right: what the highlighted item holds, and its details below. While it has the keyboard, what it holds
/// fills all of it.
struct PreviewView: View {
    let model: PreviewModel
    /// All there is, down to the panel's edge.
    let height: CGFloat
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                shown.frame(maxWidth: .infinity)
                if !model.isFocused {
                    if case .folder(let items, let count, _) = model.content, !items.isEmpty {
                        PreviewHeading(text: "Inside")
                        FolderPreview(folder: model.row?.path ?? "", items: items, count: count, lines: 3 + max(Int((height - 498) / 30), 0))
                    }
                    if !model.details.isEmpty {
                        PreviewHeading(text: "Details")
                        DetailsTable(details: model.details)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, model.isFocused ? 0 : 76)
        }
        .scrollDisabled(model.isFocused)
        .scrollPosition($position)
        .mask { FooterFade(isOn: !model.isFocused) }
        .onChange(of: model.row?.path ?? model.title) { position.scrollTo(edge: .top) }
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
        case .text(let text, let starts, let wraps): well(TextPreview(text: text, lineStarts: starts, wraps: wraps, model: model))
        case .picture(let image): PicturePreview(image: image).frame(height: heroHeight)
        case .pdf(let document):
            well(PDFPreview(document: document, model: model).padding(.top, 8).padding(.horizontal, 10))
                .overlay(alignment: .topTrailing) {
                    if let page = model.page {
                        Text(page).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 9).frame(height: 20).background(.black.opacity(0.62), in: Capsule()).padding(12)
                    }
                }
        case .folder(_, _, let icon): hero(LargeIcon(image: icon, row: model.row, side: 152), 178)
        case .quickLook(let url): well(QuickLookPreview(url: url))
        case .cloud(let size): hero(CloudPreview(size: size, isDownloading: model.isDownloading) { model.download() }, heroHeight)
        case .several(let rows, let icons): hero(StackPreview(rows: rows, icons: icons), heroHeight)
        }
    }

    private func well(_ content: some View) -> some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: wellHeight)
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

private struct PreviewHeading: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
            .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 7)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct DetailsTable: View {
    let details: [PreviewModel.Detail]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(details.enumerated()), id: \.element.id) { index, detail in
                HStack(spacing: 20) {
                    Text(detail.label).foregroundStyle(Theme.text2).fixedSize()
                    Spacer(minLength: 0)
                    Text(detail.value).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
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

    var body: some View {
        GeometryReader { place in
            let (width, height) = (CGFloat(image.width), CGFloat(image.height))
            // A small picture is not blown up.
            let scale = min(place.size.width / width, (place.size.height - 8) / height, 1)
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .frame(width: max(width * scale, 1), height: max(height * scale, 1))
                .clipShape(RoundedRectangle(cornerRadius: scale < 1 ? 12 : 0, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
                .position(x: place.size.width / 2, y: place.size.height / 2)
        }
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
