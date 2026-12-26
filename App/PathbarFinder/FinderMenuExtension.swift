import AppKit
import FinderLink
import FinderSync
import Synchronization

/// Pathbar's entries in Finder's right-click menu. macOS runs this inside a sandbox, so it only draws what the app
/// offers and tells the app what was chosen.
final class FinderMenuExtension: FIFinderSync {
    private struct Choice: Sendable { var menu: String, choice: Int }

    /// Finder never waits longer than this for the entries.
    private static let wait: TimeInterval = 0.3
    private static let port = Bundle.main.object(forInfoDictionaryKey: "PathbarPort") as? String ?? ""

    /// Finder gives back only an entry's tag. Tags are never used twice, so an old menu cannot mean a new one's entry.
    private let choices = Mutex<(next: Int, byTag: [Int: Choice])>((1, [:]))

    override init() {
        super.init()
        watch()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(watch), name: name, object: nil)
        }
    }

    /// The menu is only asked for in these folders and what is inside them: everywhere.
    @objc private func watch() {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        FIFinderSyncController.default().directoryURLs = Set(volumes + [URL(filePath: "/")])
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let target = controller.targetedURL()?.path(percentEncoded: false)
        let question: MenuQuestion
        switch kind {
        case .contextualMenuForItems:
            question = MenuQuestion(isBackground: false, folder: target, items: (controller.selectedItemURLs() ?? []).map { $0.path(percentEncoded: false) })
        case .contextualMenuForContainer: question = MenuQuestion(isBackground: true, folder: target, items: [])
        case .contextualMenuForSidebar: question = MenuQuestion(isBackground: false, folder: nil, items: target.map { [$0] } ?? [])
        default: return nil
        }
        guard let message = try? JSONEncoder().encode(MenuMessage.ask(question)), let data = LinkClient.send(message, to: Self.port, wait: Self.wait),
            let answer = try? JSONDecoder().decode(MenuAnswer.self, from: data) else { return nil }
        return menu(answer.entries, answer.menu)
    }

    private func menu(_ entries: [MenuEntry], _ id: String) -> NSMenu {
        let menu = NSMenu(title: "")
        for entry in entries {
            let item = NSMenuItem(title: entry.title, action: entry.choice == nil ? nil : #selector(choose), keyEquivalent: "")
            item.image = image(entry.icon)
            if let choice = entry.choice {
                item.tag = choices.withLock { choices in
                    choices.byTag[choices.next] = Choice(menu: id, choice: choice)
                    choices.byTag[choices.next - 500] = nil
                    choices.next += 1
                    return choices.next - 1
                }
            }
            if !entry.entries.isEmpty { item.submenu = self.menu(entry.entries, id) }
            menu.addItem(item)
        }
        return menu
    }

    private func image(_ icon: MenuEntry.Icon?) -> NSImage? {
        switch icon {
        case .symbol(let name): return NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .app(let bundleID):
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
            let image = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false))
            image.size = NSSize(width: 16, height: 16)
            return image
        case nil: return nil
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        let tag = item.tag
        guard let choice = choices.withLock({ $0.byTag[tag] }), let message = try? JSONEncoder().encode(MenuMessage.choose(menu: choice.menu, choice: choice.choice)) else { return }
        _ = LinkClient.send(message, to: Self.port, wait: 2)
    }
}
