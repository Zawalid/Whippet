import FileIndex
import Foundation

/// Handing files to macOS to be sent: what can be, in what order the places are listed, and the words for when it cannot
/// be. Nothing is sent from here.
public enum Sharing {
    /// The places macOS offers that an app can ask for by name, in the order they are listed. Everything else is behind
    /// the picker of macOS.
    public enum Place: CaseIterable, Equatable, Sendable {
        case airDrop, mail, messages, photos

        public var title: String {
            switch self {
            case .airDrop: "AirDrop"
            case .mail: "Mail"
            case .messages: "Messages"
            case .photos: "Add to Photos"
            }
        }
    }

    /// The row that opens the picker.
    public static let more = "More\u{2026}"
    /// More at once than anyone means to send one by one.
    public static let most = 200

    public static func ordered(_ offered: [Place]) -> [Place] { Place.allCases.filter(offered.contains) }

    public enum Problem: Error, Equatable, Sendable {
        case tooMany
        /// The home folder, a whole disk and the like.
        case tooMuch(String)
        /// macOS would ask before letting it be read.
        case closed(String)
        /// A link that leads nowhere now.
        case gone(String)
        /// The first of them, and how many there are.
        case cloud(String, count: Int)
        case unreadable(String)

        public var words: String {
            switch self {
            case .tooMany: "That is more than \(Sharing.most) items to share. Make a ZIP of them first."
            case .tooMuch(let name): "\(name) is too much to share. Choose something inside it."
            case .closed(let name): "macOS keeps \(name) closed."
            case .gone(let name): "\(name) leads to something that is gone."
            case .cloud(let name, 1): "\(name) is only in the cloud. Download it from the preview first."
            case .cloud(_, let count): "\(count) of these are only in the cloud. Download them first."
            case .unreadable(let name): "\(name) cannot be read."
            }
        }
    }

    /// What to hand over for these, or why they cannot be. It reads the disk, but opens and downloads nothing. A link is
    /// handed over as what it leads to.
    public static func look(_ paths: [String], home: String, hasAccess: Bool, isCloudOnly: (String) -> Bool = { ItemFacts.read($0)?.isCloudOnly == true }) -> Result<[String], Problem> {
        if paths.count > most { return .failure(.tooMany) }
        var (found, cloud): ([String], [String]) = ([], [])
        for path in paths {
            let name = (path as NSString).lastPathComponent
            if path == home || home.hasPrefix(path + "/") || Navigator.isTop(path) { return .failure(.tooMuch(path == home ? "Home" : path == "/" ? "The whole disk" : name)) }
            // Before the disk is asked, which would make macOS ask the person.
            if !hasAccess, ProtectedPlaces.asksPermission(path, home: home) { return .failure(.closed(name)) }
            var info = stat()
            guard stat(path, &info) == 0 else { return .failure(.gone(name)) }
            if isCloudOnly(path) {
                cloud.append(name)
                continue
            }
            if access(path, R_OK) != 0 { return .failure(.unreadable(name)) }
            var link = stat()
            let isLink = lstat(path, &link) == 0 && link.st_mode & S_IFMT == S_IFLNK
            found.append(isLink ? URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false) : path)
        }
        if let first = cloud.first { return .failure(.cloud(first, count: cloud.count)) }
        return .success(found)
    }

    public static func cannotTake(_ place: Place, _ name: String) -> String { "\(place.title) cannot take \(name)." }

    /// Said on the page when no place with a name takes these.
    public static var nothing: String {
        let names = [Place.airDrop, .mail, .messages].map(\.title)
        return "\(names.dropLast().joined(separator: ", ")) and \(names.last ?? "") cannot take this."
    }

    /// What to say when macOS gave up on it. Nil when the person cancelled, which is no failure.
    public static func failed(_ place: Place?, _ name: String, _ error: any Error) -> String? {
        let cocoa = error as NSError
        if cocoa.domain == NSCocoaErrorDomain, cocoa.code == NSUserCancelledError { return nil }
        let reason = cocoa.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let who = place.map { "\($0.title) could not" } ?? "Could not"
        return "\(who) share \(name). \(reason)\(reason.hasSuffix(".") || reason.isEmpty ? "" : ".")"
    }
}
