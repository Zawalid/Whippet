import PathbarCore
import SwiftUI

/// The panel: where you are and what you type on top, the list below with the preview beside it, and a floating footer.
/// It only draws; `LauncherModel` decides everything.
struct LauncherView: View {
    let model: LauncherModel
    private var layout: PanelLayout { model.layout }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HeaderView(model: model)
                ZStack {
                    // Kept while there is nothing to list, since making both anew takes longer than a key press may.
                    HStack(spacing: 0) {
                        ListView(model: model, visible: height).frame(width: layout.list)
                        if layout.isPreviewShown {
                            PreviewView(model: model.preview, height: height)
                                .overlay(alignment: .leading) { ListDivider(layout: layout) }
                        }
                    }
                    .opacity(model.empty == nil && model.batch == nil ? 1 : 0)
                    .allowsHitTesting(model.empty == nil && model.batch == nil)
                    .accessibilityHidden(model.empty != nil || model.batch != nil)
                    if let batch = model.batch { BatchView(model: model, batch: batch) } else if let screen = model.empty { EmptyScreenView(model: model, screen: screen) }
                }
            }
            FooterView(model: model)
            menus
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .coordinateSpace(.named("panel"))
        .foregroundStyle(Theme.text)
        .glassSurface(in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .tint(Theme.accentText)
    }

    /// Each menu hangs below its own button, and those with a picture only are as wide as each other.
    private func edge(of menu: DropMenu.Which) -> CGFloat {
        let others = (menu != .order && model.showsOrder ? 1 : 0) + (menu == .kinds && model.viewed != nil ? 1 : 0)
        return 14 + CGFloat(others) * 56
    }

    /// Below the strip.
    private var height: CGFloat { layout.size.height - LauncherPanel.stripHeight }

    @ViewBuilder
    private var menus: some View {
        if model.menu != nil || model.dropMenu != nil || model.asking != nil {
            // A click beside a menu only closes it.
            Button { model.closeMenus() } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
        }
        if let menu = model.menu {
            ActionsView(model: model, menu: menu, room: height - 58)
                .padding(.trailing, 14)
                .padding(.bottom, 58)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        if let asking = model.asking {
            AskView(model: model, asking: asking)
                .padding(.trailing, 14)
                .padding(.bottom, 58)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        if let menu = model.dropMenu {
            let isAtBottom = menu.which == .panel || menu.which == .shelf
            DropMenuView(model: model, menu: menu)
                .padding(isAtBottom ? .leading : .trailing, menu.which == .shelf ? model.shelfButtonX : isAtBottom ? 14 : edge(of: menu.which))
                .padding(isAtBottom ? .bottom : .top, isAtBottom ? 58 : 54)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAtBottom ? .bottomLeading : .topTrailing)
        }
    }
}

private struct HeaderView: View {
    let model: LauncherModel

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if model.nav.listed == nil, model.shelfPage == nil {
                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text2).frame(width: 32, height: 32).accessibilityHidden(true)
                } else {
                    BackButton(help: model.scripts?.words != nil ? "Back to the scripts (esc)" : model.history?.commits?.opened != nil ? "Back to the commits (esc)" : model.isAside ? "Back to the files (esc)" : "Up one folder (⌘↑)") { _ = model.handle(.up) }
                }
            }
            .padding(.trailing, 6)
            if let choosing = model.choosing {
                Text(choosing.title).foregroundStyle(Theme.accentText).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 280, alignment: .leading).fixedSize(horizontal: true, vertical: false).padding(.trailing, 10)
            }
            if model.shelfPage != nil {
                Text("Shelf").foregroundStyle(Theme.accentText).lineLimit(1).fixedSize().padding(.trailing, 10)
            }
            if let words = model.scripts?.words {
                ScriptOpening(script: words.row.script)
            } else if !model.nav.isPath, let folder = model.nav.folder {
                PathPrefix(text: folder == "/" ? "/" : PathForms.display(folder, home: model.home) + "/", most: min(320, max(120, model.layout.size.width - 490)), action: { model.editPath() })
                if let history = model.history, let name = history.commits == nil ? history.file.name : history.commits?.opened?.title {
                    Text(name).foregroundStyle(Theme.accentText).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 300, alignment: .leading).fixedSize(horizontal: true, vertical: false).padding(.trailing, 6)
                }
            }
            PathField(
                text: model.fieldText, edits: model.edits, focusToken: model.focusToken, selection: model.selection, filters: model.filterRanges, edited: model.edited)
                .frame(minWidth: 60, maxWidth: .infinity)
                // Long text would slide under what is in front of it.
                .clipped()
                .overlay(alignment: .leading) {
                    // The field's own would keep its first text for as long as it is edited.
                    if model.fieldText.isEmpty, model.nav.folder == nil {
                        Text(model.shelfPage != nil ? "Filter" : model.choosing != nil ? "a folder" : model.isInside ? "Search what files say" : "Search files and folders").foregroundStyle(Theme.text3).lineLimit(1)
                            .padding(.leading, 2).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            let offer = model.historyOffer
            let front = model.frontTarget
            // The name of the project in front takes room too. In a narrow panel it is cut short inside a folder, and
            // left to the help behind a long path.
            let isNarrow = model.layout.size.width < 760
            let room: CGFloat = !isNarrow ? 130 : model.nav.folder == nil ? 96 : PathForms.display(model.nav.folder ?? "", home: model.home).count > 16 ? 0 : 56
            let taken: CGFloat = front == nil ? 0 : 150
            // What is typed needs the room more than these need their names.
            let isTight = model.nav.folder != nil && model.layout.size.width < (offer == .none ? 860 : 980) + taken
            if let front, let app = model.front?.app {
                FrontButton(name: model.builder.title(front.path), app: app, room: room) { _ = model.handle(.front) }.padding(.leading, 8)
            }
            if model.history != nil || offer != .none {
                if let project = model.widerProject { WholeHistoryButton(project: project) { model.widenHistory() }.padding(.leading, 8) }
                HistoryButton(isOn: model.history != nil, isDimmed: offer == .dimmed, name: model.historyTarget?.name) { _ = model.handle(.history) }.padding(.leading, 8)
            }
            if model.scripts != nil || model.offersScripts {
                ScriptsButton(isOn: model.scripts != nil, showsTitle: model.scripts != nil || model.layout.size.width >= 860 + taken) { _ = model.handle(.scripts) }.padding(.leading, 8)
            }
            if model.canFilter {
                InsideButton(isOn: model.isInside, showsTitle: !isTight) { model.toggleInside() }.padding(.leading, 8)
                HeaderMenuButton(symbol: "list.bullet", title: model.kind?.title ?? (isTight && offer != .none ? nil : "All types"), help: model.kind == nil ? "All types. Show only one kind" : "Show only one kind", isOn: model.kind != nil) { model.toggle(.kinds) }
            }
            if model.viewed != nil {
                HeaderMenuButton(symbol: model.isGrid ? "square.grid.2x2" : "rectangle.grid.1x2", title: nil, help: "Shown \(model.isGrid ? "as pictures" : "as a list") (⌘1, ⌘2)", isOn: false) { model.toggle(.view) }
            }
            if model.showsOrder {
                let isLargest = model.space != nil
                HeaderMenuButton(
                    symbol: isLargest ? nil : model.isNewestFirst ? "clock" : "arrow.up.arrow.down", title: nil,
                    help: "Order: \(isLargest ? "largest first" : model.isNewestFirst ? "newest first" : "by name") (⌘D, ⌘S)", isOn: isLargest) { model.toggle(.order) }
            }
        }
        .font(.system(size: 19))
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(height: LauncherPanel.stripHeight)
        // The field and its text stay, unseen, for the way back.
        .opacity(model.batch == nil ? 1 : 0)
        .allowsHitTesting(model.batch == nil)
        .accessibilityHidden(model.batch != nil)
        .overlay(alignment: .leading) { if let batch = model.batch { batchTitle(batch.items.count) } }
    }

    private func batchTitle(_ count: Int) -> some View {
        HStack(spacing: 0) {
            BackButton(help: "Back to the files (esc)") { _ = model.handle(.close) }.padding(.trailing, 6)
            Text("Rename \(count.formatted()) items").font(.system(size: 19)).foregroundStyle(Theme.accentText).lineLimit(1)
        }
        .padding(.leading, 12)
    }
}

private struct BackButton: View {
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text2)
                .frame(width: 32, height: 32)
                .background(isHovered ? Theme.highlight : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help.prefix { $0 != "(" })
    }
}

/// Goes to the project that is open in the app in front.
struct FrontButton: View {
    static let symbol = "macwindow.on.rectangle"
    let name: String
    let app: String
    /// The most its name may take; none is only the sign.
    let room: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol).font(.system(size: 13, weight: .medium))
                if room > 0 { Text(name).font(.system(size: 14)).lineLimit(1).truncationMode(.middle).frame(maxWidth: room).fixedSize(horizontal: true, vertical: false) }
            }
            .foregroundStyle(Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(name), open in \(app) (⌘J)")
        .accessibilityLabel("Go to \(name), open in \(app)")
    }
}

/// Lights up while only what files say is listed.
private struct InsideButton: View {
    let isOn: Bool
    let showsTitle: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text").font(.system(size: 13, weight: .medium))
                if showsTitle { Text("Inside files").font(.system(size: 14)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(isOn ? Theme.accentText : Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOn ? "Look for names instead (⌘F)" : "Look only at what files say (⌘F)")
        .accessibilityLabel("Inside files")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Opens one of the small menus of the top bar.
private struct HeaderMenuButton: View {
    /// Nil for the largest first.
    let symbol: String?
    let title: String?
    let help: String
    let isOn: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) } else { LargestSign() }
                if let title { Text(title).font(.system(size: 14)).lineLimit(1).fixedSize() }
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(isOn ? Theme.accentText : Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(title ?? help)
    }
}

/// The path you are in, dimmed, cut at its start when it is long. A click makes it text to edit.
private struct PathPrefix: View {
    let text: String
    /// A small panel needs the room for its buttons.
    let most: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                label.fixedSize()
                label
            }
            .frame(maxWidth: most, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit the path (⌘L)")
        .accessibilityLabel("In \(text)")
    }

    private var label: some View {
        Text(text).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.head)
    }
}

/// The line between the list and the preview, which fades at both ends and can be dragged.
private struct ListDivider: View {
    let layout: PanelLayout
    @State private var isHovered = false

    var body: some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: Theme.hairline, location: 0.08), .init(color: Theme.hairline, location: 0.88), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom)
            .frame(width: 1)
            .overlay { Capsule().fill(Theme.text3).frame(width: 3, height: 36).opacity(isHovered ? 0.8 : 0) }
            .frame(width: 11)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .pointerStyle(.columnResize)
            // From the panel's edge, since this line moves along.
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { layout.wantedList = PanelPlacement.listWidth($0.location.x, in: layout.size.width) })
            .offset(x: -5)
            .accessibilityHidden(true)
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
    @Environment(\.displayScale) private var scale

    private static let margin: CGFloat = Theme.rowHeight
    private static let top: CGFloat = 4

    var body: some View {
        ScrollView(showsIndicators: false) {
            LinesLayout(height: model.height + Theme.footerInset) {
                if let line = model.line(of: model.highlighted) {
                    let radius = line.width == nil ? Theme.rowRadius : TileDrawing.radius(model.tile?.isBare == true)
                    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    shape
                        .fill(Theme.highlight)
                        .overlay { if line.width != nil { shape.strokeBorder(Theme.accentText, lineWidth: 1.5) } }
                        .offset(x: line.x, y: line.y)
                        .animation(reduceMotion ? nil : Motion.selection, value: CGPoint(x: line.x, y: line.y))
                        .layoutValue(key: Place.self, value: Place(y: 0, height: line.height, width: line.width))
                        .id(Highlight(revision: model.revision, arranged: model.arranged))
                        .allowsHitTesting(false)
                }
                // Each place keeps its views and is given another line, which is far cheaper than making new ones.
                ForEach(slots) { slot in
                    content(slot.line).layoutValue(key: Place.self, value: Place(slot.line))
                }
            }
            .overlay { ListMouse(model: model, moved: hover) }
            .overlay(alignment: .top) {
                if let renaming = model.renaming, let index = model.rows.firstIndex(where: { $0.id == renaming.row.id }), let line = model.line(of: index) {
                    renameField(renaming, line).disabled(renaming.isBusy)
                }
            }
            .padding(.top, Self.top)
            .padding(.leading, model.isGrid ? model.gridEdges.left : 12)
            .padding(.trailing, model.isGrid ? model.gridEdges.right : model.layout.isPreviewShown ? 8 : 12)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in
            pointer.offset = new
            let row = (new / Theme.rowHeight).rounded() * Theme.rowHeight
            if top != row { top = row }
        }
        .mask { FooterFade() }
        // A pointer that already rests where the panel opens has not chosen anything.
        .onChange(of: model.focusToken) { pointer.location = NSEvent.mouseLocation }
        .onChange(of: model.revision, initial: true) { show(model.highlighted, fresh: true) }
        .onChange(of: visible) { show(model.highlighted, fresh: false) }
        .onChange(of: model.arranged) { show(model.highlighted, fresh: false) }
        .onChange(of: Sight(top: top, visible: visible, laid: model.laid, revision: model.revision, arranged: model.arranged, text: model.fieldText), initial: true) {
            model.wantPictures(from: top, visible: visible, scale: scale)
        }
        .onChange(of: model.highlighted) { show(model.highlighted, fresh: false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }

    /// Another one is not where this one could move from.
    private struct Highlight: Hashable {
        var revision: Int
        var arranged: Int
    }

    /// What decides which pictures are wanted.
    private struct Sight: Equatable {
        var top: CGFloat
        var visible: CGFloat
        var laid: Int
        var revision: Int
        var arranged: Int
        var text: String
    }

    /// Over the name: beside the icon in a row, and below a picture, where it may be wider than that.
    @ViewBuilder
    private func renameField(_ renaming: LauncherModel.Renaming, _ line: LauncherModel.Line) -> some View {
        let field = RenameField(model: model, row: renaming.row)
            .frame(height: 18)
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(Theme.highlight, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        let edge = RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.accentText, lineWidth: 1.5)
        if let width = line.width {
            let room = min(max(width, 280), model.gridWidth)
            field.background(Theme.menuFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).overlay { edge }
                .frame(width: room)
                .offset(x: min(max(line.x + (width - room) / 2, 0), model.gridWidth - room), y: line.y + line.height - 28)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            field.overlay { edge }
                .padding(.leading, 10 + Theme.iconSize + 4 + (model.marks.isEmpty ? 0 : RowDrawing.markSize + 8))
                .padding(.trailing, 10)
                .frame(height: renaming.row.isTall ? RowDrawing.nameLine * 2 : line.height)
                .padding(.top, line.y)
        }
    }

    private struct Slot: Identifiable {
        let id: Int
        let line: LauncherModel.Line
    }

    private var slots: [Slot] {
        let lines = model.lines(from: top - Self.margin, to: top + visible + Self.margin)
        if let tile = model.tile { return slots(of: tile, from: lines.startIndex) }
        // More places than lines can be in view, in steps so that resizing does not make all of them anew.
        let places = (Int((visible + 2 * Self.margin) / Theme.sectionHeight) / 8 + 2) * 8
        return zip(lines.indices, lines).map { Slot(id: $0 % places, line: $1) }
    }

    /// A row of pictures comes and goes at once, so there are always as many places: the ones that leave are those that come.
    private func slots(of tile: PictureGrid.Tile, from start: Int) -> [Slot] {
        let columns = CGFloat(tile.columns)
        // The most lines there can be in a stretch: pictures alone, with a header above each row, or lines of text.
        let most = max(columns / tile.height, (columns + 1) / (tile.height + Theme.sectionHeight), 1 / Theme.sectionHeight)
        let places = Int(((visible + 2 * Self.margin) * most).rounded(.up)) + 2 * tile.columns
        let first = max(min(start, model.lines.count - places), 0)
        return (first..<min(first + places, model.lines.count)).map { Slot(id: $0 % places, line: model.lines[$0]) }
    }

    @ViewBuilder
    private func content(_ line: LauncherModel.Line) -> some View {
        switch line.content {
        case .header(let title, let count):
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.bottom, 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .accessibilityLabel(count.isEmpty ? title : "\(title), \(count)")
                .accessibilityAddTraits(.isHeader)
        case .note(let text):
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .views: SpaceSwitch(chosen: model.space ?? .here) { model.show(space: $0) }
        case .tile(let row, let index, let caption):
            if let tile = model.tile {
                let isMarked = model.isMarked(row)
                TileCanvas(
                    shown: TileDrawing.Shown(
                        row: row, caption: caption, query: model.words, tile: tile, isSelected: index == model.highlighted, isMarked: isMarked, isRenaming: model.renaming?.row.id == row.id),
                    pictures: model.pictures)
                    .accessibilityElement()
                    .accessibilityLabel("\(row.name), \(row.isFolder ? "folder" : "file")\(row.hit.map { ", " + $0.text } ?? "")\(isMarked ? ", marked" : "")")
                    .accessibilityAddTraits(index == model.highlighted ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.click(index) }
            }
        case .row(let row, let index):
            let mark = row.kind == .item && row.space == nil ? model.git.mark(for: row.path, isFolder: row.isFolder) : nil
            RowCanvas(
                row: row, query: model.words, mark: model.marks.isEmpty || !row.isItem ? nil : model.isMarked(row), isRenaming: model.renaming?.row.id == row.id,
                git: mark, isHighlighted: (row.space != nil || row.script != nil) && index == model.highlighted)
                .accessibilityElement()
                .accessibilityLabel(row.kind == .allInside ? row.name : row.version != nil || row.commit != nil ? Self.words(row) : row.script != nil || row.words != nil ? [row.name, row.detail, row.script?.place ?? "", row.script?.when ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") : "\(row.name), \(row.isFolder ? "folder" : "file"), \(([row.hit?.text ?? row.space.map { [$0.size, $0.place].compactMap(\.self).joined(separator: ", in ") } ?? row.detail] + (mark?.words().map(\.text) ?? [])).joined(separator: ", "))\(model.isMarked(row) ? ", marked" : "")")
                .accessibilityAddTraits(index == model.highlighted ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { model.click(index) }
                .accessibilityActions { if row.takesOff { Button("Take off the shelf") { model.clickSign(index) } } }
        }
    }

    /// A version, for who hears the list.
    private static func words(_ row: LauncherRow) -> String {
        let (said, added, removed) = row.commit.map { ($0.said, $0.added, $0.removed) } ?? (row.version?.said ?? "", row.version?.added, row.version?.removed)
        return [row.name, said, added.map { "\($0) added" } ?? "", removed.map { "\($0) removed" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Moves as little as needed, and all the way up when the first rows are reached so their header shows.
    private func show(_ index: Int, fresh: Bool) {
        guard let line = model.line(of: index) else {
            // The folder itself is highlighted, which is not in the list.
            if fresh, pointer.offset > 0.5 {
                (pointer.offset, top) = (0, 0)
                position.scrollTo(y: 0)
            }
            return
        }
        let room = visible - Theme.footerInset - Self.top
        var target = fresh ? 0 : pointer.offset
        if index < max(model.tile?.columns ?? 0, 2), line.y + line.height <= room {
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
    private func hover(_ point: CGPoint) {
        let location = NSEvent.mouseLocation
        // In checks it belongs to whoever is using the Mac.
        guard location != pointer.location, !Unseen.isOn else { return }
        pointer.location = location
        if model.renaming == nil, let row = model.row(at: point) { model.highlight(row, isPointer: true) }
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
    var x: CGFloat = 0
    var y: CGFloat
    var height: CGFloat
    /// Nil is all of it.
    var width: CGFloat?

    init(y: CGFloat, height: CGFloat, width: CGFloat? = nil) { (self.y, self.height, self.width) = (y, height, width) }
    init(_ line: LauncherModel.Line) { (x, y, height, width) = (line.x, line.y, line.height, line.width) }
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
            subview.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: ProposedViewSize(width: place.width ?? bounds.width, height: place.height))
        }
    }

    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

/// What runs under the footer fades out before it.
struct FooterFade: View {
    var isOn = true

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, isOn ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: 54)
            Rectangle().opacity(isOn ? 0 : 1).frame(height: 44)
        }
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
