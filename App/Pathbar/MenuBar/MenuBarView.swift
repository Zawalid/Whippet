import PathbarCore
import SwiftUI

/// The panel under the menu bar icon: Finder's folder, Pathbar itself, and what was opened last.
struct MenuBarView: View {
    let model: MenuBarModel

    var body: some View {
        VStack(spacing: 8) {
            switch model.finder {
            case .none: EmptyView()
            case .asking: finder(nil)
            case .folder(let folder): finder(folder)
            }
            openButton
            if !model.recent.isEmpty { recent }
            footer
        }
        .padding(.top, 10)
        .padding(.horizontal, 10)
        .frame(width: 320)
        .foregroundStyle(Theme.text)
        .font(.system(size: 13))
    }

    /// Its size is the same while Finder has not answered, so nothing jumps.
    @ViewBuilder
    private func finder(_ folder: String?) -> some View {
        Button { folder.map(model.openPathbar(in:)) } label: {
            HStack(spacing: 12) {
                if let icon = Icons.app("com.apple.finder") {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 32, height: 32).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.map(name) ?? "Finder").font(.system(size: 14, weight: .semibold))
                    Text(folder.map { PathForms.display($0, home: model.home) } ?? " ")
                        .font(.system(size: 12)).foregroundStyle(Theme.text2).truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .buttonStyle(FillButtonStyle(shape: RoundedRectangle(cornerRadius: 14, style: .continuous), fill: Theme.chip))
        .help("Open Pathbar in this folder")
        HStack(spacing: 8) {
            Button(action: model.openInWarp) {
                HStack(spacing: 7) {
                    CommandIcon(command: CommandList.warp, size: 16)
                    Text("Open in Warp")
                }
                .frame(maxWidth: .infinity).frame(height: 32)
            }
            Button(action: model.copyPath) {
                HStack(spacing: 7) {
                    Image(systemName: model.hasCopied ? "checkmark" : "link").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text2)
                    Text(model.hasCopied ? "Copied" : "Copy path")
                }
                .frame(maxWidth: .infinity).frame(height: 32)
            }
        }
        .fontWeight(.medium)
        .buttonStyle(FillButtonStyle(shape: Capsule(), fill: Theme.chip, edge: Theme.keyEdge))
        .disabled(folder == nil)
    }

    private var openButton: some View {
        Button(action: { model.openPathbar() }) {
            HStack(spacing: 4) {
                Text("Open Pathbar")
                Spacer()
                ForEach(Array((model.shortcut()?.keys ?? []).enumerated()), id: \.offset) { KeyCap(text: $0.element, onAccent: true) }
            }
        }
        .buttonStyle(AccentButtonStyle())
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3).padding(.horizontal, 10).padding(.vertical, 5)
            ForEach(model.recent, id: \.path) { place in
                Button { model.open(place) } label: {
                    HStack(spacing: 11) {
                        ItemIcon(path: place.path, name: name(place.path), isFolder: place.isFolder, size: 20)
                        Text(name(place.path)).fontWeight(.medium).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                        Spacer(minLength: 8)
                        Text(PathForms.parent(place.path).map(name) ?? "").font(.system(size: 12)).foregroundStyle(Theme.text3).lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                }
                .buttonStyle(FillButtonStyle(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), fill: .clear))
                .help(PathForms.display(place.path, home: model.home))
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text(model.search.summary).font(.system(size: 12)).foregroundStyle(Theme.text3).lineLimit(1)
            Spacer(minLength: 0)
            icon("gearshape", "Settings") {
                model.close()
                model.openSettings()
            }
            icon("power", "Quit Pathbar") { NSApp.terminate(nil) }
        }
        .padding(.leading, 10)
        .frame(height: 42)
        .overlay(alignment: .top) { Theme.divider.frame(height: 1).padding(.horizontal, -10) }
    }

    private func icon(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.text2).frame(width: 28, height: 28)
        }
        .buttonStyle(FillButtonStyle(shape: Circle(), fill: .clear))
        .help(title)
        .accessibilityLabel(title)
    }

    private func name(_ path: String) -> String {
        path == model.home ? "Home" : path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent
    }
}

/// A filled shape that lights up under the pointer.
private struct FillButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    let fill: Color
    var edge = Color.clear
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.5)
            .background(shape.fill(fill))
            .background(shape.fill(hovering && isEnabled ? Theme.highlight : .clear))
            .overlay(shape.strokeBorder(edge))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.easeOut(0.12), value: configuration.isPressed)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .focusRing(shape)
    }
}
