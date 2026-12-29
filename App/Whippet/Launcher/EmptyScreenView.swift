import WhippetCore
import SwiftUI
import UniformTypeIdentifiers

/// Fills the panel when there is nothing to list: what is the matter, in large type, and rows that do something about it.
struct EmptyScreenView: View {
    let model: LauncherModel
    let screen: EmptyScreen
    @State private var pointer = Resting()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // In a low panel the words and rows matter more than the picture.
        ViewThatFits(in: .vertical) {
            if screen.picture != nil { content(withPicture: true) }
            content(withPicture: false)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, Theme.footerHeight + 28 + 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A pointer that already rests where a row appears has not chosen anything.
        .onChange(of: screen, initial: true) { pointer.location = NSEvent.mouseLocation }
        .accessibilityElement(children: .contain)
    }

    private func content(withPicture: Bool) -> some View {
        VStack(spacing: 0) {
            if withPicture, let picture = screen.picture {
                Group {
                    switch picture {
                    case .folder(let path): FolderPicture(path: path).frame(width: 112, height: 112)
                    case .page: Image(systemName: "doc.text").font(.system(size: 46, weight: .light)).foregroundStyle(Theme.text2).frame(height: 60)
                    case .terminal: TerminalPicture().foregroundStyle(Theme.text2)
                    case .history: Image(systemName: HistoryButton.symbol).font(.system(size: 50, weight: .light)).foregroundStyle(Theme.text2).frame(height: 64)
                    case .lock: Image(systemName: "lock").font(.system(size: 50, weight: .light)).foregroundStyle(Theme.text2).frame(height: 64)
                    }
                }
                .padding(.bottom, 14)
                .accessibilityHidden(true)
            }
            title.lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
            Text(screen.text)
                .font(.system(size: 14.5))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 480)
                .padding(.top, 8)
            if !screen.choices.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(screen.choices.enumerated()), id: \.offset) { index, choice in row(choice, index) }
                }
                .frame(maxWidth: 440)
                .padding(.top, 22)
            }
        }
    }

    @ViewBuilder
    private var title: some View {
        if screen.isCount {
            Text(screen.title).font(.system(size: 46, weight: .semibold)).tracking(-1.2).monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : Motion.easeOut(0.3), value: screen.title)
        } else {
            Text(screen.title).font(.system(size: 30, weight: .semibold)).tracking(-0.4)
        }
    }

    private func row(_ choice: EmptyScreen.Choice, _ index: Int) -> some View {
        let isChosen = model.choice != nil && index == model.choiceIndex
        // Return is only for the highlighted one.
        let keys = choice.keys == ["↩"] && !isChosen ? [] : choice.keys
        return Button { model.choose(at: index) } label: {
            HStack(spacing: 12) {
                if case .openInWarp = choice.action {
                    CommandIcon(command: CommandList.warp, size: 20)
                } else {
                    Image(systemName: symbol(choice.action)).font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.text2).frame(width: 20)
                }
                Text(choice.title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                if !choice.detail.isEmpty { Text(choice.detail).font(.system(size: 12)).foregroundStyle(Theme.text3).lineLimit(1) }
                if !keys.isEmpty { HStack(spacing: 3) { ForEach(keys, id: \.self) { KeyCap(text: $0) } } }
            }
            .padding(.horizontal, 10)
            .frame(height: Theme.rowHeight)
            .background(isChosen ? Theme.highlight : .clear, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            guard case .active = phase, NSEvent.mouseLocation != pointer.location, !Unseen.isOn else { return }
            pointer.location = NSEvent.mouseLocation
            model.highlightChoice(index)
        }
        .accessibilityLabel(choice.detail.isEmpty ? choice.title : "\(choice.title), \(choice.detail)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func symbol(_ action: EmptyScreen.Action) -> String {
        switch action {
        case .searchInFinder, .openInFinder: "macwindow"
        case .type where model.isInside, .showSoFar: "doc.text"
        case .type, .showAllTypes, .toggleInside: "list.bullet"
        case .newFile: "doc.badge.plus"
        case .paste, .pasteAsFile: "doc.on.clipboard"
        case .putHere: "arrow.right.doc.on.clipboard"
        case .goUp, .goTo: "arrow.up"
        case .searchEverywhere: "house"
        case .systemSettings, .settings: "gearshape"
        case .openInWarp: "terminal"
        }
    }

    /// Not observed: nothing drawn depends on it.
    private final class Resting { var location = NSEvent.mouseLocation }
}

/// The folder's own icon, large.
private struct FolderPicture: View {
    let path: String
    @State private var own: (path: String, image: CGImage)?
    private static let plain = large(NSWorkspace.shared.icon(for: .folder))

    var body: some View {
        Group {
            if let image = own?.path == path ? own?.image : Self.plain { Image(decorative: image, scale: 1).resizable().interpolation(.high) }
        }
        .shadow(color: .black.opacity(0.2), radius: 10, y: 6)
        .task(id: path) {
            let path = path
            // Away from the main thread: the folder can be on a slow drive.
            let image = await Task.detached { Self.large(NSWorkspace.shared.icon(forFile: path)) }.value
            if let image, !Task.isCancelled { own = (path, image) }
        }
    }

    nonisolated private static func large(_ icon: NSImage) -> CGImage? {
        var frame = NSRect(x: 0, y: 0, width: 224, height: 224)
        return icon.cgImage(forProposedRect: &frame, context: nil, hints: nil)
    }
}
