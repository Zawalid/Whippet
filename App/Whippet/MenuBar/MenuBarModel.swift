import AppKit
import FileIndex
import WhippetCore

/// What the menu bar panel shows and does.
@MainActor
@Observable
final class MenuBarModel {
    enum FinderFolder: Equatable {
        case none
        /// There is a window, and Finder has not said yet what it shows.
        case asking
        case folder(String)
    }

    private(set) var finder = FinderFolder.none
    private(set) var recent: [Usage.Place] = []
    private(set) var hasCopied = false

    let home: String
    let search: SearchService
    @ObservationIgnored let shortcut: () -> Shortcut?
    @ObservationIgnored private let launcher: LauncherController
    /// Nil when no Finder window is open.
    @ObservationIgnored var askFinder: () async -> FinderContext? = {
        // Without a window Finder is not asked, so macOS has no reason to ask for permission either.
        FinderWindows.onScreen().isEmpty ? nil : try? await FinderBridge.context()
    }
    @ObservationIgnored var hasFinderWindow: () -> Bool = { !FinderWindows.onScreen().isEmpty }
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored private var showing = 0

    private static let limit = 4

    init(launcher: LauncherController, search: SearchService, shortcut: @escaping () -> Shortcut?) {
        (self.launcher, self.search, self.shortcut) = (launcher, search, shortcut)
        home = launcher.model.home
    }

    /// Called each time the panel is about to show.
    func refresh() {
        showing += 1
        let asked = showing
        hasCopied = false
        finder = hasFinderWindow() ? .asking : .none
        if finder == .asking {
            Task {
                let context = await askFinder()
                guard asked == showing else { return }
                // The desktop has no window, and Recents or AirDrop have no folder.
                finder = context.flatMap { $0.windowID == nil ? nil : $0.folder }.map(FinderFolder.folder) ?? .none
            }
        }
        let places = launcher.model.usage.value.recent(withPinned: true)
        recent = Array(places.prefix(Self.limit))
        // Another drive may not answer, so what is on one is taken as still there.
        quickly({ places.filter { $0.path.hasPrefix("/Volumes/") || exists($0.path) } }) { [weak self] there in
            guard let self, asked == self.showing else { return }
            self.recent = Array(there.prefix(Self.limit))
        }
    }

    // MARK: Actions

    func openWhippet() {
        close()
        launcher.open()
    }

    func openWhippet(in folder: String) {
        close()
        launcher.open(in: folder)
    }

    /// As Return does in the panel: into a folder, and a file opens.
    func open(_ place: Usage.Place) {
        if place.isFolder { return openWhippet(in: place.path) }
        close()
        launcher.model.usage.value.record(place.path, isFolder: false, opened: true, typed: "")
        launcher.model.usage.save()
        attempt { try await $0.open(place.path, nil) }
    }

    func openInWarp() {
        guard case .folder(let folder) = finder else { return }
        close()
        attempt { try await $0.run(CommandList.warp, folder, true) }
    }

    func copyPath() {
        guard case .folder(let folder) = finder else { return }
        launcher.model.outside.copy(.text(folder))
        hasCopied = true
    }

    /// What goes wrong is said in Whippet's own panel, since this one is closed by then.
    private func attempt(_ work: @escaping @MainActor (Outside) async throws -> Void) {
        Task {
            do {
                try await work(launcher.model.outside)
            } catch {
                launcher.open(overFinder: false)
                launcher.model.report(error)
            }
        }
    }
}
