import Foundation

/// What was run, kept on this Mac only.
public struct ScriptRuns: Codable, Equatable, Sendable {
    public struct Words: Codable, Equatable, Sendable {
        public var text: String
        public var date: Date
    }

    public struct Run: Codable, Equatable, Sendable {
        public var key: Script.Key
        public var project: String
        public var date: Date
        /// With which words the last time. Nil when they looked like a key or a password.
        public var last: String?
        /// The last few, newest first.
        public var words: [Words]
    }

    private static let most = 200
    private static let mostWords = 8

    /// Newest first.
    public private(set) var all: [Run] = []

    public init() {}

    public mutating func record(_ script: Script, words: String, now: Date = .now) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines), isKept = !Self.looksSecret(words)
        var run = self[script.key] ?? Run(key: script.key, project: script.project, date: now, last: "", words: [])
        (run.project, run.date, run.last) = (script.project, now, isKept ? words : nil)
        if isKept, !words.isEmpty {
            run.words.removeAll { $0.text == words }
            run.words = Array(([Words(text: words, date: now)] + run.words).prefix(Self.mostWords))
        }
        all.removeAll { $0.key == script.key }
        all = Array(([run] + all).prefix(Self.most))
    }

    public subscript(key: Script.Key) -> Run? { all.first { $0.key == key } }

    public mutating func forget(_ key: Script.Key) { all.removeAll { $0.key == key } }

    // MARK: Files that go and move

    /// Takes out what was in something that is gone, and returns it.
    mutating func forget(in path: String) -> [Run] {
        func isGone(_ run: Run) -> Bool { run.key.file == path || run.key.file.hasPrefix(path + "/") }
        let gone = all.filter(isGone)
        all.removeAll(where: isGone)
        return gone
    }

    mutating func remember(_ runs: [Run]) {
        let known = Set(all.map(\.key))
        all = (all + runs.filter { !known.contains($0.key) }).sorted { $0.date > $1.date }
    }

    mutating func moved(from old: String, to new: String) {
        moved({ $0 == old || $0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : $0 })
    }

    mutating func moved(_ path: (String) -> String) {
        for index in all.indices {
            // A script file goes by its own name.
            let file = all[index].key.file, new = path(file)
            if all[index].key.kind == .file, new != file, (new as NSString).lastPathComponent != (file as NSString).lastPathComponent {
                all[index].key.name = (new as NSString).lastPathComponent
            }
            (all[index].key.file, all[index].project) = (path(all[index].key.file), path(all[index].project))
        }
    }

    // MARK: Secrets

    private static let starts = ["sk-", "sk_", "pk_", "rk_", "ghp_", "gho_", "ghs_", "ghu_", "github_pat_", "glpat-", "npm_", "xox", "AKIA", "ASIA", "AIza", "eyJ", "whsec_", "dop_v1_"]
    /// These are said as a word of their own, and the others also as a part of one, such as `PGPASSWORD`.
    private static let names: Set<String> = ["pass", "pwd", "pw", "key", "auth", "authorization", "bearer", "pat", "pin", "otp"]
    private static let partNames = ["passw", "passphrase", "token", "secret", "apikey", "credential"]
    private static let hooks = ["hooks.slack.com/", "/api/webhooks/"]

    /// Whether what goes by this name is a secret: `dbPassword`, `--api-key`, `GITHUB_TOKEN`.
    private static func isSecret(_ name: String) -> Bool {
        let pieces = name.replacing(Forms.joined) { "\($0.output.1) \($0.output.2)" }.lowercased().split { !$0.isLetter }
        return pieces.contains { piece in names.contains(String(piece)) || partNames.contains { piece.contains($0) } }
    }

    /// Better one too many than one too few: these are only not kept.
    static func looksSecret(_ words: String) -> Bool {
        var isNamed = false
        // What is in quotes is looked at word by word, too.
        let all = words.split(whereSeparator: \.isWhitespace).map { String($0.replacing(/["']/, with: "")) }.filter { !$0.isEmpty }
        for (index, word) in all.enumerated() {
            if isNamed, !word.hasPrefix("-") { return true }
            isNamed = false
            if hooks.contains(where: word.contains) { return true }
            // An address has several names in it.
            for part in word.split(whereSeparator: { "?&;,".contains($0) }) {
                let sides = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                if sides.count == 2, isSecret(sides[0]) { return true }
                if sides.contains(where: isLikeOne) { return true }
            }
            // `user:password@` in an address, and `-psecret`. A number there is a port.
            if word.firstMatch(of: /:\/\/[^\/\s:@]+:[^\/\s@]+@/) != nil || word.wholeMatch(of: /-p(?=.*[0-9])(?=.*[^0-9]).+/) != nil { return true }
            // Its value is the next word.
            let small = word.lowercased()
            let isName = small.contains { "-_:".contains($0) } || small == "bearer" || partNames.contains { small.contains($0) }
            isNamed = isName && !word.contains("=") && !word.contains("/") && isSecret(word)
            if index + 1 < all.count, case let next = all[index + 1] {
                if word == "-p", next.contains(where: { !$0.isNumber }), !next.hasPrefix("-") { return true }
                if word == "-u" || word == "--user", next.contains(":") { return true }
            }
        }
        return false
    }

    /// A key by its looks.
    private static func isLikeOne(_ value: String) -> Bool {
        if starts.contains(where: value.hasPrefix) { return true }
        func has(_ test: (Character) -> Bool) -> Bool { value.contains(where: test) }
        // Some have slashes in them, as paths have.
        if value.count >= 32, has(\.isNumber), has(\.isUppercase), has(\.isLowercase), value.wholeMatch(of: /[A-Za-z0-9+][A-Za-z0-9+\/=]+/) != nil { return true }
        // Long, without the breaks that a path or a sentence has.
        return value.split(whereSeparator: { "/:".contains($0) }).contains { $0.count >= 24 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) && $0.wholeMatch(of: /[A-Za-z0-9+_=-]+/) != nil }
    }
}

extension Usage {
    /// What was run, from every project.
    public var runs: ScriptRuns {
        get { ran ?? ScriptRuns() }
        set { ran = newValue }
    }
}
