import Foundation

/// Something a project can run: a script in `package.json` or `composer.json`, a target of a Makefile, or a script file.
public struct Script: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case package, composer, make, file }

    /// What stays the same from one day to the next.
    public struct Key: Codable, Hashable, Sendable {
        public var kind: Kind
        /// The file that has it.
        public var file: String
        public var name: String

        public init(_ kind: Kind, file: String, name: String) { (self.kind, self.file, self.name) = (kind, file, name) }
    }

    /// One way to call it, as it explains itself.
    public struct Way: Equatable, Sendable {
        /// All of the line, as it is written there.
        public var line: String
        /// What goes in front of it, such as `SKIP_TESTS=1`.
        var before: String
        /// What goes behind it.
        var after: String
        public var note: String

        /// Without its name.
        public var words: String { [before, before.isEmpty || after.isEmpty ? "" : "\u{2026}", after].filter { !$0.isEmpty }.joined(separator: " ") }
        /// The same, ready to be changed: what can be left out is.
        public var start: String {
            let needed = after.replacing(Forms.choice, with: "").trimmingCharacters(in: .whitespaces)
            return [before, needed].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    /// Which program runs the scripts of a `package.json`, and why that one.
    public struct Runner: Equatable, Sendable {
        public var name: String
        public var why: String
    }

    public var key: Key
    /// The top of the project it belongs to.
    public var project: String
    /// Where it is run.
    public var folder: String
    /// Where in the project it lives, as the list says it.
    public var place: String
    /// How many folders down that is.
    public var depth: Int
    public var line: Int?
    /// The command it stands for.
    public var stands: String?
    /// The commands that npm runs before and after it by itself.
    public var before: String?
    public var after: String?
    /// What it says it does.
    public var about = ""
    /// The rest of what it says, which only counts for whether to ask.
    public var more = ""
    /// What it warns of, in its own words.
    public var warning: String?
    public var ways: [Way] = []
    /// It says what `--dry-run` does.
    public var explainsDryRun = false
    /// What runs a file that is not marked as a program.
    public var program: [String] = []
    public var runner: Runner?
    /// For script files.
    public var changed: Date?

    public init(_ key: Key, project: String, folder: String, place: String, depth: Int = 0) {
        (self.key, self.project, self.folder, self.place, self.depth) = (key, project, folder, place, depth)
    }

    public var name: String { key.name }

    /// The start of what it says, for a row.
    public var summary: String {
        let sentences = Sentences.split(about)
        guard var first = sentences.first else { return stands ?? "" }
        // "DEV ONLY." alone does not say what it does.
        if sentences.count > 1, first.split(separator: " ").count < 3 { first += " " + sentences[1] }
        let short = first.firstRange(of: ": ").map { String(first[..<$0.lowerBound]) }.flatMap { $0.count >= 8 ? $0 : nil } ?? first
        return short.hasSuffix(".") && !short.hasSuffix("..") ? String(short.dropLast()) : short
    }

    // MARK: Running it

    /// It never says that it can be called without words, and it names some that only the person knows.
    public var needsWords: Bool { !ways.contains(where: \.after.isEmpty) && ways.contains { Self.blank(in: $0.start) != nil } }

    /// The first `<something>` that is still to be filled in.
    public static func blank(in words: String) -> NSRange? {
        words.firstMatch(of: Forms.blank).map { NSRange($0.range, in: words) }
    }

    /// Without its name and what follows, for the field.
    public var opening: String {
        switch key.kind {
        case .file: place.isEmpty || depth == 0 ? "" : place + "/"
        case .package: "\(runner?.name ?? "npm") run "
        case .composer: "composer run "
        case .make: "make "
        }
    }

    /// What is typed in Warp.
    public func command(_ words: String = "") -> String {
        let words = Shown.text(words).trimmingCharacters(in: .whitespaces)
        var (settings, rest) = ([Substring](), words[...])
        // Variables of make come after its target.
        if key.kind != .make {
            while let first = ShellWords.first(in: rest), first.text.prefixMatch(of: Forms.setting) != nil {
                settings.append(first.text)
                rest = first.rest
            }
        }
        var parts = settings.map(String.init)
        switch key.kind {
        case .package: parts += [runner?.name ?? "npm", "run", ShellWords.quoted(name)]
        case .composer: parts += ["composer", "run", ShellWords.quoted(name)]
        case .make: parts += ["make", ShellWords.quoted(name)]
        case .file:
            let path = key.file.hasPrefix(folder + "/") ? String(key.file.dropFirst(folder.count + 1)) : key.file
            // Without a slash the shell would look for a program of that name.
            parts += program.map(ShellWords.quoted) + [ShellWords.quoted(program.isEmpty && !path.contains("/") || path.hasPrefix("-") ? "./" + path : path)]
        }
        if !rest.isEmpty {
            // Otherwise npm and composer keep options for themselves.
            let isKept = key.kind == .composer || key.kind == .package && (runner?.name ?? "npm") == "npm"
            if isKept, rest != "--", !rest.hasPrefix("-- ") { parts.append("--") }
            parts.append(String(rest))
        }
        return parts.joined(separator: " ")
    }

    /// The same for anywhere else, with the folder it needs.
    public func copied(_ words: String = "") -> String { "cd \(ShellWords.quoted(folder)) && \(command(words))" }

    // MARK: Asking first

    /// Why running it asks once more. Nil when it does not.
    public func asks(_ words: String = "") -> String? {
        if explainsDryRun, ShellWords.all(in: words).contains("--dry-run") { return nil }
        let said = [warning ?? "", about, more] + ways.filter { isCalled($0, words) }.map(\.note)
        return said.lazy.compactMap(Risk.said).first ?? Risk.named(name) ?? [before, stands, after].lazy.compactMap { $0.flatMap(Risk.commanded) }.first
    }

    /// Whether these words call it that way: what is not left to the person is all there.
    private func isCalled(_ way: Way, _ words: String) -> Bool {
        func parts(_ text: String) -> [String] { ShellWords.all(in: text.replacing(Forms.choice, with: "").replacing(Forms.blank, with: " ")) }
        let fixed = parts(way.before) + parts(way.after), given = ShellWords.all(in: words)
        return fixed.isEmpty ? given.isEmpty == way.start.isEmpty : fixed.allSatisfy(given.contains)
    }
}

/// Guesses from words whether something is sent out, or lost.
enum Risk {
    /// Each with what is said when it is only a name, and how it is written of one thing that does it.
    private static let words: [(stem: String, does: String, verb: String)] = [
        ("deploy", "sends something out", "deploys"), ("publish", "sends something out", "publishes"), ("push", "sends something out", "pushes"),
        ("release", "releases something", "releases"), ("restore", "restores something", "restores"), ("reset", "resets something", "resets"),
        ("drop", "deletes something", "drops"), ("delete", "deletes something", "deletes"), ("destroy", "deletes something", "destroys"),
        ("wipe", "deletes something", "wipes"), ("erase", "deletes something", "erases"), ("prune", "deletes something", "prunes"),
        ("purge", "deletes something", "purges"), ("overwrite", "overwrites something", "overwrites"), ("migrate", "changes a database", "migrates"),
        ("rollback", "changes a database", "rolls back"), ("fresh", "starts afresh", "starts afresh"), ("migration", "changes a database", "migrates"),
        ("migrations", "changes a database", "migrates"),
    ]
    /// "For deploying the site" says so, too.
    private static func ing(_ stem: String) -> String {
        if ["drop", "reset"].contains(stem) { return stem + stem.suffix(1) + "ing" }
        return stem == "rollback" ? "rolling" : (stem.hasSuffix("e") ? String(stem.dropLast()) : stem) + "ing"
    }
    private static let adjectives = ["destructive", "irreversible"]
    private static let openers: Set<String> = ["and", "then", "or", "to", "it", "this", "that", "script", "which", "will", "also", "&", "+"]
    private static let refusals: Set<String> = ["never", "not", "no", "without", "nothing", "doesn't", "don't", "won't", "cannot", "can't", "non"]

    private static func pieces(_ text: String) -> [String] {
        // `dbReset` is two words, `db:reset` too.
        text.replacing(Forms.joined) { "\($0.output.1) \($0.output.2)" }.lowercased().split { !$0.isLetter }.map(String.init)
    }

    private static func found(_ text: String) -> String? {
        let pieces = pieces(text)
        for (index, piece) in pieces.enumerated() where index == 0 || !refusals.contains(pieces[index - 1]) {
            if let word = words.first(where: { $0.stem == piece || $0.verb == piece }) { return word.does }
        }
        return nil
    }

    static func named(_ name: String) -> String? { found(name).map { "Its name says it \($0)" } }

    /// The words of a command, without its options and the folders of its paths.
    static func commanded(_ command: String) -> String? {
        for word in command.split(whereSeparator: \.isWhitespace) where !word.hasPrefix("-") {
            if let does = found((String(word) as NSString).lastPathComponent) { return "Its command says it \(does)" }
        }
        return nil
    }

    /// Only where it says what is done: "a release" is a thing, "releases it" is not.
    static func said(in text: String) -> String? {
        for sentence in Sentences.split(text) {
            // Each word with whether something ends right before it.
            var tokens: [(word: String, isFirst: Bool, ends: Bool)] = []
            for part in sentence.split(whereSeparator: \.isWhitespace) {
                let isOpening = part.first.map { "(,;:\"\u{201C}".contains($0) } ?? false
                let word = part.trimmingCharacters(in: CharacterSet(charactersIn: "(),;:.!?\"'`\u{201C}\u{201D}"))
                let isEnd = part.last.map { "),;:.!?".contains($0) } ?? false
                if word.isEmpty { continue }
                tokens.append((word, tokens.last.map { isOpening || $0.ends } ?? true, isEnd))
            }
            func isRefused(_ index: Int) -> Bool { tokens[max(0, index - 3)..<index].contains { refusals.contains($0.word.lowercased()) } }
            let adjective = tokens.indices.lazy.compactMap { index in adjectives.first { $0 == tokens[index].word.lowercased() && !isRefused(index) } }.first
            var (clause, plain): (String?, String?)
            for (index, token) in tokens.enumerated() where clause == nil && !isRefused(index) {
                let word = token.word.lowercased()
                let last = index == 0 ? "" : tokens[index - 1].word.lowercased()
                // In brackets it is about what comes of it: "a binary (for deploying)".
                let doing = index == 0 || ["for", "by"].contains(last) && (index == 1 || !tokens[index - 1].isFirst) ? words.first { ing($0.stem) == word } : nil
                guard doing != nil || token.isFirst || openers.contains(last),
                    // "Delete the last one if it stops" further on is said to the person.
                    let risk = doing ?? words.first(where: { $0.verb == word || $0.stem == word && (index == 0 || !token.isFirst) }) else { continue }
                if word == risk.verb || doing != nil {
                    var rest: [String] = [risk.verb]
                    var next = index
                    while !tokens[next].ends, next + 1 < tokens.count, rest.count < 6, !["and", "or", "so", "from", "then"].contains(tokens[next + 1].word.lowercased()) {
                        next += 1
                        rest.append(tokens[next].word)
                    }
                    clause = rest.count > 1 ? rest.joined(separator: " ") : risk.does
                } else if plain == nil {
                    plain = risk.does
                }
            }
            let parts = [adjective.map { "is " + $0 }, clause ?? plain].compactMap(\.self)
            if !parts.isEmpty { return "It says it " + parts.joined(separator: " and ") }
        }
        return nil
    }
}

/// What is typed must be all that is seen.
enum Shown {
    /// Takes no room, or turns the order of what follows around.
    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0..<0x20, 0x7F..<0xA0, 0x202A...0x202E, 0x2066...0x2069, 0x2028, 0x2029, 0xFEFF: true
        default: false
        }
    }

    static func isPlain(_ text: String) -> Bool { !text.unicodeScalars.contains(where: isHidden) }

    /// In one line, without what is hidden.
    static func text(_ text: String) -> String {
        isPlain(text) ? text : text.split(whereSeparator: { $0.isNewline || $0 == "\t" }).map { String(String.UnicodeScalarView($0.unicodeScalars.filter { !isHidden($0) })) }.joined(separator: " ")
    }

    private static let (longest, widest) = (500, 40)

    /// A line of a comment. Nobody wrote more than this, and looking through it would take long.
    static func line(_ text: String) -> String {
        var (line, spaces) = (String.UnicodeScalarView(), 0)
        for scalar in text.unicodeScalars.prefix(20_000) where scalar == "\t" || !isHidden(scalar) {
            spaces = scalar.properties.isWhitespace ? spaces + 1 : 0
            if spaces <= widest { line.append(scalar) }
            if line.count >= longest { break }
        }
        return String(line)
    }
}

/// Words as a shell takes them apart.
enum ShellWords {
    /// The first word with its quotes, and what comes after it.
    static func first(in text: Substring) -> (text: Substring, rest: Substring)? {
        let text = text.drop(while: \.isWhitespace)
        var (index, quote) = (text.startIndex, Character?.none)
        while index < text.endIndex {
            let letter = text[index]
            if let open = quote {
                if letter == open { quote = nil } else if letter == "\\", open == "\"" { index = text.index(after: index) }
            } else if letter == "\"" || letter == "'" {
                quote = letter
            } else if letter == "\\" {
                index = text.index(after: index)
            } else if letter.isWhitespace {
                break
            }
            if index < text.endIndex { index = text.index(after: index) }
        }
        return index == text.startIndex ? nil : (text[..<index], text[index...].drop(while: \.isWhitespace))
    }

    static func all(in text: String) -> [String] {
        var (words, rest) = ([String](), text[...])
        while let first = first(in: rest) { (words, rest) = (words + [String(first.text)], first.rest) }
        return words
    }

    /// Only where it is needed, so that what is shown looks like what one would type.
    static func quoted(_ word: String) -> String {
        word.wholeMatch(of: Forms.plainWord) != nil ? word : PathForms.shellQuoted(word)
    }
}

enum Sentences {
    /// At a full stop that a new sentence follows.
    static func split(_ text: String) -> [String] {
        var (all, start) = ([String](), text.startIndex)
        for match in text.matches(of: Forms.sentenceEnd) {
            all.append(text[start..<match.range.upperBound].trimmingCharacters(in: .whitespaces))
            start = match.range.upperBound
        }
        let last = text[start...].trimmingCharacters(in: .whitespaces)
        return last.isEmpty ? all : all + [last]
    }
}
