import FileIndex
import PathbarCore
import SwiftUI

/// The pane at the right: what the highlighted item holds, and its facts below.
struct PreviewView: View {
    let model: PreviewModel

    var body: some View {
        VStack(spacing: 0) {
            shown.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.title.isEmpty { caption }
        }
        .background(Theme.chip)
        .clipShape(shape)
        .overlay { if model.isFocused { shape.strokeBorder(Theme.accentText, lineWidth: 2) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.title.isEmpty ? "Preview" : "Preview of \(model.title)")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    @ViewBuilder
    private var shown: some View {
        switch model.content {
        case .nothing: Color.clear
        case .icon: if let row = model.row { LargeIcon(row: row) }
        case .text(let text, let starts, let wraps): TextPreview(text: text, lineStarts: starts, wraps: wraps, model: model)
        case .picture(let image): PicturePreview(image: image)
        case .pdf(let document): PDFPreview(document: document, model: model).padding(.top, 8)
            .overlay(alignment: .topTrailing) {
                if let page = model.page {
                    Text(page).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 9).frame(height: 20).background(.black.opacity(0.6), in: Capsule()).padding(12)
                }
            }
        case .folder(let items, let more): FolderPreview(folder: model.row?.path ?? "", items: items, more: more)
        case .quickLook(let url): QuickLookPreview(url: url)
        case .cloud(let size): CloudPreview(size: size, isDownloading: model.isDownloading) { model.download() }
        case .several(let rows): StackPreview(rows: rows, facts: model.facts)
        }
    }

    private var caption: some View {
        HStack(spacing: 10) {
            Text(model.title).fontWeight(.semibold).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
            if model.row != nil { Text(model.facts).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.tail).layoutPriority(1) }
            Spacer(minLength: 0)
            if model.canStepIn { KeyCap(text: model.isFocused ? "←" : "→", small: true).help(model.isFocused ? "Back to the list" : "Scroll it and copy from it") }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .frame(height: 42)
        .overlay(alignment: .top) { Theme.divider.frame(height: 1) }
        .help(model.title + (model.facts.isEmpty ? "" : "\n" + model.facts))
    }
}

private struct StackPreview: View {
    let rows: [LauncherRow]
    let facts: String

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: -20) {
                ForEach(rows.prefix(4)) { ItemIcon(path: $0.path, name: $0.name, isFolder: $0.isFolder, size: 72) }
            }
            Text(facts).font(.system(size: 13)).foregroundStyle(Theme.text2)
        }
    }
}

private struct LargeIcon: View {
    let row: LauncherRow

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: row.path)).resizable().interpolation(.high).frame(width: 96, height: 96).accessibilityHidden(true)
    }
}

private struct PicturePreview: View {
    let image: CGImage

    var body: some View {
        GeometryReader { place in
            let (width, height) = (CGFloat(image.width), CGFloat(image.height))
            // A small picture is not blown up.
            let scale = min((place.size.width - 32) / width, (place.size.height - 32) / height, 1)
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .frame(width: max(width * scale, 1), height: max(height * scale, 1))
                .clipShape(RoundedRectangle(cornerRadius: scale < 1 ? 8 : 0, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
                .position(x: place.size.width / 2, y: place.size.height / 2)
        }
    }
}

private struct FolderPreview: View {
    let folder: String
    let items: [FolderContents.Item]
    let more: Int

    var body: some View {
        if items.isEmpty {
            Text("This folder is empty.").font(.system(size: 13)).foregroundStyle(Theme.text3)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items, id: \.name) { item in
                        HStack(spacing: 10) {
                            ItemIcon(path: (folder == "/" ? "" : folder) + "/" + item.name, name: item.name, isFolder: item.isFolder, size: 20)
                            Text(item.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(height: 30)
                    }
                    if more > 0 { Text("and \(more.formatted()) more").font(.system(size: 12)).foregroundStyle(Theme.text3).frame(height: 30) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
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
