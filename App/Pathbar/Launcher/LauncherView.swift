import PathbarCore
import SwiftUI

/// The panel: where you are and what you type on top, the list below, and a floating footer. It only draws;
/// `LauncherModel` decides everything.
struct LauncherView: View {
    let model: LauncherModel
    private var layout: PanelLayout { model.layout }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HeaderView(model: model)
                HStack(spacing: 0) {
                    Group {
                        if let note = model.emptyNote {
                            EmptyNote(text: note, help: model.help, openSettings: model.openSettings)
                        } else {
                            ListView(model: model, visible: layout.size.height - LauncherPanel.stripHeight - Theme.footerInset)
                        }
                    }
                    .frame(width: layout.list)
                    if layout.isPreviewShown {
                        PreviewView(model: model.preview)
                            .padding(.top, 4)
                            .padding(.bottom, Theme.footerInset + 6)
                            .padding(.trailing, 14)
                            .overlay(alignment: .leading) { ListDivider(layout: layout) }
                    }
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
        .frame(width: layout.size.width, height: layout.size.height)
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
            if let choosing = model.choosing {
                Text(choosing.title).foregroundStyle(Theme.accentText).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 280, alignment: .leading).fixedSize(horizontal: true, vertical: false).padding(.trailing, 10)
            }
            if !model.nav.isPath, let folder = model.nav.folder {
                PathPrefix(text: folder == "/" ? "/" : PathForms.display(folder, home: model.home) + "/", action: { model.editPath() })
            }
            PathField(
                text: model.nav.text, focusToken: model.focusToken, selection: model.selection, filters: model.filterRanges, edited: model.edited)
                .frame(minWidth: 60, maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    // The field's own would keep its first text for as long as it is edited.
                    if model.nav.text.isEmpty, model.nav.folder == nil {
                        Text(model.choosing == nil ? "Search files and folders" : "a folder").foregroundStyle(Theme.text3).lineLimit(1)
                            .padding(.leading, 2).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            WhereChip(folder: model.nav.listed, home: model.home, marked: model.marks.count)
                .padding(.leading, 10)
            HeaderButton(symbol: "clock", title: "Newest first", keys: "⌘D", isOn: model.isNewestFirst) { model.toggleNewest() }
                .disabled(model.orderedFolder == nil)
                .opacity(model.orderedFolder == nil ? 0.4 : 1)
                .padding(.leading, 6)
            HeaderButton(symbol: "sidebar.right", title: "Preview", keys: "⌘Y", isOn: model.layout.isPreviewShown) { model.togglePreview() }
                .padding(.leading, 2)
            HeaderButton(symbol: "pin", title: "Keep open", keys: "⌘P", isOn: model.isKept) { model.toggleKept() }
                .padding(.leading, 2)
        }
        .font(.system(size: 18))
        .padding(.leading, 22)
        .padding(.trailing, 14)
        .frame(height: LauncherPanel.stripHeight)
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

/// The line between the list and the preview, which can be dragged.
private struct ListDivider: View {
    let layout: PanelLayout
    @State private var isHovered = false

    var body: some View {
        Capsule().fill(Theme.text3).frame(width: 3, height: 36)
            .opacity(isHovered ? 0.8 : 0)
            .frame(width: 10)
            .frame(maxHeight: .infinity)
            .padding(.bottom, Theme.footerInset)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .pointerStyle(.columnResize)
            // From the panel's edge, since this line moves along.
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { layout.wantedList = PanelPlacement.listWidth($0.location.x, in: layout.size.width) })
            .offset(x: -7)
            .accessibilityHidden(true)
    }
}

/// A small round button in the strip, mint while it is on.
private struct HeaderButton: View {
    let symbol: String
    let title: String
    let keys: String
    let isOn: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolVariant(isOn ? .fill : .none)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isOn ? Theme.accentText : Theme.text3)
                .frame(width: 26, height: 26)
                .background(isOn ? Theme.accentSoft : isHovered ? Theme.highlight : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(title) (\(keys))")
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct WhereChip: View {
    let folder: String?
    let home: String
    let marked: Int

    var body: some View {
        HStack(spacing: 7) {
            if marked > 0 {
                Text("\(marked) marked").foregroundStyle(Theme.accentText)
            } else if let folder {
                let name = folder == home ? "Home" : folder == "/" ? "Macintosh HD" : (folder as NSString).lastPathComponent
                ItemIcon(path: folder, name: name, isFolder: true, size: 14)
                Text(name).lineLimit(1).truncationMode(.middle)
            } else {
                Text("Everywhere")
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .padding(.leading, folder == nil || marked > 0 ? 10 : 8)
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
    /// How much of the list is in view.
    let visible: CGFloat
    @State private var position = ScrollPosition(edge: .top)
    @State private var top: CGFloat = 0
    @State private var pointer = Pointer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            .overlay { ListMouse(model: model, moved: hover) }
            .overlay(alignment: .top) {
                if let renaming = model.renaming, let index = model.rows.firstIndex(where: { $0.id == renaming.row.id }), let line = model.line(of: index) {
                    RenameField(model: model, row: renaming.row)
                        .frame(height: 18)
                        .padding(.horizontal, 7)
                        .frame(height: 26)
                        .background(Theme.highlight, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.accentText, lineWidth: 1.5) }
                        .padding(.leading, 10 + Theme.iconSize + 4 + (model.marks.isEmpty ? 0 : RowDrawing.markSize + 8))
                        .padding(.trailing, 10)
                        .frame(height: line.height)
                        .padding(.top, line.y)
                        .disabled(renaming.isBusy)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in
            pointer.offset = new
            let row = (new / Theme.rowHeight).rounded() * Theme.rowHeight
            if top != row { top = row }
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Theme.listFade)
            }
        }
        .padding(.bottom, Theme.footerInset)
        // A pointer that already rests where the panel opens has not chosen anything.
        .onChange(of: model.focusToken) { pointer.location = NSEvent.mouseLocation }
        .onChange(of: model.revision, initial: true) { show(model.highlighted, fresh: true) }
        .onChange(of: visible) { show(model.highlighted, fresh: false) }
        .onChange(of: model.highlighted) { show(model.highlighted, fresh: false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }

    private struct Slot: Identifiable {
        let id: Int
        let line: LauncherModel.Line
    }

    private var slots: [Slot] {
        let lines = model.lines(from: top - Self.margin, to: top + visible + Self.margin)
        // More places than lines can be in view, in steps so that resizing does not make all of them anew.
        let places = (Int((visible + 2 * Self.margin) / Theme.sectionHeight) / 8 + 2) * 8
        return zip(lines.indices, lines).map { Slot(id: $0 % places, line: $1) }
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
            RowCanvas(
                row: row, query: model.words, mark: model.marks.isEmpty || row.kind != .item ? nil : model.isMarked(row), isRenaming: model.renaming?.row.id == row.id)
                .accessibilityElement()
                .accessibilityLabel("\(row.name), \(row.isFolder ? "folder" : "file"), \(row.detail)\(model.isMarked(row) ? ", marked" : "")")
                .accessibilityAddTraits(index == model.highlighted ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { model.click(index) }
        }
    }

    /// Moves as little as needed, and all the way up when the first rows are reached so their header shows.
    private func show(_ index: Int, fresh: Bool) {
        guard let line = model.line(of: index) else { return }
        let room = visible - Theme.listFade
        var target = fresh ? 0 : pointer.offset
        if index <= 1, line.y + line.height <= room {
            target = 0
        } else if line.y < target {
            target = line.y
        } else if line.y + line.height > target + room {
            target = line.y + line.height - room
        }
        // Scrolling to where the list already is would draw everything twice.
        guard abs(target - pointer.offset) > 0.5 else { return }
        pointer.offset = target
        top = (target / Theme.rowHeight).rounded() * Theme.rowHeight
        position.scrollTo(y: target)
    }

    /// The pointer only counts when it moved itself: a list that changes under it must not take the highlight.
    private func hover(_ y: CGFloat) {
        let location = NSEvent.mouseLocation
        guard location != pointer.location else { return }
        pointer.location = location
        if model.renaming == nil, let row = model.row(at: y) { model.highlight(row, isPointer: true) }
    }

    /// Not observed: it changes with every movement and nothing drawn depends on it.
    private final class Pointer {
        var location = NSEvent.mouseLocation
        /// How far the list is scrolled.
        var offset: CGFloat = 0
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

extension Command {
    var bundleID: String {
        switch target {
        case .warp, .shell: WarpLink.bundleID
        case .app(let id): id
        }
    }
}

struct CommandIcon: View {
    let command: Command
    let size: CGFloat

    var body: some View {
        if let icon = Icons.app(command.bundleID) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: "terminal").frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

private struct EmptyNote: View {
    let text: String
    let help: ListJob.Help?
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).lineSpacing(4).foregroundStyle(Theme.text3)
            switch help {
            case .fullDiskAccess: Button("Open System Settings") { FullDiskAccess.openSettings() }.buttonStyle(AccentButtonStyle())
            case .settings: Button("Open Settings", action: openSettings).buttonStyle(AccentButtonStyle())
            case nil: EmptyView()
            }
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
