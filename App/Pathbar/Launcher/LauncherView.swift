import PathbarCore
import SwiftUI

/// The panel: where you are and what you type on top, the list below, and a floating footer. It only draws;
/// `LauncherModel` decides everything.
struct LauncherView: View {
    let model: LauncherModel

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HeaderView(model: model)
                if let note = model.emptyNote {
                    EmptyNote(text: note, needsAccess: model.needsAccess)
                } else {
                    ListView(model: model)
                }
            }
            FooterView(model: model)
            if let menu = model.menu {
                ActionsView(model: model, menu: menu)
                    .padding(.trailing, 14)
                    .padding(.bottom, 56)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .frame(width: LauncherPanel.size.width, height: LauncherPanel.size.height)
        .foregroundStyle(Theme.text)
        .glassSurface(in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .tint(Theme.accentText)
    }
}

private struct HeaderView: View {
    let model: LauncherModel

    var body: some View {
        HStack(spacing: 0) {
            BrandGlyph()
                .foregroundStyle(Theme.text2)
                .frame(width: 19, height: 19)
                .padding(.trailing, 13)
                .accessibilityHidden(true)
            if !model.nav.isPath, let folder = model.nav.folder {
                PathPrefix(text: folder == "/" ? "/" : PathForms.display(folder, home: model.home) + "/", action: model.editPath)
            }
            PathField(
                text: model.nav.text, placeholder: model.nav.folder == nil && !model.nav.isPath ? "Search files and folders" : "",
                focusToken: model.focusToken, selectsAll: model.selectsAll, edited: model.edited)
                .frame(minWidth: 60, maxWidth: .infinity)
            WhereChip(folder: model.nav.listed, home: model.home)
                .padding(.leading, 10)
        }
        .font(.system(size: 18))
        .padding(.leading, 22)
        .padding(.trailing, 20)
        .frame(height: 52)
    }
}

/// The path you are in, dimmed, cut at its start when it is long. A click makes it text to edit.
private struct PathPrefix: View {
    let text: String
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            label.fixedSize()
            label
        }
        .frame(maxWidth: 320, alignment: .trailing)
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .help("Edit the path (⌘L)")
        .accessibilityLabel("In \(text)")
        .accessibilityAddTraits(.isButton)
    }

    private var label: some View {
        Text(text).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.head)
    }
}

private struct WhereChip: View {
    let folder: String?
    let home: String

    var body: some View {
        HStack(spacing: 7) {
            if let folder {
                let name = folder == home ? "Home" : folder == "/" ? "Macintosh HD" : (folder as NSString).lastPathComponent
                ItemIcon(path: folder, name: name, isFolder: true, size: 14)
                Text(name).lineLimit(1).truncationMode(.middle)
            } else {
                Text("Everywhere")
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .padding(.leading, folder == nil ? 10 : 8)
        .padding(.trailing, 10)
        .frame(height: 22)
        .frame(maxWidth: 140)
        .background(Theme.chip, in: Capsule())
        .fixedSize()
    }
}

/// Only the lines in view exist as views, so a folder of thousands costs the same as a folder of ten.
private struct ListView: View {
    let model: LauncherModel
    @State private var position = ScrollPosition(edge: .top)
    @State private var top: CGFloat = 0
    @State private var pointer = Pointer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let visible = LauncherPanel.size.height - 52 - Theme.footerInset
    private static let margin: CGFloat = Theme.rowHeight

    var body: some View {
        ScrollView(showsIndicators: false) {
            LinesLayout(height: model.height + Theme.listFade) {
                if let line = model.line(of: model.highlighted) {
                    RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                        .fill(Theme.highlight)
                        .offset(y: line.y)
                        .animation(reduceMotion ? nil : Motion.selection, value: line.y)
                        .layoutValue(key: Place.self, value: Place(y: 0, height: line.height))
                        .id(model.revision)
                        .allowsHitTesting(false)
                }
                // Each place keeps its views and is given another line, which is far cheaper than making new ones.
                ForEach(slots) { slot in
                    content(slot.line).layoutValue(key: Place.self, value: Place(y: slot.line.y, height: slot.line.height))
                }
            }
            // One set of handlers for the whole list: on every row they would slow down each key press.
            .contentShape(Rectangle())
            .onTapGesture { location in
                if let index = model.row(at: location.y) { model.click(index, command: NSEvent.modifierFlags.contains(.command)) }
            }
            .onContinuousHover(perform: hover)
            .onDrag {
                guard let index = pointer.row, model.rows.indices.contains(index) else { return NSItemProvider() }
                return NSItemProvider(object: URL(filePath: model.rows[index].path) as NSURL)
            }
            .padding(.horizontal, 12)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { ($0.contentOffset.y / Theme.rowHeight).rounded() * Theme.rowHeight } action: { _, new in
            if top != new { top = new }
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Theme.listFade)
            }
        }
        .padding(.bottom, Theme.footerInset)
        .onChange(of: model.revision, initial: true) { show(model.highlighted, fresh: true) }
        .onChange(of: model.highlighted) { show(model.highlighted, fresh: false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }

    private struct Slot: Identifiable {
        let id: Int
        let line: LauncherModel.Line
    }

    private var slots: [Slot] {
        let lines = model.lines(from: top - Self.margin, to: top + Self.visible + Self.margin)
        return zip(lines.indices, lines).map { Slot(id: $0 % 24, line: $1) }
    }

    @ViewBuilder
    private func content(_ line: LauncherModel.Line) -> some View {
        switch line.content {
        case .header(let title, let count): SectionHeader(title: title, count: count)
        case .note(let text):
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .row(let row, let index):
            RowView(row: row, query: model.nav.query, isSelected: index == model.highlighted)
                .accessibilityAction { model.click(index, command: false) }
        }
    }

    /// Moves as little as needed, and all the way up when the first rows are reached so their header shows.
    private func show(_ index: Int, fresh: Bool) {
        guard let line = model.line(of: index) else { return }
        let room = Self.visible - Theme.listFade
        var target = fresh ? 0 : top
        if index <= 1, line.y + line.height <= room {
            target = 0
        } else if line.y < target {
            target = line.y
        } else if line.y + line.height > target + room {
            target = line.y + line.height - room
        }
        guard fresh || abs(target - top) > 0.5 else { return }
        top = target
        position.scrollTo(y: target)
    }

    /// The pointer only counts when it moved itself: a list that changes under it must not take the highlight.
    private func hover(_ phase: HoverPhase) {
        guard case .active(let point) = phase else { return pointer.row = nil }
        pointer.row = model.row(at: point.y)
        let location = NSEvent.mouseLocation
        guard location != pointer.location else { return }
        pointer.location = location
        if let row = pointer.row { model.highlight(row) }
    }

    /// Not observed: it changes with every movement and nothing drawn depends on it.
    private final class Pointer {
        var location = NSEvent.mouseLocation
        var row: Int?
    }
}

private struct Place: LayoutValueKey, Equatable {
    static let defaultValue = Place(y: 0, height: 0)
    var y: CGFloat
    var height: CGFloat
}

/// Puts lines at their known places. SwiftUI's stacks measure every line several times on every key press.
private struct LinesLayout: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let place = subview[Place.self]
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + place.y), proposal: ProposedViewSize(width: bounds.width, height: place.height))
        }
    }

    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

/// Icon, name, detail and arrow. The name goes first; the detail gets what is left.
private struct RowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (left, right) = (bounds.minX + 10, bounds.maxX - 10)
        subviews[0].place(at: CGPoint(x: left, y: bounds.midY), anchor: .leading, proposal: .init(width: Theme.iconSize, height: Theme.iconSize))
        var x = left + Theme.iconSize + 12
        for text in subviews[1...2] {
            let room = right - 20 - x
            guard room > 0 else { return text.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .zero) }
            let size = text.sizeThatFits(.init(width: room, height: bounds.height))
            text.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .init(size))
            x += size.width + 12
        }
        if subviews.count > 3 { subviews[3].place(at: CGPoint(x: right, y: bounds.midY), anchor: .trailing, proposal: .unspecified) }
    }

    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

private struct SectionHeader: View {
    let title: String
    let count: String

    var body: some View {
        HStack(spacing: 7) {
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(count).font(.system(size: 11.5)).opacity(0.75)
        }
        .foregroundStyle(Theme.text3)
        .padding(.horizontal, 10)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct RowView: View {
    let row: LauncherRow
    let query: String
    let isSelected: Bool

    var body: some View {
        RowLayout {
            icon
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .tracking(-0.07)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(row.detail)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .truncationMode(.middle)
            if row.kind == .item, row.isFolder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.text3)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.isFolder ? "folder" : "file"), \(row.detail)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var icon: some View {
        if case .command(let command) = row.kind {
            CommandIcon(command: command, size: Theme.iconSize)
        } else {
            ItemIcon(path: row.path, name: row.name, isFolder: row.isFolder)
        }
    }

    /// The name with what was typed in the accent colour.
    private var title: AttributedString {
        var text = AttributedString(row.name)
        guard row.kind == .item, !query.isEmpty else { return text }
        for word in [query] + query.split(separator: " ").map(String.init) {
            guard let found = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            text[found].foregroundColor = Theme.accentText
            text[found].font = .system(size: 14, weight: .semibold)
            if word == query { break }
        }
        return text
    }
}

struct CommandIcon: View {
    let command: Command
    let size: CGFloat

    var body: some View {
        let id = switch command.target {
        case .warp: "dev.warp.Warp-Stable"
        case .app(let id): id
        }
        if let icon = Icons.app(id) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: "terminal").frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

private struct EmptyNote: View {
    let text: String
    let needsAccess: Bool

    var body: some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).lineSpacing(4).foregroundStyle(Theme.text3)
            if needsAccess { Button("Open System Settings") { FullDiskAccess.openSettings() }.buttonStyle(AccentButtonStyle()) }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 60)
        .padding(.top, 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// A prompt and a slash. A placeholder until Pathbar has its own mark.
struct BrandGlyph: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 3.5, y: 4.5))
            path.addLine(to: CGPoint(x: 8.5, y: 9.5))
            path.addLine(to: CGPoint(x: 3.5, y: 14.5))
            path.move(to: CGPoint(x: 11.8, y: 15.5))
            path.addLine(to: CGPoint(x: 15.2, y: 3.5))
        }
        .stroke(style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
    }
}
