import Foundation

/// One commit, with the files it changed in a folder or in the whole project.
public struct GitStep: Equatable, Sendable {
    public var hash: String
    public var date: Date
    public var author: String
    var email = ""
    /// The first line of what was written about it.
    public var subject: String
    /// The rest of it, one paragraph after the other.
    public var words: [String] = []
    /// Each as this commit left it.
    public var files: [GitVersion] = []
    /// There were more than could be read.
    public var isCut = false

    /// How many lines came and went in all of them. Nil until that is counted, and where nothing has lines.
    public var added: Int? { Self.sum(files.lazy.compactMap(\.added)) }
    public var removed: Int? { Self.sum(files.lazy.compactMap(\.removed)) }
    public var short: String { String(hash.prefix(7)) }

    /// All that was written about it.
    public var message: String { ([subject] + words).joined(separator: "\n\n") }

    static func sum(_ counts: some Sequence<Int>) -> Int? { counts.reduce(nil) { ($0 ?? 0) + $1 } }

    /// Lines that were only broken to be short belong together, and who else signed it is not part of what it says.
    static func paragraphs(_ body: String) -> [String] {
        var (all, isOpen) = ([String](), false)
        // Some are written with the line ends of Windows, and those are one letter.
        let lines = body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for line in lines.prefix(400) {
            let text = Shown.text(String(line.prefix(2000))), plain = text.trimmingCharacters(in: .whitespaces)
            if plain.isEmpty { isOpen = false; continue }
            if plain.wholeMatch(of: Forms.signed) != nil { isOpen = false; continue }
            let isOwn = plain.prefixMatch(of: Forms.point) != nil || text.hasPrefix("    ")
            if isOpen, !isOwn { all[all.count - 1] += " " + plain } else { all.append(plain) }
            isOpen = true
        }
        if lines.count > 400 { all.append("\u{2026}") }
        return all
    }

    private enum Forms {
        nonisolated(unsafe) static let signed = #/(?i)[a-z-]+-by: .+/#
        nonisolated(unsafe) static let point = #/(?:[-*•]|\d{1,3}[.)])\ /#
    }
}

/// The commits of a folder or a whole project, the newest first.
public struct GitLog: Equatable, Sendable {
    public private(set) var steps: [GitStep] = []
    /// There are older ones that were not read.
    public private(set) var isCut = false
    public private(set) var hasSeveralPeople = false
    /// What each can be found by and what its files come to, worked out once.
    private var facts: [Facts] = []

    private struct Facts: Equatable, Sendable {
        let own: Names
        let files: Names
        let added: Int?
        let removed: Int?
    }

    public init(_ steps: [GitStep], isCut: Bool = false, calendar: Calendar = .current) {
        (self.steps, self.isCut) = (steps, isCut)
        hasSeveralPeople = GitHistory.people(steps.map { ($0.author, $0.email) }) > 1
        facts = steps.map { step in
            Facts(own: Names([step.subject, step.author, DateGroups.date(step.date, showsYear: true, calendar: calendar)] + step.words), files: Names(step.files.lazy.map(\.path)), added: step.added, removed: step.removed)
        }
    }

    func added(_ place: Int) -> Int? { facts[place].added }
    func removed(_ place: Int) -> Int? { facts[place].removed }

    /// Whether a commit has all words, in what it says or in the names of its files.
    func fits(_ place: Int, _ words: [[UInt8]]) -> Bool { words.allSatisfy { facts[place].own.holds($0) || facts[place].files.holds($0) } }

    /// The files that were looked for, when it was not the commit itself: how many, and the first.
    func found(_ words: [[UInt8]], _ place: Int) -> (count: Int, first: GitVersion)? {
        guard let word = words.first(where: { !facts[place].own.holds($0) }) else { return nil }
        let (count, places) = facts[place].files.places(of: [word], most: 1)
        return places.first.map { (count, steps[place].files[$0]) }
    }

    func files(_ words: [[UInt8]], _ place: Int, most: Int) -> (count: Int, places: [Int]) { facts[place].files.places(of: words, most: most) }

    public func place(of hash: String) -> Int? { steps.firstIndex { $0.hash == hash } }

    /// The file of a commit to begin with, after this was typed.
    public func found(_ query: String, in hash: String) -> GitVersion? { place(of: hash).flatMap { found(Names.words(query), $0)?.first } }

    /// The same commits, with their lines as far as they were counted.
    public func filled(_ counted: GitLog) -> GitLog {
        let known = Dictionary(counted.steps.lazy.filter { !$0.isCut }.map { ($0.hash, $0) }) { first, _ in first }
        return GitLog(steps.map { known[$0.hash] ?? $0 }, isCut: isCut)
    }

    /// "48 commits"
    public var count: String { steps.count == 1 ? "1 commit" : "\(steps.count.formatted())\(isCut ? "+" : "") commits" }

    /// Without the fields that are only for how it is told apart.
    static func words(for path: String, most: Int, countsLines: Bool) -> [String] {
        ["log", "-n", String(most), "-c", "--root", "--raw", "--no-abbrev", "-z", "--no-ext-diff", "--no-textconv", "--no-color", "--no-show-signature", "--encoding=UTF-8"]
            + (countsLines ? ["-M", "--numstat"] : ["--no-renames"]) + ["--format=%x01%H%x00%at%x00%an%x00%ae%x00%s%x00%b", "HEAD", "--"] + (path.isEmpty ? [] : [path])
    }

    /// Reads what Git says to those. Where that was cut off, the last commit is not whole. `count` also has the ones that changed nothing themselves, as most merges.
    static func read(_ data: Data, isCut: Bool = false) -> (steps: [GitStep], count: Int) {
        var fields = data.split(separator: 0, omittingEmptySubsequences: false)[...]
        var (steps, count) = ([GitStep](), 0)
        func text(_ field: Data) -> String { String(decoding: field, as: UTF8.self) }
        while let first = fields.popFirst() {
            guard GitHistory.isStart(first), fields.count >= 5 else { continue }
            count += 1
            let head = fields.prefix(5).map(text)
            fields = fields.dropFirst(5)
            var step = GitStep(hash: text(first.dropFirst()), date: Date(timeIntervalSince1970: Double(head[0]) ?? 0), author: Shown.text(head[1]), subject: Shown.text(head[3]))
            step.email = head[2]
            if step.subject.trimmingCharacters(in: .whitespaces).isEmpty { step.subject = "No words" }
            step.words = GitStep.paragraphs(head[4])
            var counts: [Data: (Int?, Int?)] = [:]
            while let next = fields.first, !GitHistory.isStart(next) {
                fields = fields.dropFirst()
                let line = text(next.first == 0x0A ? next.dropFirst() : next)
                if line.hasPrefix(":") {
                    guard let path = fields.popFirst().map(text) else { break }
                    var version = GitVersion(hash: step.hash, date: step.date, author: step.author, subject: step.subject, path: "")
                    version.email = step.email
                    guard version.take(line, path, &fields) else { continue }
                    step.files.append(version)
                } else {
                    let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                    guard parts.count == 3 else { continue }
                    var path = String(parts[2])
                    // Two names follow instead of one.
                    if path.isEmpty {
                        guard fields.count >= 2 else { break }
                        path = text(fields[fields.startIndex + 1])
                        fields = fields.dropFirst(2)
                    }
                    counts[Data(path.utf8)] = (Int(parts[0]), Int(parts[1]))
                }
            }
            if isCut, fields.isEmpty {
                // The last name may be only half of one.
                (step.isCut, counts) = (true, [:])
                if !step.files.isEmpty { step.files.removeLast() }
            }
            // For a merge they come before the files.
            for place in step.files.indices where !counts.isEmpty && !step.files[place].isProject {
                if let (added, removed) = counts[Data(step.files[place].path.utf8)] { (step.files[place].added, step.files[place].removed) = (added, removed) }
            }
            if !step.files.isEmpty { steps.append(step) }
        }
        return (steps, count)
    }
}

/// A file that is not as the last commit left it.
public struct GitPending: Equatable, Sendable {
    public var change: GitChange
    public var added: Int?
    public var removed: Int?

    public init(_ change: GitChange, added: Int? = nil, removed: Int? = nil) { (self.change, self.added, self.removed) = (change, added, removed) }
}

extension GitReader {
    /// How Git writes a name that the disk has in capitals and Git has not, or the other way. Nil when it knows none like it.
    func spelling(of inside: String, _ state: GitState) -> String? {
        guard let answer = run(["ls-files", "-z", "--", ":(top,icase,literal)" + inside], in: state.root, state.settings, limit: 1 << 16, isLiteral: false), answer.code == 0 || answer.isCut else { return nil }
        let parts = inside.split(separator: "/").count
        let name = String(decoding: answer.data.prefix { $0 != 0 }, as: UTF8.self).split(separator: "/").prefix(parts).joined(separator: "/")
        return name.isEmpty || name.utf8.elementsEqual(inside.utf8) ? nil : name
    }

    /// Whether anything in a folder is kept, or ever was. Not so for what a project leaves out, such as what it makes when it
    /// is built. Nil when Git does not say.
    public func wasCommitted(_ state: GitState, folder: String) -> Bool? {
        guard state.hasCommits else { return false }
        guard let inside = state.inside(folder) else { return nil }
        if inside.isEmpty { return true }
        let names = state.spellings(of: folder)
        for name in names {
            // One name is enough, and there may be very many.
            guard let answer = run(["ls-files", "-z", "--", name], in: state.root, state.settings, limit: 1), answer.code == 0 || answer.isCut else { return nil }
            if !answer.data.isEmpty { return true }
        }
        if spelling(of: inside, state) != nil { return true }
        for name in names {
            guard let answer = run(["log", "-1", "--format=%H", "--", name], in: state.root, state.settings), answer.code == 0 else { return nil }
            if !answer.data.isEmpty { return true }
        }
        return false
    }

    /// The commits that changed something in a folder, or in the whole project. Counting lines takes much longer, and also finds
    /// which files got another name. Nil when Git does not say.
    public func log(_ state: GitState, folder: String, countsLines: Bool, most: Int = GitHistory.most) -> GitLog? {
        guard state.hasCommits else { return GitLog([]) }
        guard let inside = state.inside(folder) else { return nil }
        func look(_ name: String) -> GitLog? {
            guard let answer = run(GitLog.words(for: name, most: most + 1, countsLines: countsLines), in: state.root, state.settings), answer.code == 0 || answer.isCut else { return nil }
            let (steps, count) = GitLog.read(answer.data, isCut: answer.isCut)
            return GitLog(count > most ? Array(steps.prefix(most)) : steps, isCut: count > most || answer.isCut)
        }
        var found: GitLog?
        for name in inside.isEmpty ? [""] : state.spellings(of: folder) {
            found = look(name) ?? found
            if found?.steps.isEmpty == false { return found }
        }
        return inside.isEmpty || found == nil ? found : spelling(of: inside, state).flatMap(look) ?? found
    }

    /// What is not committed yet in a folder. `state` is what is known of the whole project.
    public func pending(_ state: GitState, folder: String, countsLines: Bool) -> [GitPending] {
        guard let inside = state.inside(folder) else { return [] }
        // The disk may write its name in other letters than Git.
        func isIn(_ path: String) -> Bool { inside.isEmpty || path.hasPrefix(inside + "/") || path.range(of: inside + "/", options: [.anchored, .caseInsensitive]) != nil }
        let all = state.changes.compactMap { change in
            // What was moved away is gone from here.
            isIn(change.path) ? change : change.from.flatMap { change.kind == .renamed && isIn($0) ? GitChange($0, .deleted) : nil }
        }
        var counts: [String: (Int?, Int?)] = [:]
        if countsLines, state.hasCommits, all.contains(where: { $0.kind != .new }),
            let answer = run(["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-relative", "--ignore-submodules=dirty", "--numstat", "-M", "-z", "HEAD", "--"], in: state.root, state.settings.onlyReading), answer.code == 0 {
            var fields = answer.data.split(separator: 0, omittingEmptySubsequences: false)[...]
            while let field = fields.popFirst() {
                let parts = String(decoding: field, as: UTF8.self).split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard parts.count == 3 else { continue }
                var path = String(parts[2])
                if path.isEmpty {
                    guard fields.count >= 2 else { break }
                    path = String(decoding: fields[fields.startIndex + 1], as: UTF8.self)
                    fields = fields.dropFirst(2)
                }
                counts[path] = (Int(parts[0]), Int(parts[1]))
            }
        }
        return all.map { GitPending($0, added: counts[$0.path]?.0, removed: counts[$0.path]?.1) }
    }
}

/// All of those, kept so that they can be looked through.
public struct PendingFiles: Equatable, Sendable {
    public let all: [GitPending]
    let names: Names
    let added: Int?
    let removed: Int?

    public init(_ all: [GitPending] = []) {
        (self.all, names) = (all, Names(all.lazy.map(\.change.path)))
        (added, removed) = (GitStep.sum(all.lazy.compactMap(\.added)), GitStep.sum(all.lazy.compactMap(\.removed)))
    }
}
