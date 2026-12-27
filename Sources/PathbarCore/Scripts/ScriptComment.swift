import Foundation

/// What a script says about itself in the comment at its top, or a target in the lines above it.
struct ScriptComment: Equatable {
    var about = ""
    var warning: String?
    var ways: [Script.Way] = []
    var explainsDryRun = false
    /// What is left out of `about`.
    var more = ""
    /// The path it is called by in its own words, such as `scripts/dev.sh`.
    var usedPath: String?

    /// `lines` are without their comment signs, but with the spaces after them. `isMake` when it is called with make.
    init(_ lines: [String], name: String, isMake: Bool = false) {
        let lines = lines.prefix(200).map(Shown.line)
        // Only where it is said what it does, not that there is none.
        explainsDryRun = lines.contains { $0.contains("--dry-run") && $0.firstMatch(of: Forms.noDryRun) == nil && $0.prefixMatch(of: Forms.dryRun) != nil }
        var paragraphs: [[String]] = [[]]
        var isNote = false
        var calls: [(raw: String, call: Call, note: String?, line: Int)] = []
        var (section, heading, notes) = (Section.none, String?.none, [String]())
        for (number, raw) in lines.enumerated() {
            let text = raw.trimmingCharacters(in: .whitespaces)
            // Lines of dashes, and headings between them.
            guard text.contains(where: { $0.isLetter || $0.isNumber }), text.firstMatch(of: Forms.rule) == nil else {
                paragraphs.append([])
                if text.isEmpty, section == .other { section = .none }
                continue
            }
            if text.prefixMatch(of: Forms.notSaid) != nil { continue }
            let isIndented = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } >= 2
            if !isIndented, let match = text.wholeMatch(of: Forms.heading) {
                let word = match.output.1.lowercased()
                section = ["usage", "example", "examples", "run", "use"].contains(word) ? .usage : ["options", "arguments", "requires", "requirements", "prerequisites", "environment", "env", "needs", "notes", "note", "or"].contains(word) ? .other : .none
                if section != .none {
                    if word.hasPrefix("note") { notes.append(String(text.drop { $0 != ":" }.dropFirst())) }
                    isNote = word.hasPrefix("note")
                    paragraphs.append([])
                    continue
                }
            } else if !isIndented, paragraphs.last?.isEmpty == true, section == .usage, Call(text, name, isMake) == nil {
                section = .none
            }
            if text.hasPrefix("# "), text.hasSuffix(":") {
                heading = String(text.dropFirst(2).dropLast())
                continue
            }
            // `restore.sh - puts a backup back` is a title.
            if !isIndented, let title = Self.title(text, name) {
                paragraphs[paragraphs.count - 1].append(title)
                continue
            }
            let bare = text.replacing(Forms.asked, with: "", maxReplacements: 1)
            let isSaid = bare.count != text.count
            if let call = Call(bare, name, isMake), isSaid || section == .usage || isIndented || !call.isProse {
                calls.append((raw, call, heading, number))
                heading = nil
                continue
            }
            // How to call it, but in a way that is not understood.
            if isSaid, text.lowercased().hasPrefix("usage") { continue }
            if let (before, call, after) = Self.inline(text, name, isMake) {
                let sentences = Sentences.split(before + ".")
                let last = String((sentences.last ?? "").dropLast())
                let isPlain = last.wholeMatch(of: Forms.askedInline) != nil
                calls.append((raw, call, isPlain || !isMake ? "" : last, number))
                let kept = isPlain || isMake ? sentences.dropLast().joined(separator: " ") : before + (after.isEmpty ? "" : ".")
                let rest = [kept, after].filter { !$0.isEmpty }.joined(separator: " ")
                if !rest.isEmpty { paragraphs[paragraphs.count - 1].append(rest) }
                continue
            }
            if !isIndented, section == .none { paragraphs[paragraphs.count - 1].append(text) } else if section == .other, isNote { notes.append(text) }
        }
        explain(calls)
        describe(paragraphs.filter { !$0.isEmpty })
        more += " " + Self.clean(notes.joined(separator: " "))
        if ways.contains(where: { ShellWords.all(in: $0.after.replacing(Forms.brackets, with: " ")).contains("--dry-run") && $0.note.firstMatch(of: Forms.noDryRun) == nil }) { explainsDryRun = true }
        if about.isEmpty { about = ways.first { !$0.note.isEmpty }.map { Self.clean($0.note) } ?? "" }
        usedPath = calls.map(\.call.path).first { $0.contains("/") && !$0.hasPrefix(".") && !$0.hasPrefix("/") && !$0.hasPrefix("~") }
    }

    private enum Section { case none, usage, other }

    /// A line that calls it.
    private struct Call: Equatable {
        /// All that was looked at.
        var text: String
        var before: String
        var path: String
        /// What follows its name, with the space.
        var rest: String

        /// "scripts/dev.sh rebuilds the app." is not a way to call it.
        var isProse: Bool {
            guard let next = rest.split(separator: " ").first else { return false }
            if rest.firstMatch(of: Forms.split) != nil { return false }
            return next.allSatisfy(\.isLetter) || !path.contains("/") && !"<[-\"'".contains(next.first!)
        }

        init?(_ text: String, _ name: String, _ isMake: Bool) {
            let text = text.hasPrefix("$ ") ? String(text.dropFirst(2)) : text
            var (rest, before) = (text[...], [Substring]())
            while let word = ShellWords.first(in: rest) {
                if word.text.prefixMatch(of: Forms.setting) != nil {
                    before.append(word.text)
                } else if isMake {
                    guard word.text == "make", let target = ShellWords.first(in: word.rest), target.text == name else { return nil }
                    (self.text, self.before, path, self.rest) = (text, before.joined(separator: " "), "", String(target.text.base[target.text.endIndex...]))
                    return
                } else if (String(word.text) as NSString).lastPathComponent == name {
                    // A path that goes on, or the name of another thing.
                    (self.text, self.before, path, self.rest) = (text, before.joined(separator: " "), String(word.text), String(word.text.base[word.text.endIndex...]))
                    if self.rest.hasSuffix("\\") { return nil }
                    return
                } else if !["sh", "bash", "zsh", "fish", "node", "python", "python3", "ruby", "perl", "swift", "sudo", "deno", "bun"].contains(word.text) {
                    return nil
                }
                rest = word.rest
            }
            return nil
        }
    }

    private static func title(_ text: String, _ name: String) -> String? {
        for own in [name, (name as NSString).deletingPathExtension] where text.hasPrefix(own) {
            if let match = text.dropFirst(own.count).firstMatch(of: Forms.title) { return String(match.output.1) }
        }
        return nil
    }

    /// Behind a colon, such as `Run: sh stats.sh`, up to the end of that sentence.
    private static func inline(_ text: String, _ name: String, _ isMake: Bool) -> (before: String, call: Call, after: String)? {
        for match in text.matches(of: Forms.colon) {
            let sentences = Sentences.split(String(text[match.range.upperBound...]))
            guard var first = sentences.first else { continue }
            if first.hasSuffix("."), !first.hasSuffix("..") { first.removeLast() }
            if let call = Call(first, name, isMake) { return (String(text[..<match.range.lowerBound]), call, sentences.dropFirst().joined(separator: " ")) }
        }
        return nil
    }

    private mutating func explain(_ calls: [(raw: String, call: Call, note: String?, line: Int)]) {
        /// Where the explanation begins in the text after the name.
        func gap(_ rest: String) -> Range<String.Index>? { rest.firstRange(of: Forms.gap) }
        // The longest line of a table has only one space left before its explanation, so the others say where it begins.
        func column(_ index: Int) -> Int? {
            let (raw, call, _, _) = calls[index]
            guard let gap = gap(call.rest), gap.upperBound < call.rest.endIndex else { return nil }
            return raw.count - call.rest.distance(from: gap.upperBound, to: call.rest.endIndex)
        }
        for (index, (raw, call, said, line)) in calls.enumerated() {
            var (words, note) = (call.rest, "")
            if let gap = gap(call.rest) {
                (words, note) = (String(call.rest[..<gap.lowerBound]), String(call.rest[gap.upperBound...]))
            } else if let column = [index - 1, index + 1].lazy.filter({ calls.indices.contains($0) && abs(calls[$0].line - line) == 1 }).compactMap(column).first,
                raw.count > column, column > raw.count - call.rest.count {
                let place = raw.index(raw.startIndex, offsetBy: column)
                if raw[raw.index(before: place)] == " ", raw[place] != " " { (words, note) = (String(raw[raw.index(raw.endIndex, offsetBy: -call.rest.count)..<place]), String(raw[place...])) }
            }
            words = words.trimmingCharacters(in: .whitespaces)
            if note.isEmpty { note = said ?? "" }
            let start = call.text.dropLast(call.rest.count)
            let way = Script.Way(line: words.isEmpty ? String(start) : "\(start) \(words)", before: call.before, after: words, note: Self.clean(note.replacing(Forms.arrow, with: ""), isSentence: false))
            if !ways.contains(where: { $0.line == way.line }) { ways.append(way) }
        }
    }

    private static let most = 300

    private mutating func describe(_ paragraphs: [[String]]) {
        var all = paragraphs.map { lines -> String in
            var lines = lines
            // A title above what it does says less than that.
            if lines.count > 1, lines[0].count <= 48, lines[0].last?.isPunctuation != true, lines[1].first?.isUppercase == true { lines.removeFirst() }
            return Self.clean(lines.joined(separator: " "))
        }
        for index in all.indices where warning == nil {
            let sentences = Sentences.split(all[index])
            guard let place = sentences.firstIndex(where: { $0.firstMatch(of: Forms.warning) != nil }) else { continue }
            warning = sentences[place]
            all[index] = sentences.enumerated().filter { $0.offset != place }.map(\.element).joined(separator: " ")
        }
        all.removeAll(where: \.isEmpty)
        guard let first = all.first else { return }
        let sentences = Sentences.split(first)
        var count = 0
        for sentence in sentences {
            if count > 0, about.count + sentence.count > Self.most { break }
            about += (count == 0 ? "" : " ") + sentence
            count += 1
        }
        // Each ends for itself, also without a full stop.
        more = (sentences.dropFirst(count) + all.dropFirst()).map { $0.last?.isPunctuation == true ? $0 : $0 + "." }.joined(separator: " ")
    }

    /// Without what is only there for the eye.
    static func clean(_ text: String, isSentence: Bool = true) -> String {
        var text = text.replacing(Forms.dash, with: ", ").replacing(Forms.edges, with: "").replacing(Forms.shout, with: ". ").replacing(Forms.spaces, with: " ")
        // In brackets as a whole, or on the way to what is not shown.
        if text.hasPrefix("("), text.hasSuffix(")"), !text.dropFirst().dropLast().contains(where: "()".contains) { text = String(text.dropFirst().dropLast()) }
        if text.hasSuffix(":") { text = text.dropLast() + "." }
        if isSentence, let first = text.first, first.isLowercase, text.prefixMatch(of: Forms.path) == nil { text = first.uppercased() + text.dropFirst() }
        return text
    }

    // MARK: Files

    /// The comment at the top of a script, below the line that says what runs it.
    static func top(of text: String) -> [String] {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropFirst().map(String.init)[...]
        func bare(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces) }
        while let line = lines.first, bare(line).isEmpty || line.hasPrefix("set ") { lines.removeFirst() }
        guard let first = lines.first.map(bare) else { return [] }
        for (open, close) in [("\"\"\"", "\"\"\""), ("'''", "'''"), ("/*", "*/")] where first.hasPrefix(open) {
            var found: [String] = []
            for (index, line) in lines.enumerated() {
                var line = index == 0 ? String(bare(line).dropFirst(open.count)) : line
                let end = line.firstRange(of: close)
                if let end { line = String(line[..<end.lowerBound]) }
                if open == "/*" { line = line.replacing(Forms.star, with: "", maxReplacements: 1) }
                found.append(line)
                if end != nil { return found }
            }
            // It goes on beyond what was read.
            return found
        }
        let sign = first.hasPrefix("//") ? "//" : "#"
        return lines.prefix { $0.hasPrefix(sign) }.map { without($0, sign: sign) }
    }

    static func without(_ line: String, sign: String) -> String {
        let rest = line.dropFirst(sign.count)
        return String(rest.first == " " ? rest.dropFirst() : rest)
    }
}

/// Made once: making them takes far longer than using them, and there are many lines. Matching changes nothing in them.
enum Forms {
    /// It is said to be one already.
    nonisolated(unsafe) static let warned = /^(warning|caution|danger|attention)\s*[:!]\s*/.ignoresCase()
    nonisolated(unsafe) static let dryRun = /\s*(-\w,?\s+)?--dry-run\b/
    nonisolated(unsafe) static let noDryRun = /unsupported|not (yet |really )?(supported|implemented|available|working)|ignored|todo|\bno --dry-run/.ignoresCase()
    nonisolated(unsafe) static let brackets = /[\[\]|]/
    nonisolated(unsafe) static let rule = /[─═]{2}|={3}|-{3}|#{3}|\*{3}/
    nonisolated(unsafe) static let notSaid = /(shellcheck |-\*-|vim?:|SPDX|Copyright|\(c\) )/.ignoresCase()
    nonisolated(unsafe) static let heading = /([A-Za-z]+)[^:]*:/
    nonisolated(unsafe) static let asked = /^\s*(usage|run|example)s?:\s+/.ignoresCase()
    nonisolated(unsafe) static let askedInline = /(then )?(usage|run|use|example|call)( it)?( with)?/.ignoresCase()
    nonisolated(unsafe) static let split = /\s{2,}\S|\s[:#\u{2014}]\s/
    nonisolated(unsafe) static let title = /^\s*(?::|\s[-\u{2013}\u{2014}])\s+(\S.*)$/
    nonisolated(unsafe) static let colon = /:\s+/
    nonisolated(unsafe) static let gap = /\s{2,}|\t+|\s#\s+|\s:\s+|\s\u{2014}\s+/
    nonisolated(unsafe) static let arrow = /^([#-]|->)\s+/
    nonisolated(unsafe) static let warning = /\b(DESTRUCTIVE|WARNING|DANGER|DANGEROUS|CAUTION|IRREVERSIBLE)\b/
    nonisolated(unsafe) static let dash = /\s+[\u{2013}\u{2014}]\s+/
    nonisolated(unsafe) static let edges = /^[\s!*]+|[\s!*]+$/
    nonisolated(unsafe) static let shout = /\.?\s*!{2,}\s*/
    nonisolated(unsafe) static let spaces = /\s{2,}/
    nonisolated(unsafe) static let path = /\S*[._\/`]/
    nonisolated(unsafe) static let star = /^\s*\*+ ?/

    nonisolated(unsafe) static let setting = /[A-Za-z_][A-Za-z0-9_]*=/
    nonisolated(unsafe) static let plainWord = /[A-Za-z0-9_.\/:@+,-]+/
    nonisolated(unsafe) static let blank = /<[^<>\s](?:[^<>]*[^<>\s])?>/
    nonisolated(unsafe) static let choice = /\s*\[[^\[\]]*\](\.\.\.)?/
    nonisolated(unsafe) static let sentenceEnd = /[.!?]\)?\s+(?=[\p{Lu}`"(])/
    nonisolated(unsafe) static let joined = /([a-z0-9])([A-Z])/

    nonisolated(unsafe) static let phony = /\.PHONY\s*:(.*)/
    nonisolated(unsafe) static let target = /([A-Za-z0-9_][^:=#\t]*?)\s*::?(?![:=])([^=#]*)(?:##?\s*(.*))?/
    nonisolated(unsafe) static let targetName = /[A-Za-z0-9_][\w.@+-]*/
}
