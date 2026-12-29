import AppKit
import SwiftUI

/// Beside the folder's name while something is on the shelf: how much is on it, which opens it, and its menu.
struct ShelfButton: View {
    static let symbol = "tray.full"
    let model: LauncherModel
    @State private var hovered = 0

    var body: some View {
        let count = model.shelfRows.count, isOn = model.shelfPage != nil
        HStack(spacing: 0) {
            Button { model.toggleShelf() } label: {
                HStack(spacing: 7) {
                    Image(systemName: Self.symbol).font(.system(size: 13, weight: .medium))
                    // While rows are dragged to a shelf with nothing on it yet.
                    Text(model.shelved.isEmpty ? "Shelf" : count.formatted()).font(.system(size: 13.5)).monospacedDigit()
                }
                .foregroundStyle(isOn || model.isDraggingRows ? Theme.accentText : Theme.text2)
                .padding(.leading, 12)
                .padding(.trailing, model.shelved.isEmpty ? 12 : 6)
                .frame(height: Theme.footerHeight)
                .background(hovered == 1 ? Theme.highlight : .clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 ? 1 : 0 }
            .help(isOn ? "Back to the files (⇧⌘B)" : "\(count) on the shelf (⇧⌘B)")
            .accessibilityLabel("Shelf, \(count) on it")
            if !model.shelved.isEmpty {
                Button { model.toggle(.shelf) } label: {
                    Image(systemName: "chevron.up").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Theme.text2)
                        .frame(width: 24, height: Theme.footerHeight)
                        .background(hovered == 2 ? Theme.highlight : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? 2 : 0 }
                .help("Move, copy or clear what is on the shelf")
                .accessibilityLabel("Shelf actions")
            }
        }
        .clipShape(Capsule())
        .fixedSize()
        .modifier(FloatingPill())
        .overlay { ShelfDrop(model: model) }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("panel")).minX } action: { model.shelfButtonX = $0 }
    }
}

/// Takes files that are let go here: rows of the list, or files from another app.
struct ShelfDrop: NSViewRepresentable {
    let model: LauncherModel

    func makeNSView(context: Context) -> DropView { DropView() }
    func updateNSView(_ view: DropView, context: Context) { view.model = model }

    final class DropView: NSView {
        weak var model: LauncherModel?

        init() {
            super.init(frame: .zero)
            registerForDraggedTypes([.fileURL])
        }

        required init?(coder: NSCoder) { nil }

        /// Clicks are for the button below it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func operation(_ sender: any NSDraggingInfo) -> NSDragOperation {
            let allowed = sender.draggingSourceOperationMask
            // Never a move: nothing on the disk changes.
            return allowed.contains(.private) ? .private : allowed.contains(.copy) ? .copy : allowed.contains(.generic) ? .generic : []
        }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { operation(sender) }

        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            guard !urls.isEmpty else { return false }
            model?.dropOnShelf(urls.map { url in
                // Without the slash a folder's address ends in.
                let path = url.path(percentEncoded: false)
                return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            })
            return true
        }
    }
}
