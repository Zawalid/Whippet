import FileIndex
import Foundation

/// A script in a list.
public struct ScriptRow: Equatable, Sendable {
    public var script: Script
    /// What it is run with: the words of the last time, where that is what is listed.
    public var words = ""
    /// Listed because it was run before.
    public var isAgain = false
    /// It was run with words that were not kept.
    public var lostWords = false
    /// Said below its name.
    public var place: String?
    /// When it was run.
    public var when = ""

    public init(_ script: Script) { self.script = script }

    /// Return asks for words instead of running it.
    public var wantsWords: Bool { lostWords || words.isEmpty && script.needsWords || Script.blank(in: words) != nil }
}

/// Words to call a script with.
public struct WordsRow: Equatable, Sendable {
    public var words: String
    /// What is put in the field.
    public var start: String
    public var note: String
}

extension ListBuilder {
    /// What a project can run: what was run before, then the nearest folders.
    public func scripts(_ found: ScriptFinder.Found, runs: ScriptRuns, here: String? = nil) -> LauncherList {
        var list = LauncherList()
        func isHere(_ script: Script) -> Bool { here != nil && here != found.project && PathForms.parent(script.key.file) == here }
        var near = found.scripts.filter { $0.depth <= ScriptFinder.near || isHere($0) }
        if near.isEmpty { near = found.scripts }
        guard !near.isEmpty else {
            list.empty = found.isWhole ? nothingToRun(in: found.project) : EmptyScreen("Looking for scripts", "in \(title(found.project))")
            return list
        }
        let known = Dictionary(found.scripts.map { ($0.key, $0) }) { first, _ in first }
        let again = runs.all.compactMap { run in known[run.key].map { again($0, run) } }.prefix(Self.mostAgain).map { row -> LauncherRow in
            self.row(row, detail: [row.words, row.script.place].filter { !$0.isEmpty }.joined(separator: "  "))
        }
        list.sections = again.isEmpty ? [] : [LauncherList.Section("Run before", Array(again))]
        // The sort keeps the order for equal ones.
        func rank(_ script: Script) -> Int { isHere(script) ? 0 : 1 + script.depth * 2 + ((script.place as NSString).lastPathComponent == "scripts" ? 0 : 1) }
        var places: [String: Int] = [:]
        for script in near.enumerated().sorted(by: { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }).map(\.element) {
            let row = row(ScriptRow(script), detail: script.summary)
            if let place = places[script.place] { list.sections[place].rows.append(row) } else {
                places[script.place] = list.sections.count
                list.sections.append(LauncherList.Section(script.place, [row]))
            }
        }
        list.sections = list.sections.map { LauncherList.Section($0.title, $0.rows) }
        let more = found.scripts.count - near.count
        if more > 0 { list.note = "\(more.formatted()) more further down, type to find them" }
        list.foot = .init("\(near.count.formatted()) to run", more > 0 ? "\(more.formatted()) more further down" : "")
        return list
    }

    private static let mostAgain = 5

    private func again(_ script: Script, _ run: ScriptRuns.Run) -> ScriptRow {
        var row = ScriptRow(script)
        (row.isAgain, row.words, row.lostWords) = (true, run.last ?? "", run.last == nil)
        return row
    }

    private func row(_ row: ScriptRow, detail: String = "") -> LauncherRow {
        LauncherRow(kind: .script(row), path: row.script.key.file, name: row.script.name, isFolder: false, detail: detail)
    }

    /// The best fitting names first, however far down they are.
    private func matching<T>(_ query: String, _ all: [T], _ name: (T) -> String, _ place: (T) -> String) -> [T] {
        let query = Query(query)
        return all.enumerated().compactMap { index, one -> (rank: Int, index: Int, one: T)? in
            if let kind = query.match(name(one)) { return (kind.rawValue + 1, index, one) }
            // `website dev`, too.
            return query.match(place(one) + " " + name(one)).map { _ in (0, index, one) }
        }.sorted { ($1.rank, $0.index) < ($0.rank, $1.index) }.map(\.one)
    }

    public func scripts(_ found: ScriptFinder.Found, named query: String) -> LauncherList {
        var list = LauncherList()
        let hits = matching(query, found.scripts, \.name, \.place).map { script -> LauncherRow in
            var row = ScriptRow(script)
            row.place = script.place
            return self.row(row)
        }
        if hits.isEmpty {
            let all = found.scripts.count
            list.empty = found.isWhole
                ? EmptyScreen(
                    "No script named \u{201C}\(query)\u{201D}", all == 0 ? "There is nothing to run in \(title(found.project))." : "\(title(found.project)) has \(all.formatted()) with other names.",
                    [.init(.type(""), "Show all", detail: "", keys: ["\u{21A9}"])])
                : EmptyScreen("Looking for scripts", "in \(title(found.project))")
        } else {
            list.sections = [LauncherList.Section("", hits)]
            list.foot = .init("\(hits.count.formatted()) found", "")
        }
        return list
    }

    /// What was run in all projects. `known` are those that are still there.
    public func runBefore(_ known: [Script], runs: ScriptRuns, named query: String = "", now: Date = .now, calendar: Calendar = .current) -> LauncherList {
        var list = LauncherList()
        let scripts = Dictionary(known.map { ($0.key, $0) }) { first, _ in first }
        let base = Self.shared(known.map { PathForms.parent($0.project) ?? "/" })
        var rows = runs.all.compactMap { run -> ScriptRow? in
            guard let script = scripts[run.key] else { return nil }
            var row = again(script, run)
            row.place = [base.count > 1 && script.folder.hasPrefix(base + "/") ? String(script.folder.dropFirst(base.count + 1)) : PathForms.display(script.folder, home: home), row.words]
                .filter { !$0.isEmpty }.joined(separator: "  ")
            row.when = DateGroups.ran(run.date, now: now, calendar: calendar)
            return row
        }
        let all = rows.count
        if !query.isEmpty { rows = matching(query, rows, \.script.name) { $0.place ?? "" } }
        if !rows.isEmpty {
            list.sections = [LauncherList.Section("Run before, in all projects", rows.map { row($0) })]
            list.foot = query.isEmpty ? .init("\(all.formatted()) run before", "") : .init("\(rows.count.formatted()) found", "")
        } else if all > 0 {
            list.empty = EmptyScreen("Nothing named \u{201C}\(query)\u{201D} was run", "Go into a project to find what it can run.", [.init(.type(""), "Show all", keys: ["\u{21A9}"])])
        } else {
            list.empty = EmptyScreen(
                "Nothing was run yet", "Go to a project and press Command-E for what it can run. What you run is then listed here, from all of them.", picture: .terminal,
                [.init(.goUp, "Back to your files", short: "Back", keys: ["\u{21A9}"])])
        }
        return list
    }

    /// The folder that has all of these.
    private static func shared(_ folders: [String]) -> String {
        guard var parts = folders.first?.split(separator: "/") else { return "/" }
        for folder in folders.dropFirst() { parts = Array(zip(parts, folder.split(separator: "/")).prefix { $0 == $1 }.map(\.0)) }
        return "/" + parts.joined(separator: "/")
    }

    /// What can be written behind a script.
    public func words(for script: Script, runs: ScriptRuns, now: Date = .now, calendar: Calendar = .current) -> LauncherList {
        var list = LauncherList()
        func row(_ words: WordsRow) -> LauncherRow { LauncherRow(kind: .words(words), path: script.key.file, name: words.words, isFolder: false, detail: words.note) }
        let own = script.ways.filter { !$0.words.isEmpty }.map { WordsRow(words: $0.words, start: $0.start, note: $0.note) }
        let typed = (runs[script.key]?.words ?? []).map { WordsRow(words: $0.text, start: $0.text, note: DateGroups.day($0.date, now: now, calendar: calendar)) }
        list.sections = [LauncherList.Section("As it explains itself", own.map(row)), LauncherList.Section("Typed before", typed.map(row))].filter { !$0.rows.isEmpty }
        if list.sections.isEmpty { list.note = "It does not say which words it takes" }
        // Nothing is chosen until the person does.
        list.initial = LauncherList.folderItself
        return list
    }

    public func nothingToRun(in folder: String) -> EmptyScreen {
        EmptyScreen(
            "Nothing to run in \(title(folder))", "Pathbar looks for scripts in package.json, a Makefile and composer.json, and for script files such as dev.sh.", picture: .terminal,
            [.init(.openInWarp(folder), "Open \(title(folder)) in Warp", short: "Open in Warp", keys: ["\u{21A9}"])])
    }
}

/// The right side: what a script does, and exactly what will be typed and where.
public struct ScriptSheet: Equatable, Sendable {
    public struct Fact: Equatable, Sendable {
        public var label: String
        public var value: String
    }

    public var title: String
    public var about: String
    public var warning: String?
    /// `cd` and the folder.
    public var folder: String
    public var command: String
    public var stands: String?
    public var ways: [Script.Way]
    public var facts: [Fact]

    /// While words are typed the ways to call it are in the list.
    public init(_ script: Script, words: String, isTyping: Bool, run: ScriptRuns.Run?, home: String, now: Date = .now, calendar: Calendar = .current) {
        (title, about, warning) = (script.name, script.about, script.warning.map { "It says: " + $0.replacing(Forms.warned, with: "") })
        (folder, command, stands) = ("cd " + PathForms.display(script.folder, home: home), script.command(words), script.stands.map { [script.before, $0, script.after].compactMap(\.self).joined(separator: " && ") })
        ways = isTyping ? [] : script.ways
        let file = script.key.file.hasPrefix(script.project + "/") ? String(script.key.file.dropFirst(script.project.count + 1)) : script.key.file
        var facts = [Fact(label: "From", value: file + (script.line.map { ", line \($0)" } ?? ""))]
        if let runner = script.runner { facts.append(Fact(label: "Run with", value: "\(runner.name), \(runner.why)")) }
        if !script.program.isEmpty { facts.append(Fact(label: "Run with", value: "\(script.program.joined(separator: " ")), it is not marked as a program")) }
        if let run { facts.append(Fact(label: "Last run", value: DateGroups.lately(run.date, now: now, calendar: calendar))) }
        if let reason = script.asks(words) { facts.append(Fact(label: "Asks first", value: reason)) }
        if let changed = script.changed { facts.append(Fact(label: "Changed", value: DateGroups.day(changed, now: now, calendar: calendar))) }
        self.facts = facts
    }
}

extension DateGroups {
    /// With the time while that still says something.
    static func lately(_ date: Date, now: Date, calendar: Calendar) -> String {
        let day = day(date, now: now, calendar: calendar)
        return ["Today", "Yesterday"].contains(day) ? sentence(date, now: now, calendar: calendar) : day
    }

    /// At the end of a row: a time, or how long ago.
    static func ran(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return days < 2 ? lately(date, now: now, calendar: calendar) : days < 14 ? "\(days) days ago" : days < 70 ? "\(days / 7) weeks ago" : day(date, now: now, calendar: calendar)
    }
}
