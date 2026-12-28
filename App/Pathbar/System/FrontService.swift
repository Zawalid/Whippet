import AppKit
import FileIndex
import PathbarCore

/// Asks about the app in front at the moment of the call, and nothing before or after that.
@MainActor
enum FrontService {
    /// False when that is Finder or Pathbar itself, which have no projects to offer.
    static func look(home: String, rules: IndexRules, hasAccess: Bool, then: @escaping @MainActor (FrontFound) -> Void) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(), app.bundleIdentifier != "com.apple.finder" else { return false }
        let (pid, bundleID) = (app.processIdentifier, app.bundleIdentifier)
        let name = bundleID.flatMap(Opener.appName) ?? app.localizedName ?? "the app in front"
        let support = URL.applicationSupportDirectory.path(percentEncoded: false)
        let finder = FrontProjects(home: home, rules: rules, hasAccess: hasAccess, facts: .mac(support: support.hasSuffix("/") ? String(support.dropLast()) : support))
        quickly(wait: .seconds(0), { finder.find(app: pid, bundleID: bundleID) }) { then(FrontFound(app: name, projects: $0)) }
        return true
    }
}
