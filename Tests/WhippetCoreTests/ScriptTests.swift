import FileIndex
import Foundation
import Testing

@testable import WhippetCore

private func said(_ name: String, _ text: String) -> ScriptComment { ScriptComment(ScriptComment.top(of: text), name: name) }

private func script(_ kind: Script.Kind = .file, _ name: String, in folder: String = "/p", file: String? = nil, _ change: (inout Script) -> Void = { _ in }) -> Script {
    let files: [Script.Kind: String] = [.package: "package.json", .composer: "composer.json", .make: "Makefile", .file: "scripts/" + name]
    var script = Script(.init(kind, file: folder + "/" + (file ?? files[kind]!), name: name), project: folder, folder: folder, place: "scripts", depth: 1)
    change(&script)
    return script
}

@Suite struct ScriptComments {
    @Test func aTableOfWays() {
        let comment = said("release.sh", """
            #!/usr/bin/env bash
            # Cuts a release: bumps the version, writes the changelog entry, commits and tags. It never pushes.
            #
            #   scripts/release.sh 0.2.0              cut v0.2.0
            #   scripts/release.sh 0.2.0 --dry-run    show what would change and the release notes, change nothing
            #   SKIP_TESTS=1 scripts/release.sh 0.2.0 skip the tests (CI has already run them)
            #
            # The notes for the new version are the hand-written entries under "Unreleased".
            set -euo pipefail
            """)
        #expect(comment.about == "Cuts a release: bumps the version, writes the changelog entry, commits and tags. It never pushes.")
        #expect(comment.ways.map(\.line) == ["scripts/release.sh 0.2.0", "scripts/release.sh 0.2.0 --dry-run", "SKIP_TESTS=1 scripts/release.sh 0.2.0"])
        #expect(comment.ways.map(\.words) == ["0.2.0", "0.2.0 --dry-run", "SKIP_TESTS=1 \u{2026} 0.2.0"])
        #expect(comment.ways.map(\.start) == ["0.2.0", "0.2.0 --dry-run", "SKIP_TESTS=1 0.2.0"])
        #expect(comment.ways.map(\.note) == ["cut v0.2.0", "show what would change and the release notes, change nothing", "skip the tests (CI has already run them)"])
        #expect(comment.explainsDryRun)
        #expect(comment.usedPath == "scripts/release.sh")
    }

    @Test func usageExamplesAndAWarning() {
        let comment = said("restore.sh", """
            #!/bin/bash
            # Harbor restore script
            # Downloads a backup from object storage and restores Postgres and/or Redis.
            #
            # !! DESTRUCTIVE — overwrites the target database. !!
            # Use on staging freely; use on production only after a deliberate decision.
            #
            # Usage:
            #   ./restore.sh <remote-backup-path> [--db-only | --redis-only]
            #
            # Examples:
            #   # List available backups first:
            #   rclone ls r2:backups/daily/ --max-depth 1
            #
            #   # Postgres only:
            #   ./restore.sh r2:backups/daily/1 --db-only

            set -euo pipefail
            # Not this one.
            """)
        #expect(comment.about == "Downloads a backup from object storage and restores Postgres and/or Redis.")
        #expect(comment.warning == "DESTRUCTIVE, overwrites the target database.")
        #expect(comment.ways.map(\.line) == ["./restore.sh <remote-backup-path> [--db-only | --redis-only]", "./restore.sh r2:backups/daily/1 --db-only"])
        #expect(comment.ways.first?.start == "<remote-backup-path>")
        #expect(comment.ways.last?.note == "Postgres only")
        #expect(comment.usedPath == nil)
    }

    @Test(arguments: [
        ("stats.sh", "# Prints Lopper launch numbers from GitHub. Run: sh stats.sh", "Prints Lopper launch numbers from GitHub.", ["sh stats.sh"]),
        ("run.sh", "# fit, render, compare: head/run.sh <out folder> <video frames> [fine]. The views are rendered at the same time.", "Fit, render, compare. The views are rendered at the same time.", ["head/run.sh <out folder> <video frames> [fine]"]),
        ("install-app.sh", "# Builds Me and puts it in /Applications.\n# usage: scripts/install-app.sh", "Builds Me and puts it in /Applications.", ["scripts/install-app.sh"]),
        ("path.sh", "# The long render of the path.\n#   scripts/path.sh <path.blend> <folder to write to>", "The long render of the path.", ["scripts/path.sh <path.blend> <folder to write to>"]),
        ("grab.sh", "# grab.sh name : full screen still, only of the demo", "Full screen still, only of the demo", ["grab.sh name"]),
        ("up.sh", "# up.sh - brings everything up", "Brings everything up", []),
        ("dev.sh", "# scripts/dev.sh rebuilds the app.", "scripts/dev.sh rebuilds the app.", []),
        ("x.sh", "set -e\n\n# ----------\n# Does x\n# ----------", "Does x", []),
        ("x.sh", "echo hello", "", []),
    ] as [(String, String, String, [String])]) func forms(_ name: String, _ text: String, _ about: String, _ ways: [String]) {
        let comment = said(name, "#!/bin/sh\n" + text)
        #expect(comment.about == about)
        #expect(comment.ways.map(\.line) == ways)
    }

    @Test func otherLanguages() {
        #expect(said("a.py", "#!/usr/bin/env python3\n\"\"\"Counts the words.\n\nMore.\n\"\"\"\nimport os").about == "Counts the words.")
        #expect(said("a.mjs", "#!/usr/bin/env node\n/**\n * Makes the icons.\n */\nimport 'x'").about == "Makes the icons.")
        #expect(said("a.mjs", "#!/usr/bin/env node\n// Makes the icons.\n").about == "Makes the icons.")
    }

    @Test func windowsLineEnds() { #expect(said("a.sh", "#!/bin/sh\r\n# Does a.\r\n# And b.\r\necho").about == "Does a. And b.") }

    @Test func targets() {
        let targets = MakeTargets.find(in: """
            APP := server
            .PHONY: build dev.up
            # ── Build ─────────────

            # Build the Go binary
            build:
            \tgo build
            build: APP = other

            up: build ## Starts it all
            dev.up:
            bin/server: main.go
            main.o: main.c
            # !! DEV ONLY !! Drop and recreate the public schema (destroys all data).
            # Confirm by passing DB_RESET_CONFIRM=yes:  make db-reset DB_RESET_CONFIRM=yes
            db-reset:
            %.o: %.c
            a b: build
            """)
        #expect(targets.map(\.name) == ["build", "up", "dev.up", "db-reset", "a", "b"])
        #expect(targets.map(\.line) == [6, 10, 11, 16, 18, 18])
        let about = Dictionary(targets.map { ($0.name, $0.comment.about) }) { first, _ in first }
        #expect(about["build"] == "Build the Go binary")
        #expect(about["up"] == "Starts it all")
        #expect(about["db-reset"] == "DEV ONLY. Drop and recreate the public schema (destroys all data).")
        let ways = targets.first { $0.name == "db-reset" }?.comment.ways
        #expect(ways?.map(\.line) == ["make db-reset DB_RESET_CONFIRM=yes"])
        #expect(ways?.map(\.note) == ["Confirm by passing DB_RESET_CONFIRM=yes"])
    }
}

@Suite struct ScriptCommands {
    @Test func whatIsTyped() {
        let npm = script(.package, "dev:worker") { $0.runner = .init(name: "npm", why: "") }
        #expect(npm.command() == "npm run dev:worker")
        #expect(npm.command("--port 3") == "npm run dev:worker -- --port 3")
        #expect(npm.command("-- --port 3") == "npm run dev:worker -- --port 3")
        #expect(npm.command("A=1 B=\"x y\" --port 3") == "A=1 B=\"x y\" npm run dev:worker -- --port 3")
        for name in ["pnpm", "yarn", "bun"] {
            #expect(script(.package, "dev") { $0.runner = .init(name: name, why: "") }.command("--port 3") == "\(name) run dev --port 3")
        }
        #expect(script(.composer, "test").command("--filter A") == "composer run test -- --filter A")
        #expect(script(.make, "up").command("DB=x") == "make up DB=x")
        #expect(script(.file, "dev.sh").command() == "scripts/dev.sh")
        #expect(script(.file, "dev.sh").command("SKIP=1 0.2.0") == "SKIP=1 scripts/dev.sh 0.2.0")
        #expect(script(.file, "dev.sh") { $0.program = ["bash"] }.command("a") == "bash scripts/dev.sh a")
        #expect(script(.file, "dev.sh", file: "dev.sh").command() == "./dev.sh")
        #expect(script(.file, "dev.sh", file: "dev.sh") { $0.program = ["bash", "-e"] }.command() == "bash -e dev.sh")
    }

    /// Whatever a project calls its things, the shell takes it as one word.
    @Test func namesAreOnlyNames() {
        #expect(script(.package, "it's; echo hi").command() == #"npm run 'it'\''s; echo hi'"#)
        #expect(script(.file, "$(x) y.sh").command() == "'scripts/$(x) y.sh'")
        #expect(script(.file, "a.sh") { $0.program = ["bash;", "`x`"] }.command() == "'bash;' '`x`' scripts/a.sh")
        #expect(script(.file, "-a.sh", file: "-a.sh") { $0.program = ["sh"] }.command() == "sh ./-a.sh")
        #expect(script(.file, "dev.sh").command("a\nb") == "scripts/dev.sh a b")
    }

    @Test func words() {
        #expect(ShellWords.all(in: #"a "b c" d\ e 'f "g'  h"#) == ["a", "\"b c\"", "d\\ e", "'f \"g'", "h"])
        #expect(ShellWords.all(in: "\"open") == ["\"open"])
        #expect(ShellWords.all(in: "end\\") == ["end\\"])
        #expect(Script.blank(in: "a <the path> b") == NSRange(location: 2, length: 10))
        #expect(Script.blank(in: "a < in > out") == nil)
    }

    @Test func needsWords() {
        func ways(_ after: String...) -> Script { script(.file, "a.sh") { $0.ways = after.map { Script.Way(line: "", before: "", after: $0, note: "") } } }
        #expect(ways("<path> [--db]", "r2:x").needsWords)
        #expect(!ways("", "<path>").needsWords)
        #expect(!ways("0.2.0").needsWords)
        #expect(!ways("[<path>]").needsWords)
        #expect(!ways().needsWords)
    }
}

@Suite struct ScriptRisks {
    @Test(arguments: [
        ("release.sh", "Cuts a release: bumps the version. It never pushes.", "Its name says it releases something"),
        ("appcast.sh", "Builds the update feed for a release: a signed zip.", nil),
        ("cert.sh", "Makes a stable certificate for releases, once.", nil),
        ("cask.sh", "Prints the cask for a published release, with its checksum.", nil),
        ("db-reset", "DEV ONLY. Drop and recreate the public schema (destroys all data).", "It says it destroys all data"),
        ("x.sh", "Builds it and pushes the tag to GitHub.", "It says it pushes the tag to GitHub"),
        ("x.sh", "Builds it, without pushing or deploying anything.", nil),
        ("x.sh", "A non-destructive look.", nil),
        ("x.sh", "Draws what is missing; delete the last one if it was stopped.", nil),
        ("x.sh", "Full fresh environment: wipe schema, seed.", nil),
        ("x.sh", "Stop and delete the database.", "It says it deletes something"),
        ("x.sh", "Deploy to staging.", "It says it sends something out"),
        ("dbMigrate", "", "Its name says it changes a database"),
        ("no-push", "", nil),
        ("clean", "Clean build artifacts", nil),
        ("x.sh", "Build a static binary (for deploying to a server).", nil),
        ("seed", "Run the seed binary, appends new users.", nil),
    ] as [(String, String, String?)]) func reasons(_ name: String, _ about: String, _ reason: String?) {
        #expect(script(.file, name) { $0.about = about }.asks() == reason)
    }

    @Test func warnings() {
        #expect(script(.file, "load.sh") { $0.warning = "DESTRUCTIVE, overwrites the target database." }.asks() == "It says it is destructive and overwrites the target database")
    }

    @Test(arguments: [
        ("wrangler deploy", "sends something out"), ("next build && npm publish", "sends something out"), ("node scripts/migrate.mjs", "changes a database"),
        ("drizzle-kit push", "sends something out"), ("cargo build --release", nil), ("tsc --noEmit", nil),
    ] as [(String, String?)]) func commands(_ command: String, _ does: String?) {
        #expect(script(.package, "go") { $0.stands = command }.asks() == does.map { "Its command says it " + $0 })
    }

    /// Only a script that explains a dry run is believed to have one.
    @Test func dryRuns() {
        let explained = script(.file, "release.sh") { $0.explainsDryRun = true }
        #expect(explained.asks("0.2.0 --dry-run") == nil)
        #expect(explained.asks("0.2.0") != nil)
        #expect(explained.asks("0.2.0 '--dry-run x'") != nil)
        #expect(script(.file, "release.sh").asks("0.2.0 --dry-run") != nil)
    }
}

@Suite struct ScriptMemory {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func newestFirst() {
        var runs = ScriptRuns()
        runs.record(script(.file, "a.sh"), words: "1", now: now)
        runs.record(script(.file, "b.sh"), words: "", now: now + 1)
        runs.record(script(.file, "a.sh"), words: " 2 ", now: now + 2)
        runs.record(script(.file, "a.sh"), words: "1", now: now + 3)
        #expect(runs.all.map(\.key.name) == ["a.sh", "b.sh"])
        #expect(runs.all.first?.words.map(\.text) == ["1", "2"])
        #expect(runs.all.first?.last == "1")
        runs.forget(script(.file, "a.sh").key)
        #expect(runs.all.map(\.key.name) == ["b.sh"])
    }

    @Test(arguments: ["--token abc", "--api-key=abc", "TOKEN=abc", "GITHUB_TOKEN=x", "sk-abc", "ghp_0123", "-H \"Bearer eyJhbGci\"", "-H \"Authorization: Basic abc\"", "https://me:word@host", "--password 'a b'", "a8f5f167f44f4964e6c998dee827110c"])
    func secretsAreNotKept(_ words: String) {
        var runs = ScriptRuns()
        runs.record(script(.file, "a.sh"), words: words, now: now)
        #expect(runs.all.count == 1)
        #expect(runs.all.first?.words.isEmpty == true)
        #expect(runs.all.first?.last == nil)
    }

    @Test(arguments: ["0.2.0 --dry-run", "--port 4321", "r2:harbor-backups/daily/20260304_020000Z", "DB_RESET_CONFIRM=yes", "https://example.com/a", "keyboard", "--keep"])
    func plainWordsAreKept(_ words: String) { #expect(!ScriptRuns.looksSecret(words)) }

    @Test func filesThatMoveAndGo() throws {
        var usage = Usage(home: "/h")
        usage.runs.record(script(.file, "a.sh", in: "/h/p"), words: "", now: now)
        usage.runs.record(script(.package, "dev", in: "/h/q"), words: "", now: now)
        usage.moved(from: "/h/p", to: "/h/new")
        #expect(usage.runs.all.map(\.project) == ["/h/q", "/h/new"])
        #expect(usage.runs.all.last?.key.file == "/h/new/scripts/a.sh")
        usage.moved(from: "/h/new/scripts/a.sh", to: "/h/new/scripts/b.sh")
        #expect(usage.runs.all.last?.key.name == "b.sh")
        let memory = usage.forget("/h/new")
        #expect(usage.runs.all.count == 1)
        usage.remember(memory)
        #expect(usage.runs.all.count == 2)
        let kept = try JSONDecoder().decode(Usage.self, from: JSONEncoder().encode(usage))
        #expect(kept == usage)
    }

    /// What was remembered before there were scripts stays.
    @Test func olderFiles() throws {
        let data = try JSONEncoder().encode(Usage(home: "/h"))
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["ran"] = nil
        let usage = try JSONDecoder().decode(Usage.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(usage == Usage(home: "/h"))
        #expect(usage.runs.all.isEmpty)
    }
}

/// A folder of made-up projects, gone with the test.
private final class Projects {
    let home: String

    init(_ files: [String: String], programs: [String] = []) {
        let path = NSTemporaryDirectory() + "whippet-scripts-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        home = realpath(path, nil).map { String(cString: $0) }!
        for (name, text) in files {
            let path = home + "/" + name
            try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try! text.write(toFile: path, atomically: false, encoding: .utf8)
        }
        for name in programs { chmod(home + "/" + name, 0o755) }
    }

    deinit { try? FileManager.default.removeItem(atPath: home) }

    func finder(git: GitReader? = nil) -> ScriptFinder { ScriptFinder(home: home, rules: IndexRules(home: home), git: git, hasAccess: true) }
    func date(_ name: String, _ time: Double) { try! FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: home + "/" + name) }
}

@Suite struct FindingScripts {
    private static let hello = "#!/bin/bash\n# Says hello.\necho hello\n"

    @Test func everyKind() throws {
        let place = Projects([
            "p/.git/HEAD": "", "p/Makefile": "# Build it\nbuild:\n\ttrue\n", "p/dev.sh": Self.hello, "p/scripts/a.sh": Self.hello, "p/scripts/notes.sh": "no first line\n",
            "p/web/package.json": "{\n  \"scripts\": {\n    \"dev\": \"astro dev\",\n    \"predev\": \"x\",\n    \"b\\u0075ild\": \"astro build\"\n  }\n}\n", "p/web/package-lock.json": "{}",
            "p/api/composer.json": "{\"scripts\": {\"post-install-cmd\": \"x\", \"test\": [\"@lint\", \"phpunit\"]}, \"scripts-descriptions\": {\"test\": \"Runs the tests\"}}",
            "p/node_modules/x/package.json": "{\"scripts\": {\"no\": \"x\"}}", "p/vendor/x.sh": Self.hello, "p/.hidden/x.sh": Self.hello, "p/sub/.git/HEAD": "", "p/sub/x.sh": Self.hello,
            "p/a/b/c/deep.sh": Self.hello, "p/run": Self.hello, "p/readme": Self.hello,
        ], programs: ["p/dev.sh", "p/run"])
        let project = place.home + "/p"
        let near = place.finder().find(in: project, isWhole: false)
        #expect(near.scripts.map(\.name) == ["build", "dev.sh", "run", "test", "a.sh", "build", "dev"])
        #expect(near.scripts.map(\.place) == ["Makefile", "p", "p", "api", "scripts", "web", "web"])
        #expect(near.scripts.map { $0.command() } == ["make build", "./dev.sh", "./run", "composer run test", "bash scripts/a.sh", "npm run build", "npm run dev"])
        let dev = try #require(near.scripts.last), test = try #require(near.scripts.first { $0.name == "test" })
        #expect(dev.folder == project + "/web")
        #expect(dev.line == 3)
        #expect(dev.runner == .init(name: "npm", why: "from package-lock.json"))
        #expect(test.about == "Runs the tests")
        #expect(test.stands == "@lint && phpunit")
        let all = place.finder().find(in: project, isWhole: true)
        #expect(all.scripts.map(\.name) == near.scripts.map(\.name) + ["deep.sh"])
        #expect(place.finder().find(in: project, here: project + "/a/b/c", isWhole: false).scripts.last?.name == "deep.sh")
        #expect(place.finder().project(of: project + "/web/package.json") == project)
        #expect(place.finder().project(of: project + "/sub/x.sh") == project + "/sub")
        #expect(place.finder().project(of: place.home) == nil)
        for script in all.scripts { #expect(place.finder().script(script.key, project: project) == script) }
    }

    @Test func whichRunner() {
        let manifest = "{\"scripts\": {\"dev\": \"x\"}}"
        let place = Projects([
            "a/package.json": manifest, "a/pnpm-lock.yaml": "", "a/package-lock.json": "{}", "b/package.json": "{\"packageManager\": \"yarn@4.1.0\", \"scripts\": {\"dev\": \"x\"}}", "b/bun.lock": "",
            "b/apps/web/package.json": manifest, "c/package.json": manifest, "c/apps/web/package.json": manifest, "c/bun.lockb": "", "d/package.json": manifest,
        ])
        place.date("a/pnpm-lock.yaml", 2000)
        place.date("a/package-lock.json", 1000)
        func runners(_ name: String) -> [String] { place.finder().find(in: place.home + "/" + name, isWhole: true).scripts.compactMap { $0.runner.map { "\($0.name), \($0.why)" } } }
        #expect(runners("a") == ["pnpm, from pnpm-lock.yaml, the newer lock file"])
        #expect(runners("b") == ["yarn, named in package.json", "yarn, named in the project's package.json"])
        #expect(runners("c") == ["bun, from bun.lockb", "bun, from bun.lockb"])
        #expect(runners("d") == ["npm, no lock file here"])
    }

    /// A script that says it is called from a folder further down is run there.
    @Test func whereItIsRun() {
        let place = Projects(["p/.git/HEAD": "", "p/web/scripts/x.sh": "#!/bin/sh\n# Does x.\n#   scripts/x.sh now\n", "p/web/scripts/y.sh": Self.hello], programs: ["p/web/scripts/x.sh"])
        let found = place.finder().find(in: place.home + "/p", isWhole: true).scripts
        #expect(found.map(\.folder) == [place.home + "/p/web", place.home + "/p"])
        #expect(found.map { $0.command() } == ["scripts/x.sh", "bash web/scripts/y.sh"])
    }

    @Test func strangeFiles() {
        let place = Projects([
            "p/package.json": "not json", "p/composer.json": "[1]", "p/a/package.json": "{\"scripts\": {\"a\\nb\": \"x\", \"-x\": \"y\", \"ok\": 3, \"\": \"z\"}}", "p/bad.sh": "#!\n", "p/env.sh": "#!/usr/bin/env -S python3 -u\n",
            "p/b/package.json": "{\"other\": {\"scripts\": {\"dev\": 1}}, \"x\": [\"scripts\", {\"dev\": 2}],\n\"scripts\": {\"say \\\"hi\\\"\": \"x\"}}",
        ])
        let found = place.finder().find(in: place.home + "/p", isWhole: true).scripts
        #expect(found.map { $0.command() } == ["python3 -u env.sh", "npm run 'say \"hi\"'"])
        #expect(found.last?.line == 2)
        #expect(ScriptFinder.program("/bin/zsh -f") == ["zsh", "-f"])
        #expect(ScriptFinder.program("/usr/bin/env A=1 node") == ["node"])
    }

    @Test(.enabled(if: GitReader.find() != nil)) func whatGitLeavesOut() throws {
        let place = Projects(["p/.gitignore": "scratch/\nlocal.sh\n", "p/scratch/a.sh": Self.hello, "p/local.sh": Self.hello, "p/kept.sh": Self.hello])
        let git = try #require(GitReader.find()), run = Process()
        (run.executableURL, run.arguments, run.standardError) = (URL(filePath: git.program), ["init", "-q", place.home + "/p"], FileHandle.nullDevice)
        try run.run()
        run.waitUntilExit()
        #expect(place.finder(git: git).find(in: place.home + "/p", isWhole: true).scripts.map(\.name) == ["kept.sh"])
        #expect(place.finder().find(in: place.home + "/p", isWhole: true).scripts.count == 3)
    }
}

@Suite struct ScriptLists {
    @Test func `a short first sentence brings the next one along`() {
        var script = Script(.init(.make, file: "/p/Makefile", name: "db-reset"), project: "/p", folder: "/p", place: "Makefile")
        script.about = "DEV ONLY. Drop and recreate the database. Then seed it."
        #expect(script.summary == "DEV ONLY. Drop and recreate the database")
        script.warning = "WARNING: destroys the data."
        #expect(ScriptSheet(script, words: "", isTyping: false, run: nil, home: "/h").warning == "It says: destroys the data.")
    }

    @Test func `actions are as drawn, in three groups`() {
        let all = ItemAction.available(forScriptIn: "Zed", wasRun: true)
        #expect(all.map(\.title) == ["Run", "Add words", "Copy the command", "Open it in Zed", "Show in Finder", "Show its folder here", "Forget that it was run"])
        #expect(all.map(\.group) == [0, 0, 2, 2, 2, 2, 3])
        #expect(ItemAction.available(forScriptIn: nil, wasRun: false).map(\.title) == ["Run", "Add words", "Copy the command", "Show in Finder", "Show its folder here"])
        let folder = LauncherRow(path: "/p", name: "p", isFolder: true)
        #expect(ItemAction.available(for: folder, commands: [], isPinned: false, canChange: true, isProject: true).map(\.title).prefix(3) == ["Go in", "Open in Finder", "Run a script"])
        #expect(!ItemAction.available(for: folder, commands: [], isPinned: false, canChange: true).contains(.scripts))
    }

    private let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))
    private var calendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt; return calendar }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func one(_ name: String, _ place: String, _ depth: Int, project: String = "/h/code/edge") -> Script {
        Script(.init(.file, file: "\(project)/\(place)/\(name)", name: name), project: project, folder: project, place: place, depth: depth)
    }

    @Test func nearestFirst() {
        let all = [one("z.sh", "edge", 0), one("w.sh", "art", 1), one("a.sh", "scripts", 1), one("b.sh", "scripts", 1), one("t.sh", "scripts/tour", 2), one("f.sh", "a/b/c", 3)]
        var runs = ScriptRuns()
        runs.record(all[2], words: "1", now: now)
        runs.record(all[5], words: "--token x", now: now)
        runs.record(one("gone.sh", "scripts", 1), words: "", now: now)
        let list = builder.scripts(.init(project: "/h/code/edge", scripts: all, isWhole: true), runs: runs)
        #expect(list.sections.map(\.title) == ["Run before", "edge", "scripts", "art", "scripts/tour"])
        #expect(list.rows.map(\.name) == ["f.sh", "a.sh", "z.sh", "a.sh", "b.sh", "w.sh", "t.sh"])
        #expect(list.rows.prefix(2).map(\.detail) == ["a/b/c", "1  scripts"])
        #expect(list.rows.prefix(2).map { $0.script?.wantsWords } == [true, false])
        #expect(Set(list.rows.map(\.id)).count == 7)
        #expect(list.foot == .init("5 to run", "1 more further down"))
        #expect(list.note == "1 more further down, type to find them")
        let here = builder.scripts(.init(project: "/h/code/edge", scripts: all, isWhole: true), runs: ScriptRuns(), here: "/h/code/edge/a/b/c")
        #expect(here.sections.map(\.title) == ["a/b/c", "edge", "scripts", "art", "scripts/tour"])
        #expect(here.note == nil)
        // With nothing near, what is further down is not hidden.
        #expect(builder.scripts(.init(project: "/h/code/edge", scripts: [all[5]], isWhole: true), runs: ScriptRuns()).rows.count == 1)
    }

    @Test func finding() {
        let found = ScriptFinder.Found(project: "/h/code/edge", scripts: [one("recheck.sh", "scripts", 1), one("check", "web", 1), one("check", "a/b/c", 3)], isWhole: true)
        let list = builder.scripts(found, named: "check")
        #expect(list.rows.map { $0.script?.place } == ["web", "a/b/c", "scripts"])
        #expect(list.rows.filter(\.isTall).count == 3)
        #expect(list.foot?.strong == "3 found")
        #expect(builder.scripts(found, named: "web check").rows.count == 1)
        #expect(builder.scripts(found, named: "xyz").empty?.title == "No script named \u{201C}xyz\u{201D}")
        #expect(builder.scripts(.init(project: "/h/code/edge", scripts: [], isWhole: false), named: "x").empty?.choices.isEmpty == true)
    }

    @Test func everywhere() {
        let scripts = [one("dev.sh", "scripts", 1), one("dev", "Makefile", 0, project: "/h/code/form/api"), one("run.sh", "scripts", 1, project: "/h/code/note")]
        var runs = ScriptRuns()
        for (index, script) in scripts.enumerated().reversed() { runs.record(script, words: index == 0 ? "a b" : "", now: now - Double(index) * 86400 * 5) }
        let list = builder.runBefore(scripts, runs: runs, now: now, calendar: calendar)
        #expect(list.sections.map(\.title) == ["Run before, in all projects"])
        #expect(list.rows.map { $0.script?.place } == ["edge  a b", "form/api", "note"])
        #expect(list.rows.map { $0.script?.when } == ["Today at 08:00", "5 days ago", "10 days ago"])
        #expect(list.foot?.strong == "3 run before")
        #expect(builder.runBefore(scripts, runs: runs, named: "run", now: now, calendar: calendar).rows.map(\.name) == ["run.sh"])
        #expect(builder.runBefore([], runs: ScriptRuns()).empty?.title == "Nothing was run yet")
        #expect(builder.nothingToRun(in: "/h/Studies").choices.map(\.title) == ["Open Studies in Warp"])
    }

    @Test func wordsAndTheSheet() {
        var release = one("release.sh", "scripts", 1)
        (release.about, release.explainsDryRun) = ("Cuts a release: tags it.", true)
        release.ways = [.init(line: "scripts/release.sh", before: "", after: "", note: "all"), .init(line: "S=1 scripts/release.sh 1", before: "S=1", after: "1", note: "Skip")]
        var runs = ScriptRuns()
        runs.record(release, words: "0.5.0", now: now - 86400 * 60)
        let list = builder.words(for: release, runs: runs, now: now, calendar: calendar)
        #expect(list.sections.map(\.title) == ["As it explains itself", "Typed before"])
        #expect(list.rows.map(\.name) == ["S=1 \u{2026} 1", "0.5.0"])
        #expect(list.rows.map(\.detail) == ["Skip", "16 November 2026"])
        #expect(list.initial == LauncherList.folderItself)
        #expect(builder.words(for: one("a.sh", "scripts", 1), runs: runs).note == "It does not say which words it takes")
        #expect(release.summary == "Cuts a release")
        let sheet = ScriptSheet(release, words: "S=1 0.6.0", isTyping: false, run: runs[release.key], home: "/h", now: now, calendar: calendar)
        #expect([sheet.folder, sheet.command] == ["cd ~/code/edge", "S=1 scripts/release.sh 0.6.0"])
        #expect(sheet.facts.map(\.label) == ["From", "Last run", "Asks first"])
        #expect(ScriptSheet(release, words: "0.6.0 --dry-run", isTyping: true, run: nil, home: "/h").facts.map(\.label) == ["From"])
        #expect(ScriptSheet(release, words: "", isTyping: true, run: nil, home: "/h").ways.isEmpty)
    }
}

/// What a project says is not to be trusted: what is run is what is shown, and what is risky is asked about.
@Suite struct ScriptSafety {
    private func found(_ files: [String: String]) -> [Script] {
        let place = Projects(files.merging(["p/.git/HEAD": ""]) { old, _ in old })
        return place.finder().find(in: place.home + "/p", isWhole: true).scripts
    }
    private func file(_ comment: String) -> Script {
        found(["p/go.sh": "#!/bin/bash\n" + comment.split(separator: "\n", omittingEmptySubsequences: false).map { "# " + $0 }.joined(separator: "\n") + "\n"])[0]
    }

    /// A quote with an accent on it is still a quote to the shell.
    @Test func quotesWithMarksOnThem() throws {
        let name = "a'\u{301}; echo INJECTED; '"
        #expect(PathForms.shellQuoted(name).unicodeScalars.elementsEqual("'a'\\''\u{301}; echo INJECTED; '\\'''".unicodeScalars))
        let shell = Process(), pipe = Pipe()
        (shell.executableURL, shell.arguments, shell.standardOutput) = (URL(filePath: "/bin/zsh"), ["-fc", "printf %s " + PathForms.shellQuoted(name)], pipe)
        try shell.run()
        #expect(pipe.fileHandleForReading.readDataToEndOfFile() == Data(name.utf8))
    }

    /// Nothing that cannot be seen, or that turns the order of the letters around.
    @Test func whatIsNotSeenIsNotTyped() {
        #expect(found(["p/package.json": #"{"scripts": {"a\u202Eb": "x", "c\u0085d": "x", "e\u2066f": "x", "good": "x\u202Ey\u0007"}}"#]).map(\.name) == ["good"])
        #expect(found(["p/package.json": #"{"scripts": {"good": "x\u202Ey\u0007"}}"#]).first?.stands == "xy")
        #expect(script(.file, "dev.sh").command("a\u{15}b\u{1B}[2J\tc\u{202E}") == "scripts/dev.sh ab[2J c")
        #expect(file("Goes.\n\n  go.sh one\u{15}two   x").ways.map(\.line) == ["go.sh onetwo"])
        #expect(found(["p/go.sh": "#!/bin/bash \u{15}-x\n"]).isEmpty)
    }

    @Test(arguments: [
        ("Rebuilds the demo.\n\nIt drops the database first and deletes all uploads.", "", "It says it drops the database first"),
        ("Rebuilds the demo.\n\nNote: this deletes the uploads.", "", "It says it deletes the uploads"),
        ("Script for deploying the site.", "", "It says it deploys the site"),
        ("Used for resetting the database.", "", "It says it resets the database"),
        ("Looks after it.\n\n  go.sh reset    drops all tables\n  go.sh show     prints them", "reset", "It says it drops all tables"),
        ("Looks after it.\n\n  go.sh reset    drops all tables\n  go.sh show     prints them", "show", nil),
        ("Looks after it.\n\n  go.sh reset    drops all tables\n  go.sh show     prints them", "", nil),
        ("Looks after it.\n\n  go.sh <name>           overwrites the backup\n  go.sh <name> --look    prints it", "monday", "It says it overwrites the backup"),
        ("Deploys the site. There is no --dry-run.", "--dry-run", "It says it deploys the site"),
        ("Deploys the site.\n\n  go.sh --dry-run    not supported yet", "--dry-run", "It says it deploys the site"),
        ("Deploys the site.\n\n  go.sh --dry-run    only shows it", "--dry-run", nil),
        ("Deploys the site.\n\nOptions:\n  -n, --dry-run    only show it", "--dry-run", nil),
        ("Builds it.\n\nIt never pushes.", "", nil),
    ] as [(String, String, String?)]) func askedAbout(_ comment: String, _ words: String, _ reason: String?) {
        #expect(file(comment).asks(words) == reason)
    }

    @Test(arguments: ["db.reset", "db.migrate", "site.deploy"]) func namesWithDots(_ name: String) {
        #expect(script(.package, name).asks() != nil)
        #expect(script(.package, "go") { $0.stands = "npm run " + name }.asks() != nil)
    }

    /// npm runs these by itself.
    @Test func whatRunsWithIt() throws {
        let build = try #require(found(["p/package.json": #"{"scripts": {"build": "tsc", "prebuild": "eslint", "postbuild": "npm publish"}}"#]).first)
        #expect(build.asks() == "Its command says it sends something out")
        #expect(ScriptSheet(build, words: "", isTyping: false, run: nil, home: "/h").stands == "eslint && tsc && npm publish")
        #expect(build.summary == "tsc")
    }

    @Test(arguments: [
        "PGPASSWORD=hunter2", "dbPassword=hunter2", "accessToken=abc", "--dbPassword hunter2", "--pw hunter2", "-p hunter2", "-phunter2", "-u admin:hunter2", "set-password hunter2",
        "https://x.com/?token=abc", "https://x.com/?a=b&apiKey=abc", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", "123456789:AAHdqTcvCH1vGWJxfSeofSAs0K5PALDsaw",
        "https://hooks.slack.com/services/T0/B0/abcdefgh",
    ]) func moreSecrets(_ words: String) { #expect(ScriptRuns.looksSecret(words)) }

    @Test(arguments: ["-p 3000", "-u root", "-p", "src/pages/index.astro --watch", "set-version 1.2.3", "https://x.com/?page=2", "docs/2026/12/27/notes.md"])
    func stillKept(_ words: String) { #expect(!ScriptRuns.looksSecret(words)) }

    /// Only then is the button there.
    @Test func whereSomethingCanBeRun() {
        let place = Projects([
            "web/.git/HEAD": "", "web/package.json": #"{"scripts": {"dev": "x"}}"#, "web/src/a.ts": "", "bare/.git/HEAD": "", "bare/a.txt": "", "deep/.git/HEAD": "", "deep/1/2/3/4/Makefile": "go:\n\ttrue\n",
            "loose/go.sh": "#!/bin/bash\n", "plain/a.txt": "",
        ])
        let finder = place.finder()
        #expect(["web", "web/src", "bare", "deep", "loose", "plain"].map { finder.canRun(in: place.home + "/" + $0) } == [true, true, false, true, true, false])
        #expect(!finder.canRun(in: place.home))
        #expect(["web", "web/package.json", "web/src/a.ts", "bare/a.txt", "plain/a.txt"].map { finder.isLikely(place.home + "/" + $0) } == [true, true, true, false, false])
    }

    /// The list must not change under the highlight once all of the project was read.
    @Test func whereThePersonIs() {
        let hello = "#!/bin/bash\n# Says hello.\n"
        let place = Projects(["p/.git/HEAD": "", "p/go.sh": hello, "p/.github/a/b/deep.sh": hello, "p/.github/scripts/two.sh": hello])
        for (here, name) in [(".github/a/b", "deep.sh"), (".github/scripts", "two.sh")] {
            for isWhole in [false, true] {
                #expect(place.finder().find(in: place.home + "/p", here: place.home + "/p/" + here, isWhole: isWhole).scripts.map(\.name) == ["go.sh", name])
            }
        }
    }

    /// Time that grows with the square of a line's length would take minutes here.
    @Test(.timeLimit(.minutes(1))) func linesWithoutEnd() {
        let gap = String(repeating: " ", count: 100_000)
        let start = ContinuousClock.now
        #expect(MakeTargets.find(in: "# a" + gap + "b\nbuild" + gap + ":" + gap + "x\n\ttrue\nz\(gap)\ntest:\n").last?.name == "test")
        _ = ScriptComment(["a" + gap + "b", "x: go.sh" + gap + "\u{2014}"], name: "go.sh")
        #expect(ManifestScripts.lines(of: "scripts", in: "{\"scripts\": {\"a\": \"\(String(repeating: "x", count: 500_000))\",\n\"b\": \"\"}}")["b"] == 2)
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}
