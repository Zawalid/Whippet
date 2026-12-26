import CoreServices
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Which part of the disk is searched. Browsing never depends on this.
public struct IndexRules: Equatable, Sendable {
    /// Build output and downloaded code: huge, and never what someone looks for by name.
    public static let defaultSkipped: Set<String> = [
        "node_modules", ".git", ".build", "build", "dist", "target", "DerivedData", "Pods", ".next", ".venv", ".cache", ".npm",
        "*.noindex",
    ]

    /// The real path, since that is how the system reports changes.
    public let home: String
    /// Folder names, or an ending written as `*.ending`.
    public let skipped: Set<String>
    private let endings: [String]
    public let cloud: Bool
    /// False without Full Disk Access: the folders macOS would ask about are then left alone.
    public let protected: Bool

    public init(home: String, skipped: Set<String> = IndexRules.defaultSkipped, cloud: Bool = true, protected: Bool = true) {
        self.home = Self.realPath(home) ?? home
        self.skipped = skipped
        endings = skipped.filter { $0.hasPrefix("*") && $0.count > 1 }.map { String($0.dropFirst()) }
        self.cloud = cloud
        self.protected = protected
    }

    enum Treatment {
        /// Not findable.
        case omit
        /// Findable, but what is inside is not read.
        case list
        case enter
    }

    private static let cloudFolders: Set<String> = ["Mobile Documents", "CloudStorage"]
    private static let askedAbout: Set<String> = ["Desktop", "Documents", "Downloads"]

    /// How the folder `name` inside `folder` is treated.
    func treatment(of name: String, in folder: String) -> Treatment {
        if skips(name) { return .omit }
        if folder == home {
            if name == ".Trash" { return .omit }
            if name == "Library" { return cloud && protected ? .enter : .list }
            if !protected, Self.askedAbout.contains(name) { return .list }
        }
        if name.hasPrefix(".") || Self.isPackage(name) { return .list }
        return .enter
    }

    public func skips(_ name: String) -> Bool {
        skipped.contains(name) || endings.contains { name.hasSuffix($0) }
    }

    /// Whether what is inside the folder `name` of `folder` can be found by search.
    public func searches(_ name: String, in folder: String) -> Bool {
        !omitsFolder(name, in: folder) && treatment(of: name, in: folder) == .enter
    }

    /// Library holds app data; only the cloud drives in it are the person's own files.
    func omitsFile(in folder: String) -> Bool { folder == library }
    func omitsFolder(_ name: String, in folder: String) -> Bool { folder == library && !Self.cloudFolders.contains(name) }
    private var library: String { home + "/Library" }

    /// Whether the contents of `path` belong in the index.
    public func covers(_ path: String) -> Bool {
        if path == home { return true }
        guard path.hasPrefix(home + "/") else { return false }
        var folder = home
        for part in path.dropFirst(home.count + 1).split(separator: "/") {
            let name = String(part)
            guard !omitsFolder(name, in: folder), treatment(of: name, in: folder) == .enter else { return false }
            folder += "/" + name
        }
        return true
    }

    /// Stable between launches, so a stored index can be matched to the rules it was made with.
    var fingerprint: UInt64 {
        let text = ([home, cloud ? "cloud" : "", protected ? "protected" : "", journal] + skipped.sorted()).joined(separator: "\0")
        return text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    /// The system's list of changes on this disk. A new one cannot say what changed since the old, so names are read again.
    private var journal: String {
        var info = stat()
        guard stat(home, &info) == 0, let id = FSEventsCopyUUIDForDevice(info.st_dev) else { return "" }
        return CFUUIDCreateString(nil, id) as String
    }

    public static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static let packages = Mutex<[String: Bool]>([:])

    /// A folder macOS shows as one file, such as an app or a photo library.
    public static func isPackage(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        let type = name[name.index(after: dot)...].lowercased()
        guard !type.isEmpty, !type.contains(" ") else { return false }
        if let known = packages.withLock({ $0[type] }) { return known }
        let result = UTType(filenameExtension: type, conformingTo: .directory)?.conforms(to: .package) == true
        packages.withLock { $0[type] = result }
        return result
    }
}
