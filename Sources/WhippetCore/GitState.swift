import Foundation

/// A file of a project that is not as it was at the last commit.
public struct GitChange: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case new, changed, renamed, deleted, conflict }

    /// From the project's folder. A new folder ends with a slash, and what is in it is not listed.
    public var path: String
    public var kind: Kind
    /// Its name at the last commit, when it was another.
    public var from: String?

    public init(_ path: String, _ kind: Kind, from: String? = nil) { (self.path, self.kind, self.from) = (path, kind, from) }
}

/// What a row says about Git.
public enum GitMark: Equatable, Sendable {
    /// A project. No branch while an older commit is looked at.
    case project(branch: String?, changed: Int, ahead: Int)
    /// A folder in a project, with this many changed files.
    case holds(Int)
    case file(GitChange.Kind)

    public enum Tone: Sendable { case quiet, changed, new, conflict }

    public struct Word: Equatable, Sendable {
        public var text: String
        public var tone: Tone
    }

    /// `showsBranch` is off where the row says something else already.
    public func words(showsBranch: Bool = true) -> [Word] {
        switch self {
        case .project(let branch, let changed, let ahead):
            if changed == 0, ahead == 0 { return showsBranch ? [Word(text: branch ?? "no branch", tone: .quiet)] : [] }
            return (changed > 0 ? [Word(text: "\(changed.formatted()) changed", tone: .changed)] : [])
                + (ahead > 0 ? [Word(text: "\(ahead.formatted()) to push", tone: .new)] : [])
        case .holds(let count): return [Word(text: "\(count.formatted()) changed", tone: .changed)]
        case .file(.new): return [Word(text: "new", tone: .new)]
        case .file(.changed): return [Word(text: "changed", tone: .changed)]
        case .file(.renamed): return [Word(text: "renamed", tone: .changed)]
        case .file(.conflict): return [Word(text: "conflict", tone: .conflict)]
        case .file(.deleted): return [Word(text: "deleted", tone: .conflict)]
        }
    }

    /// Whether there are lines to compare with the last commit.
    public var hasLines: Bool { self == .file(.changed) || self == .file(.renamed) || self == .file(.conflict) }
}

/// Where a project is with Git.
public struct GitState: Equatable, Sendable {
    /// Its folder.
    public var root: String
    public var branch: String?
    public var hasCommits = true
    /// The branch it is pushed to, as `origin/main`. Nil when there is none, or when it is gone.
    public var upstream: String?
    public private(set) var changes: [GitChange] = []
    /// Commits that are only on this Mac.
    public var ahead = 0
    /// Commits of the branch it follows that are not on this one, as this Mac last heard.
    public var behind = 0
    public var settings = GitSettings()

    private var kinds: [String: GitChange.Kind] = [:]
    /// How many changed files each folder holds, at any depth.
    private var held: [String: Int] = [:]

    public init(root: String, branch: String?, changes: [GitChange] = [], ahead: Int = 0) {
        (self.root, self.branch, self.ahead) = (root, branch, ahead)
        take(changes)
    }

    /// Reads `git status --porcelain=v2 --branch -z`. Nil when it is something else.
    public init?(root: String, status: Data) {
        self.root = root
        var parts = status.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }[...]
        var (isStatus, isCounted, changes) = (false, false, [GitChange]())
        while let part = parts.popFirst() {
            func path(after spaces: Int) -> String? {
                let fields = part.split(separator: " ", maxSplits: spaces, omittingEmptySubsequences: false)
                return fields.count == spaces + 1 ? String(fields[spaces]) : nil
            }
            func header(_ name: String) -> String? { part.hasPrefix("# branch.\(name) ") ? String(part.dropFirst(10 + name.count)) : nil }
            switch part.first {
            case "#":
                if let commit = header("oid") { (isStatus, hasCommits) = (true, commit != "(initial)") }
                if let head = header("head") { branch = head == "(detached)" ? nil : head }
                if let other = header("upstream") { upstream = other }
                if let counts = header("ab") {
                    isCounted = true
                    ahead = counts.split(separator: " ").first.flatMap { Int($0) } ?? 0
                    behind = -(counts.split(separator: " ").last.flatMap { Int($0) } ?? 0)
                }
            case "1": if let path = path(after: 8) { changes.append(GitChange(path, Self.kind(part))) }
            case "2": if let path = path(after: 9) { changes.append(GitChange(path, Self.kind(part), from: parts.popFirst())) }
            case "u": if let path = path(after: 10) { changes.append(GitChange(path, .conflict)) }
            case "?": changes.append(GitChange(String(part.dropFirst(2)), .new))
            default: break
            }
        }
        guard isStatus else { return nil }
        if !isCounted { upstream = nil }
        take(changes)
    }

    /// Two letters after the first: what is ready to be committed, and what is not yet.
    private static func kind(_ part: String) -> GitChange.Kind {
        let letters = Array(part.dropFirst(2).prefix(2))
        guard letters.count == 2 else { return .changed }
        if letters[1] == "D" || letters[0] == "D" { return .deleted }
        if letters.contains("A") || letters[0] == "C" { return .new }
        return letters.contains("R") ? .renamed : .changed
    }

    private mutating func take(_ new: [GitChange]) {
        changes = new
        for change in new {
            let path = change.path.hasSuffix("/") ? String(change.path.dropLast()) : change.path
            kinds[path] = change.kind
            var folder = path
            while let slash = folder.lastIndex(of: "/") {
                folder = String(folder[..<slash])
                held[folder, default: 0] += 1
            }
        }
    }

    // MARK: One item

    /// The path from the project's folder: empty for the folder itself, nil outside of it.
    public func inside(_ path: String) -> String? {
        path == root ? "" : path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : nil
    }

    public var mark: GitMark { .project(branch: branch, changed: changes.count, ahead: ahead) }

    public func mark(for path: String, isFolder: Bool) -> GitMark? {
        guard let inside = inside(path) else { return nil }
        if inside.isEmpty { return mark }
        // A deleted file whose name was given to a folder says nothing about that folder.
        if let kind = kinds[inside], !isFolder || kind == .new { return .file(kind) }
        if isFolder, let count = held[inside] { return .holds(count) }
        var folder = inside
        while let slash = folder.lastIndex(of: "/") {
            folder = String(folder[..<slash])
            if kinds[folder] == .new { return .file(.new) }
        }
        return nil
    }

    public func change(at path: String) -> GitChange? {
        guard let inside = inside(path) else { return nil }
        return changes.first { $0.path == inside }
    }

    // MARK: GitHub

    public var github: GitHub? { settings.remote(onGitHubFor: branch)?.place }

    /// A branch GitHub may have, as this Mac last heard, and what Git calls it here.
    struct Pushed: Equatable {
        var reference: String
        /// Nil for the one GitHub shows first.
        var branch: String?
    }

    /// The best one first: the one this branch is pushed to, one of the same name, and then the main one.
    var pushed: [Pushed] {
        guard let remote = settings.remote(onGitHubFor: branch)?.name else { return [] }
        let start = "refs/remotes/\(remote)/"
        var names = [branch, "main", "master"].compactMap(\.self)
        if let upstream, upstream.hasPrefix(remote + "/") { names.insert(String(upstream.dropFirst(remote.count + 1)), at: 0) }
        var list = names.map { Pushed(reference: start + $0, branch: $0) }
        list.insert(Pushed(reference: start + "HEAD", branch: nil), at: list.count - 2)
        return list
    }

    /// How Git may have written its path: macOS and Git do not always write accents in the same way.
    func spellings(of path: String) -> [String] {
        guard let inside = inside(path) else { return [] }
        let name = change(at: path)?.from ?? inside
        let composed = name.precomposedStringWithCanonicalMapping
        return Array(composed.utf8) == Array(name.utf8) ? [name] : [composed, name]
    }
}

/// A project with work that is not finished, for the list of all of them.
public struct GitProject: Equatable, Sendable {
    public var state: GitState
    /// When something in it last changed.
    public var touched: Date

    public init(state: GitState, touched: Date) { (self.state, self.touched) = (state, touched) }

    public var isUnfinished: Bool { !state.changes.isEmpty || state.ahead > 0 }
}

/// What Git's settings say about a project, as far as it matters here.
public struct GitSettings: Equatable, Sendable {
    public struct Remote: Equatable, Sendable {
        public var name: String
        public var address: String
    }

    public var emails: Set<String> = []
    public var remotes: [Remote] = []
    /// The remote each branch belongs to.
    public var remoteOfBranch: [String: String] = [:]
    /// Filters the project itself brought, which run programs.
    public var ownFilters: Set<String> = []

    /// For comparing a file as it is now. Git LFS would put a copy of it in the project while doing so.
    var onlyReading: GitSettings {
        var new = self
        new.ownFilters.insert("lfs")
        return new
    }
    /// False when one of those has a name that cannot be switched off for certain. Git is not asked anything then.
    public var isSafe = true

    static let pattern = #"^(filter\..*\.(clean|smudge|process|required)|remote\..+\.url|branch\..+\.remote|user\.email)$"#

    public init() {}

    /// Reads `git config --show-scope -z --get-regexp`.
    public init(_ data: Data) {
        let raw = data.split(separator: 0, omittingEmptySubsequences: false)
        let parts = raw.map { String(decoding: $0, as: UTF8.self) }
        for index in stride(from: 0, to: parts.count - 1, by: 2) {
            let entry = parts[index + 1].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let (key, value) = (String(entry[0]), entry.count > 1 ? String(entry[1]) : "")
            guard let first = key.firstIndex(of: "."), let last = key.lastIndex(of: ".") else { continue }
            let name = first < last ? String(key[key.index(after: first)..<last]) : ""
            switch key[..<first] {
            case "user": emails.insert(value.lowercased())
            case "remote": if !remotes.contains(where: { $0.name == name }) { remotes.append(Remote(name: name, address: value)) }
            case "branch": remoteOfBranch[name] = value
            case "filter" where parts[index] != "system" && parts[index] != "global":
                // Other letters can be written in several ways, and only one of them would be switched off.
                let isPlain = raw[index + 1].prefix { $0 != 0x0A }.allSatisfy { (0x20...0x7E).contains($0) }
                if name.isEmpty || !isPlain { isSafe = false } else { ownFilters.insert(name) }
            default: break
            }
        }
    }

    /// The remote of this branch, else `origin`, else any that is on GitHub.
    func remote(onGitHubFor branch: String?) -> (name: String, place: GitHub)? {
        let wanted = [branch.flatMap { remoteOfBranch[$0] }, "origin"].compactMap(\.self) + remotes.map(\.name)
        return wanted.lazy.compactMap { name in remotes.first { $0.name == name }.flatMap { GitHub(remote: $0.address) }.map { (name, $0) } }.first
    }
}

/// A project on GitHub.
public struct GitHub: Equatable, Sendable {
    public var owner: String
    public var name: String

    /// From any address Git accepts. What else it may hold, such as a password, is left behind.
    public init?(remote: String) {
        var rest = remote.trimmingCharacters(in: .whitespaces)[...]
        if let scheme = rest.range(of: "://") { rest = rest[scheme.upperBound...] }
        // A name, and sometimes a password: `git@github.com:owner/name`, `https://user:password@github.com/owner/name`.
        if let at = rest.prefix(while: { $0 != "/" }).lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
        guard let end = rest.firstIndex(where: { $0 == "/" || $0 == ":" }) else { return nil }
        let (host, path) = (rest[..<end], rest[rest.index(after: end)...])
        let place = host.lowercased()
        // A second account often has a name of its own, as `github.com-work`.
        guard ["github.com", "www.github.com", "ssh.github.com"].contains(place) || place.hasPrefix("github.com-") else { return nil }
        var parts = path.split(separator: "/").map(String.init)
        // The number of a port.
        if parts.count == 3, Int(parts[0]) != nil { parts.removeFirst() }
        guard parts.count == 2 else { return nil }
        if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
        guard !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        (owner, name) = (parts[0], parts[1])
    }

    public func page(commit: String) -> URL? { page(branch: nil, path: "", isFolder: true).flatMap { URL(string: "\($0.absoluteString)/commit/\(commit)") } }

    /// Without a branch it is the one GitHub shows first.
    public func page(branch: String?, path: String, isFolder: Bool) -> URL? {
        func safe(_ text: String) -> String {
            text.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~"))) ?? "" }.joined(separator: "/")
        }
        let project = "https://github.com/\(safe(owner))/\(safe(name))"
        if path.isEmpty, branch == nil || branch == "main" || branch == "master" { return URL(string: project) }
        let place = "\(project)/\(isFolder ? "tree" : "blob")/\(safe(branch ?? "HEAD"))"
        return URL(string: path.isEmpty ? place : place + "/" + safe(path))
    }
}

public struct GitCommit: Equatable, Sendable {
    public var subject: String
    public var date: Date
    public var author: String
    public var isYours: Bool

    /// "2 hours ago, by you"
    public func when(now: Date = .now, calendar: Calendar = .current) -> String {
        "\(DateGroups.past(date, now: now, calendar: calendar)), by \(isYours ? "you" : author)"
    }
}
