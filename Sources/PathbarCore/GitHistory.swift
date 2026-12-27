import Foundation

/// A file as one commit left it.
public struct GitVersion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case changed, made, deleted
        /// It had this name before.
        case renamed(from: String)
        /// It was made from another file, whose own history is not this one's.
        case copied(from: String)
    }

    public var hash: String
    public var date: Date
    public var author: String
    var email = ""
    /// The first line of what was written about it.
    public var subject: String
    public var kind = Kind.changed
    /// Its path in the project at that time.
    public var path: String
    /// How many lines came and went. Nil for what has no lines, such as pictures.
    public var added: Int?
    public var removed: Int?
    /// What was in it, by the name Git has for that. Nil when it was not there.
    public var content: String?
    /// What was in it before.
    public var former: String?
    /// It could be run.
    public var isProgram = false
    /// It is a project of its own, of which only the commit is kept.
    public var isProject = false

    public init(hash: String, date: Date, author: String, subject: String, path: String) {
        (self.hash, self.date, self.author, self.subject, self.path) = (hash, date, author, subject, path)
    }

    public var name: String { (path as NSString).lastPathComponent }
    /// As people write it.
    public var short: String { String(hash.prefix(7)) }

    /// The kind of change that many begin their words with, as `fix: ` or `feat(app)!: `.
    public static func start(of subject: String) -> String {
        subject.firstMatch(of: Forms.start).map { String($0.output) } ?? ""
    }

    /// What a copy of it is called, so that nobody takes it for the file itself.
    public func copyName(calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .hour, .minute], from: date)
        let day = DateGroups.date(date, showsYear: true, calendar: calendar)
        let when = String(format: "%@ %02d.%02d", day, parts.hour ?? 0, parts.minute ?? 0)
        let (name, ending) = FileWork.split(self.name)
        return "\(name) (\(when))\(ending)"
    }

    /// What Git LFS leaves in place of a large file. The file itself would have to be downloaded.
    public static func isElsewhere(_ data: Data) -> Bool { data.count < 1024 && data.starts(with: Data(elsewhere.utf8)) }

    static let elsewhere = "version https://git-lfs.github.com/spec/"

    private enum Forms {
        nonisolated(unsafe) static let start = /^\w{1,20}(?:\([^()]{0,60}\))?!?: (?=\S)/
    }
}

/// All versions of a file that were committed, the newest first.
public struct GitHistory: Equatable, Sendable {
    public var versions: [GitVersion] = []
    /// There are older ones that were not read.
    public var isCut = false
    /// More than one person worked on it.
    public private(set) var hasSeveralPeople = false

    /// Nobody goes through more than this.
    public static let most = 2000

    public init(_ versions: [GitVersion], isCut: Bool = false) {
        (self.versions, self.isCut) = (versions, isCut)
        hasSeveralPeople = Self.people(versions.map { ($0.author, $0.email) }) > 1
    }

    /// The files of one commit.
    public init(files: [GitVersion], hasSeveralPeople: Bool) { (versions, self.hasSeveralPeople) = (files, hasSeveralPeople) }

    /// "55 versions"
    public var count: String { versions.count == 1 ? "1 version" : "\(versions.count.formatted())\(isCut ? "+" : "") versions" }

    /// Many have several addresses, or write their name in several ways.
    static func people(_ names: [(author: String, email: String)]) -> Int {
        var people: [Set<String>] = []
        for name in names {
            let known: Set<String> = Set([name.author.lowercased(), name.email.lowercased()].filter { !$0.isEmpty })
            if people.contains(where: { known.isSubset(of: $0) }) { continue }
            let same = people.filter { !$0.isDisjoint(with: known) }
            people.removeAll { !$0.isDisjoint(with: known) }
            people.append(same.reduce(known) { $0.union($1) })
        }
        return people.count
    }

    /// The words that make Git say it all at once, for one path.
    static func words(for path: String, most: Int, countsLines: Bool) -> [String] {
        // A project whose old files are not all here can still list its commits, but not count their lines.
        let lines = countsLines ? ["--follow", "-M", "--numstat"] : ["--no-renames"]
        return ["log", "-n", String(most), "-c", "--root", "--raw", "--no-abbrev", "-z", "--no-ext-diff", "--no-textconv", "--no-color", "--no-show-signature", "--encoding=UTF-8"]
            + lines + ["--format=%x01%H%x00%at%x00%an%x00%ae%x00%s", "HEAD", "--", path]
    }

    /// Where the next commit begins.
    static func isStart(_ field: Data) -> Bool {
        guard field.first == 1, field.count == 41 || field.count == 65 else { return false }
        return field.dropFirst().allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    /// Reads what Git says to those.
    static func read(_ data: Data) -> [GitVersion] {
        var fields = data.split(separator: 0, omittingEmptySubsequences: false)[...]
        var versions: [GitVersion] = []
        func text(_ field: Data) -> String { String(decoding: field, as: UTF8.self) }
        while let first = fields.popFirst() {
            guard isStart(first), fields.count >= 4 else { continue }
            let hash = text(first.dropFirst()), head = fields.prefix(4).map(text)
            fields = fields.dropFirst(4)
            var version = GitVersion(hash: hash, date: Date(timeIntervalSince1970: Double(head[0]) ?? 0), author: Shown.text(head[1]), subject: Shown.text(head[3]), path: "")
            version.email = head[2]
            if version.subject.trimmingCharacters(in: .whitespaces).isEmpty { version.subject = "No words" }
            var isKnown = false
            while let next = fields.first, !isStart(next) {
                fields = fields.dropFirst()
                let line = text(next.first == 0x0A ? next.dropFirst() : next)
                if line.hasPrefix(":") {
                    guard let path = fields.popFirst().map(text) else { break }
                    isKnown = version.take(line, path, &fields) || isKnown
                } else {
                    let counts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                    guard counts.count == 3 else { continue }
                    (version.added, version.removed) = (Int(counts[0]), Int(counts[1]))
                    // Two names follow instead of one.
                    if counts[2].isEmpty { fields = fields.dropFirst(2) }
                }
            }
            // Merges that changed nothing in it themselves.
            guard isKnown else { continue }
            versions.append(version)
            if case .copied = version.kind { break }
        }
        return versions
    }
}

extension GitVersion {
    /// `:100644 100644 <before> <after> M`, or with one more of each for every other side of a merge.
    mutating func take(_ line: String, _ first: String, _ fields: inout ArraySlice<Data>) -> Bool {
        let sides = line.prefix { $0 == ":" }.count
        let parts = line.dropFirst(sides).split(separator: " ")
        guard parts.count == 2 * (sides + 1) + 1, let letter = parts.last?.first else { return false }
        func blob(_ index: Int) -> String? {
            let hash = parts[sides + 1 + index]
            return hash.allSatisfy { $0 == "0" } || !hash.allSatisfy(\.isHexDigit) ? nil : String(hash)
        }
        (path, former, content) = (first, blob(0), blob(sides))
        isProgram = parts[sides] == "100755"
        let isGone = content == nil
        if parts[sides] == "160000" || isGone && parts[0].hasSuffix("160000") { (isProject, former, content) = (true, nil, nil) }
        guard sides == 1 else {
            kind = isGone ? .deleted : .changed
            return true
        }
        switch letter {
        case "A": kind = .made
        case "D": kind = .deleted
        case "R", "C":
            guard let new = fields.popFirst() else { return false }
            path = String(decoding: new, as: UTF8.self)
            kind = letter == "R" ? .renamed(from: first) : .copied(from: first)
        default: kind = .changed
        }
        return true
    }
}

extension GitReader {
    /// Every version of a file, also under the names it had before. Without any when it was never committed, and nil when Git does not say.
    public func history(_ state: GitState, path: String, most: Int = GitHistory.most) -> GitHistory? {
        guard state.hasCommits else { return GitHistory([]) }
        guard state.inside(path)?.isEmpty == false else { return nil }
        func look(_ name: String) -> GitHistory? {
            for countsLines in [true, false] {
                guard let answer = run(GitHistory.words(for: name, most: most + 1, countsLines: countsLines), in: state.root, state.settings), answer.code == 0 || answer.isCut else { continue }
                let versions = GitHistory.read(answer.data)
                return GitHistory(Array(versions.prefix(most)), isCut: versions.count > most || answer.isCut)
            }
            return nil
        }
        var found: GitHistory?
        for name in state.spellings(of: path) {
            found = look(name) ?? found
            if found?.versions.isEmpty == false { return found }
        }
        return found == nil ? nil : state.inside(path).flatMap { spelling(of: $0, state) }.flatMap(look) ?? found
    }

    /// What was in it, as far as `limit`.
    public func content(_ state: GitState, _ version: GitVersion, limit: Int) -> (data: Data, isCut: Bool)? {
        version.content.flatMap { blob(state, $0, limit: limit) }
    }

    private func blob(_ state: GitState, _ name: String, limit: Int) -> (data: Data, isCut: Bool)? {
        guard let answer = run(["cat-file", "blob", name], in: state.root, state.settings, limit: limit), answer.code == 0 || answer.isCut else { return nil }
        return (answer.data, answer.isCut)
    }

    private static let lines = ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-relative", "--unified=2"]
    private static let mostRead = 2 << 20

    /// The lines a version changed. Nil when it has none.
    public func changes(_ state: GitState, _ version: GitVersion) -> GitDiff? {
        switch (version.former, version.content) {
        case (let old?, let new?):
            guard old != new, let answer = run(Self.lines + [old, new], in: state.root, state.settings, limit: Self.mostRead), answer.code == 0 || answer.isCut else { return nil }
            return GitDiff(answer.data, isCut: answer.isCut)
        // There was nothing to compare it with.
        case (nil, let one?), (let one?, nil):
            guard let all = blob(state, one, limit: Self.mostRead), let file = TextFile(all.data, isCut: all.isCut) else { return nil }
            return GitDiff(all: file, version.content == nil ? .removed : .added)
        case (nil, nil): return nil
        }
    }

    public enum Since: Equatable, Sendable {
        case nothing
        case lines(GitDiff)
        /// It is something else now, but not in lines.
        case other
    }

    /// What is different in the file as it is now.
    public func since(_ state: GitState, _ version: GitVersion, path: String) -> Since? {
        guard let content = version.content, let name = state.inside(path), !name.isEmpty else { return nil }
        guard let answer = run(Self.lines + [content, "--", name], in: state.root, state.settings.onlyReading, limit: Self.mostRead), answer.code == 0 || answer.isCut else { return nil }
        if answer.data.isEmpty { return .nothing }
        guard let diff = GitDiff(answer.data, isCut: answer.isCut), !diff.isElsewhere else { return .other }
        return .lines(diff)
    }

    /// How many other files the same commit changed.
    public func others(_ state: GitState, _ version: GitVersion) -> Int? {
        guard let answer = run(["diff-tree", "--no-commit-id", "--name-only", "-r", "--root", "-c", "-M", "-z", version.hash], in: state.root, state.settings), answer.code == 0 else { return nil }
        return max(answer.data.count { $0 == 0 } - 1, 0)
    }

    /// Its commit on GitHub. Nil when that does not have it, as this Mac last heard.
    public func page(_ state: GitState, commit hash: String) -> URL? {
        guard let (remote, github) = state.settings.remote(onGitHubFor: state.branch),
            let answer = run(["for-each-ref", "--count=1", "--format=%(refname)", "--contains=" + hash, "refs/remotes/\(remote)/"], in: state.root, state.settings),
            answer.code == 0, !answer.data.isEmpty else { return nil }
        return github.page(commit: hash)
    }
}
