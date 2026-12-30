import AppKit
import FileIndex
import FinderLink
import WhippetCore
import PDFKit

/// Runs the real app on a given folder with scripted keys and prints what happens, for tests and measurements:
/// `Whippet --check <home> [--light] --script "open;type:proj;return;state"`.
/// It keeps its own index, settings and history, and only prints what it would open, copy or delete.
/// Nothing is seen on screen and the keyboard stays where it is, unless `--show` is given, for pictures.
@MainActor
final class Check {
    let home: String
    let store: URL
    private let keeps: Bool
    let defaults: UserDefaults
    private let script: [String]
    private let isLight: Bool
    let hasAccess: Bool
    /// Off unless it is what is checked, since it adds rows of its own.
    let looksInside: Bool
    private var isHeld = false
    private var sessions: [Int] = []
    private weak var search: SearchService?
    private var makeMenuBar: (() -> StatusItemController)?
    private var showWelcome: (() -> Void)?
    private var menuBar: StatusItemController?
    private var desk: MenuDesk?
    private var finderMenu: MenuAnswer?
    /// What stands in for the clipboard.
    private var copied = Board()

    private struct Board {
        var count = 0
        var types: [String] = []
        var files: [String] = []
        var picture = Data()
        var text: String?
    }
    /// Which places there are to share to, the same on every Mac. Nil is what the files decide.
    private var places: [Sharing.Place]?
    /// What ends the last share, and what was chosen or not in the picker.
    private var sharing: (@MainActor ((any Error)?) -> Void)?
    private var picking: (@MainActor (Bool) -> Void)?
    /// The part of each timing before drawing: finding and listing.
    private var deciding: [Double] = []
    private var layout: [Double] = []

    init?(arguments: [String]) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let home = value("--check") else { return nil }
        self.home = home
        script = (value("--script") ?? "open").split(separator: ";").map(String.init)
        isLight = arguments.contains("--light")
        Unseen.isOn = !arguments.contains("--show")
        hasAccess = !arguments.contains("--no-access")
        looksInside = arguments.contains("--inside")
        // With `--keeps` what is kept stays in the made-up home, for a second start.
        keeps = arguments.contains("--keeps")
        store = keeps ? URL(filePath: home).appending(path: ".store") : URL.temporaryDirectory.appending(path: "whippet-check-\(getpid())")
        defaults = PassingDefaults()
    }

    func run(_ launcher: LauncherController, _ search: SearchService, _ desk: MenuDesk, showSettings: @escaping () -> Void, showWelcome: @escaping () -> Void, menuBar: @escaping () -> StatusItemController) {
        self.search = search
        self.desk = desk
        makeMenuBar = menuBar
        self.showWelcome = showWelcome
        launcher.model.checksAccess = { [hasAccess] in hasAccess }
        // Nothing on a disk can be made to look like that.
        launcher.model.pictures.isCloudOnly = { name, facts in name.contains("cloud") || facts.isCloudOnly }
        NSApp.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        launcher.closesOnFocusLoss = false
        let model = launcher.model
        // Never the real one: the steps `front` and `late-front` stand in for the answer.
        model.findFront = { _ in true }
        // The same on every Mac.
        let keyboards = Keyboards.named(["com.apple.keylayout.ABC", "com.apple.keylayout.Arabic"])
        model.keyboards = { keyboards }
        model.versionsFolder = home + "/Versions"
        model.pasteText = { print("  PASTE TEXT") }
        // As the field would take it from the clipboard.
        launcher.panel.pasteIntoField = { [weak self, weak panel = launcher.panel] in
            guard let text = self?.copied.text, let field = panel?.firstResponder as? NSTextView else { return false }
            print("  PASTE TEXT")
            field.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            return true
        }
        model.outside = Outside(
            open: { path, app in print("  OPEN \(path)\(app.map { " WITH " + $0.lastPathComponent } ?? "")") },
            openAt: { path, line in print("  OPEN \(path) AT \(line)") },
            goesToLine: { ["swift", "txt"].contains(($0 as NSString).pathExtension) },
            run: { command, path, _ in print("  RUN \(command.word) \(path)") },
            runScript: { line, folder, title in print("  WARP \(title) | cd \(folder) | \(line)") },
            editor: { _ in ("Zed", URL(filePath: "/Applications/Zed.app")) },
            edit: { path, line, app in print("  EDIT \(path)\(line.map { " AT \($0)" } ?? "") WITH \(app.lastPathComponent)") },
            showInFinder: { path, _, finder in print("  FINDER \(path) window \(finder?.windowID.map(String.init) ?? "none")") },
            clipboard: Clipboard(
                count: { [weak self] in self?.copied.count ?? 0 },
                types: { [weak self] in self?.copied.types ?? [] },
                files: { [weak self] in self?.copied.files.count ?? 0 },
                // As macOS tells it, without showing the text.
                isLink: { [weak self] in self?.copied.text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("http") && !$0.contains(" and ") } ?? false },
                paths: { [weak self] in self?.copied.files ?? [] },
                picture: { [weak self] type in print("  READ CLIPBOARD \(type)"); return self?.copied.picture },
                text: { [weak self] in print("  READ CLIPBOARD text"); return self?.copied.text },
                write: { copied in print("  COPY \(copied)") }),
            // The same name on every day.
            now: { Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 14, minute: 3)) ?? Date() },
            paste: { [isOurs] copied, folder, date, progress, isStopped in
                print("  PASTE INTO \(folder)")
                guard isOurs(folder + "/") else { return .failure(.disk(.notAllowed)) }
                do throws(Pasted.Failure) { return .success(try Pasted.make(copied, in: folder, at: date, progress: progress, isStopped: isStopped)) } catch { return .failure(error) }
            },
            searchInFinder: { words in print("  FIND \(words)") },
            browse: { page in print("  BROWSE \(page.absoluteString)") },
            openAccessSettings: { print("  ACCESS SETTINGS") },
            make: { [isOurs] path, template throws(NewFile.Failure) in
                print("  MAKE \(path)\(template.map { " FROM " + $0.title } ?? "")")
                if isOurs(path) { try NewFile.make(path, from: template) }
            },
            makeUntitled: { [isOurs] folder, ending, template throws(NewFile.Failure) in
                let path = isOurs(folder + "/") ? try NewFile.makeUntitled(in: folder, ending: ending, from: template) : folder
                print("  MADE \(path)\(template.map { " FROM " + $0.title } ?? "")")
                return path
            },
            select: { path in print("  SELECT \(path)") },
            openAll: { paths, bundleID in print("  OPEN ALL \(paths.map { ($0 as NSString).lastPathComponent }) WITH \(bundleID)") },
            showAll: { paths in print("  FINDER \(paths.map { ($0 as NSString).lastPathComponent })") },
            rename: { [isOurs] path, name in
                print("  RENAME \(path) TO \(name)")
                guard isOurs(path) else { return .failure(.notAllowed) }
                do throws(FileWork.Problem) { return .success(try FileWork.rename(path, to: name)) } catch { return .failure(error) }
            },
            renameAll: { [isOurs] wanted, isStopped in
                print("  RENAME ALL \(wanted.map { ($0.path as NSString).lastPathComponent + " > " + $0.name }.prefix(12).joined(separator: ", ")) of \(wanted.count)")
                return wanted.allSatisfy { isOurs($0.path) } ? FileWork.renameAll(wanted, isStopped: isStopped) : FileWork.Renamed()
            },
            undoRenames: { [isOurs] done in
                print("  UNDO RENAMES \(done.count)")
                return done.allSatisfy { isOurs($0.to) } ? FileWork.undoRenames(done) : (FileWork.Renamed(), [])
            },
            transfer: { [isOurs, trashed] paths, folder, isCopy, progress, isStopped in
                print("  \(isCopy ? "COPY TO" : "MOVE TO") \(folder) \(paths.map { ($0 as NSString).lastPathComponent })")
                guard (paths + [folder + "/"]).allSatisfy(isOurs) else { return FileWork.Result() }
                return isCopy ? FileWork.copy(paths, into: folder, progress: progress, isStopped: isStopped)
                    : FileWork.move(paths, into: folder, trash: trashed, progress: progress, isStopped: isStopped)
            },
            save: { [isOurs] path, folder, isProgram in
                print("  SAVE \((path as NSString).lastPathComponent) TO \(folder)\(isProgram ? " to run" : "")")
                guard isOurs(folder + "/") else { return .failure(.notAllowed) }
                do throws(FileWork.Problem) { return .success(try FileWork.save(path, into: folder, isProgram: isProgram)) } catch { return .failure(error) }
            },
            undo: { [trashed] done in FileWork.undo(done, trash: trashed) },
            produce: { [isOurs] make, paths, progress, isStopped in
                print("  PRODUCE \(make) \(paths.map { ($0 as NSString).lastPathComponent })")
                return paths.allSatisfy(isOurs) ? Making.run(make, paths, progress: progress, isStopped: isStopped) : Making.Result()
            },
            unmake: { [isOurs] made in
                FileWork.unmake(made) { path in
                    print("  TRASH \(path)")
                    if isOurs(path) { try FileManager.default.removeItem(atPath: path) }
                    return path
                }
            },
            trash: { [isOurs, home] paths in
                FileWork.trash(paths) { path in
                    print("  TRASH \(path)")
                    guard isOurs(path) else { throw CocoaError(.featureUnsupported) }
                    // One of its own, never the real one.
                    let bin = home + "/.Trash", name = (path as NSString).lastPathComponent
                    try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
                    var (place, number) = (bin + "/" + name, 2)
                    while exists(place) { (place, number) = (bin + "/\(number) " + name, number + 1) }
                    try FileManager.default.moveItem(atPath: path, toPath: place)
                    return place
                }
            },
            putBack: { done in FileWork.putBack(done) })
        // Never a real sharing window: it only says what would be handed over.
        let offered: ([String]) -> [Sharing.Place] = { [weak self] paths in
            if let places = self?.places { return places }
            let areSeen = paths.allSatisfy { ["png", "jpg"].contains(($0 as NSString).pathExtension) }
            return areSeen ? [.photos, .messages, .mail, .airDrop] : [.messages, .mail, .airDrop]
        }
        model.outside.places = offered
        model.outside.share = { [weak self] place, paths, ended in
            guard offered(paths).contains(place) else { return false }
            print("  SHARE \(place.title) \(paths)")
            self?.sharing = ended
            return true
        }
        model.outside.pick = { [weak self] paths, chosen, ended in
            print("  SHARE picker \(paths)")
            self?.picking = chosen
            self?.sharing = ended
        }
        // Nothing on a disk can be made to look like that.
        model.outside.isCloudOnly = { $0.contains("cloud") }
        Task {
            while true {
                if case .ready = search.status, launcher.model.inside.progress == .ready || !looksInside { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            for step in script { await run(step, launcher, showSettings) }
            search.stop()
            launcher.model.inside.stop()
            // Last, since stopping saves the names once more.
            if !keeps { try? FileManager.default.removeItem(at: store) }
            exit(0)
        }
    }

    private func copy(_ types: [String], files: [String] = [], picture: Data = Data(), text: String? = nil) {
        copied = Board(count: copied.count + 1, types: types, files: files, picture: picture, text: text)
    }

    /// A small picture of this kind.
    private func sample(_ kind: String) -> Data {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let image else { return Data() }
        if kind == "tiff" { return image.tiffRepresentation ?? Data() }
        return image.representation(using: kind == "jpeg" ? .jpeg : kind == "gif" ? .gif : .png, properties: [:]) ?? Data()
    }

    private func run(_ step: String, _ launcher: LauncherController, _ showSettings: () -> Void) async {
        let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "open": say(step, timed(launcher) { launcher.open(overFinder: false) })
        // What the app in front has open: `front:Warp|Work/Shop|Personal/Projects/Embers`. `late-front` answers the question before.
        case "front", "late-front":
            let names = value.split(separator: "|").map(String.init)
            let finder = FrontProjects(home: home, rules: launcher.model.search.rules, hasAccess: hasAccess, facts: .init(processes: { [] }, folder: { _ in nil }, typed: { _ in nil }, support: home))
            let found = FrontFound(app: names.first ?? "Warp", projects: names.dropFirst().compactMap { finder.project(of: home + "/" + $0) })
            launcher.model.frontFound(found, asked: launcher.model.frontQuestion.asked - (parts[0] == "late-front" ? 1 : 0))
        // As with the setting turned on.
        case "straight": launcher.model.opensInFront = { true }
        // As the shortcut does with a panel that was kept open.
        case "front-again": launcher.model.lookFrontAgain(isOverFinder: false)
        case "real-finder": say(step, timed(launcher) { launcher.open(overFinder: true) })
        case "finder":
            sessions.append(launcher.model.open(overFinder: true))
            launcher.show()
        case "no-answer": launcher.model.finderAnswered(.failure(FinderError.failed("Finder did not answer.")), session: sessions.last ?? 0)
        // The answer to the question before the last one.
        case "late-answer": launcher.model.finderAnswered(.success(FinderContext(windowID: 1, folder: home + "/" + value, selection: nil)), session: sessions.dropLast().last ?? 0)
        // The key kept down: the system repeats it.
        case "held":
            isHeld = true
            key(value, launcher)
            isHeld = false
        // As with a Shift-click on the last row.
        case "mark-all": launcher.model.markClicked(launcher.model.rows.count - 1, through: true)
        case "batch":
            guard let batch = launcher.model.batch else { print("BATCH none"); break }
            print("BATCH \(batch.mode.title) focus \(batch.focus) highlight \(batch.highlighted)\(batch.isBusy ? " busy" : "") | \(launcher.model.batchBar.map { $0.foot.strong + " | " + $0.foot.rest } ?? "")")
            for change in batch.changes.prefix(12) {
                let marked = change.new.map { $0.isChanged ? "[\($0.text)]" : $0.text }.joined()
                let struck = change.old.map { $0.isChanged ? "[\($0.text)]" : $0.text }.joined()
                print("  NEW \(marked)\(change.isRenamed ? " was \(struck)" : " kept")\(change.problem.map { " ! " + $0.words } ?? "")")
            }
        // Makes this many files in a folder: `many:Desktop|3000`.
        case "many":
            let parts = value.split(separator: "|").map(String.init)
            let folder = home + "/" + parts[0]
            if isOurs(folder + "/") { for number in 1...(Int(parts[1]) ?? 0) { FileManager.default.createFile(atPath: "\(folder)/item \(number).txt", contents: nil) } }
        case "vanish": if isOurs(home + "/" + value) { try? FileManager.default.removeItem(atPath: home + "/" + value) }
        // Runs in the real Warp: `real-warp:<command line>` in the folder shown.
        case "real-warp":
            let folder = launcher.model.nav.folder ?? home
            do { try await Opener.run(Command(word: "check", title: "", target: .shell(value)), path: folder, isFolder: true) } catch { print("  \(error.localizedDescription)") }
        // The menu bar panel, over a Finder window showing `value`, or none.
        case "menubar":
            let bar = menuBar ?? makeMenuBar!()
            // The app makes its icon at launch, long before a click. A new one needs a moment to be placed.
            if menuBar == nil { try? await Task.sleep(for: .milliseconds(500)) }
            menuBar = bar
            bar.model.hasFinderWindow = { !value.isEmpty }
            let folder = home + "/" + value
            bar.model.askFinder = { value.isEmpty ? nil : FinderContext(windowID: 1, folder: folder, selection: nil) }
            bar.show()
        case "menubar-press":
            guard let bar = menuBar?.model else { break }
            switch value {
            case "open": bar.openWhippet()
            case "folder": if case .folder(let folder) = bar.finder { bar.openWhippet(in: folder) }
            case "warp": bar.openInWarp()
            case "copy": bar.copyPath()
            default: if let index = Int(value), bar.recent.indices.contains(index) { bar.open(bar.recent[index]) }
            }
        case "menubar-state":
            guard let bar = menuBar else { break }
            print("MENUBAR \(bar.window == nil ? "closed" : "open") finder \(bar.model.finder) recent \(bar.model.recent.map { ($0.path as NSString).lastPathComponent })")
        // A right-click in Finder: `finder-menu:<folder shown>` beside the items, or `finder-menu:<folder shown>|<item>|...` on them.
        case "finder-menu":
            let paths = value.split(separator: "|").map { home + "/" + $0 }
            let question = MenuQuestion(isBackground: paths.count == 1, folder: paths[0], items: Array(paths.dropFirst()))
            let answer = (try? JSONEncoder().encode(MenuMessage.ask(question))).flatMap { desk?.answer($0) }
            finderMenu = answer.flatMap { try? JSONDecoder().decode(MenuAnswer.self, from: $0) }
            print("FINDER MENU \(finderMenu?.entries.map { "\($0.title) \($0.entries.map(\.title))" }.joined(separator: " ") ?? "nothing")")
        // `finder-choose:New file/Text file`.
        case "finder-choose":
            let names = value.split(separator: "/").map(String.init)
            guard let menu = finderMenu, let choice = menu.entries.first(where: { $0.title.hasPrefix(names[0]) })?.entries.first(where: { $0.title == names[1] })?.choice,
                let message = try? JSONEncoder().encode(MenuMessage.choose(menu: menu.menu, choice: choice)) else { return print("? \(step)") }
            _ = desk?.answer(message)
            try? await Task.sleep(for: .milliseconds(150))
        case "erase": search?.erase()
        // As on the first start, with this many names read.
        case "reading":
            search?.isFirstReading = true
            search?.status = .reading(Int(value) ?? 0)
            launcher.model.indexChanged()
        case "ready":
            search?.isFirstReading = false
            search?.status = .ready(0)
            launcher.model.indexChanged()
        // These were copied in Finder.
        case "focus": launcher.model.offerAgain()
        case "choice": launcher.model.choose(at: Int(value) ?? 0)
        // A folder nobody may look into, and back.
        case "lock", "unlock":
            if isOurs(home + "/" + value) { try? FileManager.default.setAttributes([.posixPermissions: parts[0] == "lock" ? 0 : 0o755], ofItemAtPath: home + "/" + value) }
        // A folder whose names cannot be changed, though it can be read. `unlock` takes that back.
        case "freeze": if isOurs(home + "/" + value) { try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: home + "/" + value) }
        // `share-places:mail|airdrop`, or nothing for none.
        case "share-places": places = value.split(separator: "|").compactMap { word in Sharing.Place.allCases.first { $0.title.lowercased() == word } }
        // What macOS says afterwards: `share-ends:cancel`, or the reason it failed.
        case "share-ends": sharing?(value == "cancel" ? CocoaError(.userCancelled) : NSError(domain: "check", code: 1, userInfo: [NSLocalizedDescriptionKey: value]))
        // `share-picker:choose` or `dismiss`.
        case "share-picker":
            picking?(value == "choose")
            try? await Task.sleep(for: .milliseconds(50))
        // A panel dragged to this size: `size:520x420`, before `open`.
        case "size":
            let sides = value.split(separator: "x").compactMap { Double($0) }
            launcher.model.layout.rememberSize(NSSize(width: sides[0], height: sides[1]))
        case "copied": copy(["public.file-url"], files: value.split(separator: "|").map { home + "/" + $0 })
        // `\n` in the text is a new line. `copied-secret` is as a password manager puts it, `copied-ours` as Whippet does.
        case "copied-text", "copied-secret", "copied-link", "copied-ours":
            let marks = parts[0] == "copied-secret" ? ["org.nspasteboard.ConcealedType"] : parts[0] == "copied-link" ? ["public.url"] : parts[0] == "copied-ours" ? [Pasted.ours] : []
            copy(marks + ["public.utf8-plain-text"], text: value.replacingOccurrences(of: "\\n", with: "\n"))
        // `copied-picture:png`, or `tiff`, `jpeg`, `gif`, `pdf`; `huge` is over the limit, `both` has words beside it.
        case "copied-picture":
            let type = value == "gif" ? "com.compuserve.gif" : value == "pdf" ? "com.adobe.pdf" : "public." + (value == "huge" || value == "both" ? "png" : value)
            copy([type] + (value == "both" ? ["public.utf8-plain-text"] : []), picture: value == "huge" ? Data(count: Pasted.limit + 1) : sample(value), text: value == "both" ? "seen" : nil)
        case "copied-nothing": copy([])
        case "template":
            let folder = store.appending(path: "Templates")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? "from \(value)".write(to: folder.appending(path: value), atomically: true, encoding: .utf8)
        // A file with this text: `say:<path>|<text>`.
        case "weighing": launcher.model.press(value == "stop" ? .stop : .goOn)
        case "say":
            let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2, isOurs(home + "/" + parts[0]) { try? parts[1].write(toFile: home + "/" + parts[0], atomically: true, encoding: .utf8) }
        // As in the first reading, this far: `inside-reading:38`.
        case "inside-reading": launcher.model.inside.pretend(.reading(Int(value) ?? 0))
        case "inside-ready": launcher.model.inside.pretend(.ready(0))
        case "inside-off": launcher.model.inside.turn(on: false)
        case "inside-on": launcher.model.inside.turn(on: true)
        case "inside-state": print("INSIDE \(launcher.model.inside.status) kept \(FileManager.default.fileExists(atPath: store.appending(path: "inside.index").path(percentEncoded: false)))")
        case "put": if isOurs(home + "/" + value) { try? "kept".write(toFile: home + "/" + value, atomically: true, encoding: .utf8) }
        // What everything in a folder may be used for, and how large it is.
        case "list":
            for path in (FileManager.default.subpaths(atPath: home + "/" + value) ?? []).sorted() {
                var info = stat()
                if stat(home + "/" + value + "/" + path, &info) == 0, info.st_mode & S_IFMT == S_IFREG { print("  FILE \(path) \(String(info.st_mode & 0o777, radix: 8)) \(info.st_size)") }
            }
        case "read": print("  READ \((try? String(contentsOfFile: home + "/" + value, encoding: .utf8)) ?? "nothing")")
        // As files let go on the shelf's button.
        case "drop": launcher.model.dropOnShelf(value.split(separator: "|").map { home + "/" + $0 })
        case "answer":
            let names = value.split(separator: "|").map { home + "/" + $0 }
            launcher.model.finderAnswered(.success(FinderContext(windowID: 7, folder: names[0], selection: names.count > 1 ? names[1] : nil)), session: sessions.last ?? 0)
        case "type": for letter in value { say("type \(letter)", timed(launcher) { press(String(letter), 0, [], launcher) }) }
        case "paste":
            (launcher.panel.firstResponder as? NSTextView)?.selectAll(nil)
            (launcher.panel.firstResponder as? NSTextView)?.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
        case "click", "cmd-click", "shift-click":
            let flags: NSEvent.ModifierFlags = parts[0] == "cmd-click" ? .command : parts[0] == "shift-click" ? .shift : []
            // Points from the panel's top left, as in a picture of it.
            let point = value.split(separator: ",").compactMap { Double($0) }
            let place = NSPoint(x: point[0], y: launcher.panel.frame.height - point[1])
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSEvent.mouseEvent(
                    with: type, location: place, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: launcher.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ).map(launcher.panel.sendEvent)
                try? await Task.sleep(for: .milliseconds(30))
            }
        case "key": say(step, timed(launcher) { key(value, launcher) })
        // The pointer rests on this row.
        case "point": launcher.model.highlight(Int(value) ?? 0, isPointer: true)
        case "wait": try? await Task.sleep(for: .milliseconds(Int(value) ?? 100))
        case "settings": showSettings()
        case "welcome": showWelcome?()
        // Settings from this many points down.
        case "scroll-settings":
            func scroller(_ view: NSView?) -> NSScrollView? {
                view.flatMap { $0 as? NSScrollView ?? $0.subviews.lazy.compactMap(scroller).first }
            }
            let window = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }
            scroller(window?.contentView)?.contentView.scroll(to: NSPoint(x: 0, y: Int(value) ?? 0))
        // Presses the button with this label in Settings.
        case "press":
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) else { break }
            func find(_ element: Any, _ depth: Int = 0) -> NSObject? {
                guard depth < 40, let element = element as? NSObject else { return nil }
                if element.value(forKey: "accessibilityLabel") as? String == value { return element }
                return (element.value(forKey: "accessibilityChildren") as? [Any] ?? []).lazy.compactMap { find($0, depth + 1) }.first
            }
            // SwiftUI only describes its views once something asks for them.
            NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface")
            _ = window.contentView?.accessibilityChildren()
            try? await Task.sleep(for: .milliseconds(300))
            let button = window.contentView.flatMap { find($0) }
            print("  PRESS \(value) \(button == nil ? "not found" : "found")")
            _ = button?.perform(NSSelectorFromString("accessibilityPerformPress"))
        case "close-settings": NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.close()
        case "frame":
            let window = value == "menubar" ? menuBar?.window ?? launcher.panel : value == "preview" ? NSApp.windows.first { $0.isVisible && $0 is NSPanel && $0 !== launcher.panel } ?? launcher.panel : NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) } ?? launcher.panel
            print("FRAME \(window.windowNumber)")
        case "preview": preview(launcher)
        case "home-times":
            guard let took = launcher.model.preview.projectTook else { print("HOME TIMES none"); break }
            print("HOME TIMES files \(took.files) scripts \(took.scripts)")
        // Opens one of the small menus, as a click on its button does.
        case "menu": launcher.model.toggle(value == "kinds" ? .kinds : value == "view" ? .view : value == "order" ? .order : value == "shelf" ? .shelf : .panel)
        // A picture of the panel, made without the screen. The glass is left out.
        case "picture": picture(launcher.panel, value)
        // The real pointer may rest where the panel would be, and would light up a button in its picture.
        case "no-pointer": launcher.panel.ignoresMouseEvents = true
        case "menubar-picture": menuBar?.window.map { picture($0, value) }
        case "settings-picture": NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }.map { picture($0, value) }
        // What the rows say about Git, and the project the folder is in.
        case "grid": grid(launcher.model)
        case "drag": print("  DRAG \(launcher.model.dragged(Int(value) ?? 0).map(\.name))")
        case "git":
            let git = launcher.model.git
            print("GIT here \(git.here?.branch ?? "none") \(launcher.model.rows.compactMap { row in git.mark(for: row.path, isFolder: row.isFolder).map { row.name + ": " + $0.words(showsBranch: row.detail.isEmpty).map(\.text).joined(separator: ", ") } })")
        case "sections":
            for case .header(let title, let count) in launcher.model.lines.map(\.content) { print("  SECTION \(title) \(count)") }
            print("  DATES \(launcher.model.rows.compactMap { row in row.date.map { row.name + " " + DateGroups.label($0) } }) filters \(launcher.model.filterRanges.count)")
        case "state": state(launcher.model, launcher.panel.isVisible)
        case "measure": await measure(launcher)
        case "typing": for _ in 0..<(Int(value) ?? 1) { await typing(launcher) }
        default: print("? \(step)")
        }
        fflush(stdout)
    }

    /// Only what `scripts/check.sh` made is ever removed, never someone's own files.
    private let isOurs: @Sendable (String) -> Bool = { $0.hasPrefix("/private/tmp/whippet-check-home.") }

    /// Never the real Trash.
    private let trashed: @Sendable (String) throws -> String = { _ in throw CocoaError(.featureUnsupported) }

    private func say(_ step: String, _ time: Double) { print(String(format: "%@  %.1f ms", step, time)) }

    private func picture(_ window: NSWindow, _ path: String) {
        guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: image)
        drawPages(in: view, of: view, image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
        print("PICTURE \(path)")
    }

    /// PDFKit only draws its pages for a real screen and leaves blank ones here. They are drawn where the blank is in
    /// sight, and not over a menu.
    private func drawPages(in view: NSView, of whole: NSView, _ image: NSBitmapImageRep) {
        for part in view.subviews { drawPages(in: part, of: whole, image) }
        guard let pages = view as? PDFPages, let drawn = image.copy() as? NSBitmapImageRep, let context = NSGraphicsContext(bitmapImageRep: drawn)?.cgContext else { return }
        let area = pages.convert(pages.bounds, to: whole)
        let isFlipped = whole.isFlipped
        context.clip(to: isFlipped ? CGRect(x: area.minX, y: whole.bounds.height - area.maxY, width: area.width, height: area.height) : area)
        for page in pages.visiblePages {
            let size = page.bounds(for: pages.displayBox)
            let frame = pages.convert(pages.convert(size, from: page), to: whole)
            context.saveGState()
            context.translateBy(x: frame.minX, y: isFlipped ? whole.bounds.height - frame.maxY : frame.minY)
            context.scaleBy(x: frame.width / size.width, y: frame.height / size.height)
            page.draw(with: pages.displayBox, to: context)
            context.restoreGState()
        }
        context.flush()
        guard let blank = image.bitmapData, let full = drawn.bitmapData, image.samplesPerPixel == 4, image.bitsPerSample == 8 else { return }
        let scale = CGFloat(image.pixelsWide) / whole.bounds.width
        let top = isFlipped ? area.minY : whole.bounds.height - area.maxY
        let rows = max(Int(top * scale), 0)..<min(Int((top + area.height) * scale), image.pixelsHigh)
        let columns = max(Int(area.minX * scale), 0)..<min(Int(area.maxX * scale), image.pixelsWide)
        for y in rows {
            let line = y * image.bytesPerRow
            func isBlank(_ x: Int) -> Bool { (0..<3).allSatisfy { blank[line + x * 4 + $0] > 150 } }
            var x = columns.lowerBound
            while x < columns.upperBound {
                var end = x
                while end < columns.upperBound, isBlank(end) { end += 1 }
                // Letters of a menu are white too, but never this wide.
                if end - x >= 24 { for at in x..<end { for part in 0..<3 { blank[line + at * 4 + part] = UInt8(Int(blank[line + at * 4 + part]) * Int(full[line + at * 4 + part]) / 255) } } }
                x = max(end, x + 1)
            }
        }
    }

    private func preview(_ launcher: LauncherController) {
        let model = launcher.model.preview
        let shown = switch model.content {
        case .nothing: "nothing"
        case .icon: "icon"
        case .text(let text, let starts, let wraps): "text \(text.length) letters \(starts.count) lines \(wraps ? "wrapped" : "code")"
        case .picture(let image): "picture \(image.width)x\(image.height)"
        case .pdf(let document): "pdf \(document.pageCount)"
        case .folder(let items, let count, _): "folder \(items.prefix(5).map(\.name)) of \(count)"
        case .quickLook: "quick look"
        case .archive(let list): "archive \(list.items.prefix(6).map(\.name)) of \(list.count)"
        case .project: "project \(model.gitWords.map(\.text))"
        case .changes(let text, let signs): "changes \(signs.count) lines \"\(text.string.prefix(40).replacingOccurrences(of: "\n", with: "|"))\""
        case .cloud: "cloud"
        case .space(let sheet, _): "space \(sheet.size) \"\(sheet.line)\"\(sheet.isCaution ? " caution" : "") \(sheet.parts.map { $0.name + " " + $0.size })"
        case .script(let sheet): "script \"\(sheet.about)\"\(sheet.warning.map { " warns \"\($0)\"" } ?? "") [\(sheet.folder)] [\(sheet.command)]\(sheet.stands.map { " [" + $0 + "]" } ?? "") ways \(sheet.ways.map { $0.line + " = " + $0.note })"
        case .version(let shown): "version \"\(shown.sheet.title)\" \(shown.sheet.said) \(shown.hasLooks ? "\(shown.look)" : "alone") \(words(shown.body))"
        case .commit(let sheet): "commit \"\(sheet.title)\" \(sheet.said) says \(sheet.start ?? sheet.words)\(sheet.start == nil ? "" : " and more") files \(sheet.files.map { $0.name + " in " + ($0.version?.said ?? "") + ($0.version?.added.map { " +\($0)" } ?? "") + ($0.version?.removed.map { " -\($0)" } ?? "") }) of \(sheet.count)"
        case .several(let rows, _): "several \(rows.map(\.name))"
        }
        let top = model.scroller?.scrolled?.contentView.bounds.minY ?? 0
        if let rows = view(RowDrawing.self, in: launcher.panel.contentView) {
            let left = rows.convert(rows.bounds, to: launcher.panel.contentView).minX
            print("  LIST \(left < 30 ? "at the side" : "\(Int(left)) from the side")")
        }
        // Where the text begins, and the side of it that is out of sight.
        if let code = model.scroller as? CodeView, code.rulersVisible, let numbers = code.verticalRulerView, let text = code.documentView {
            let frame = text.convert(text.bounds, to: code)
            let isWrapped = if case .text(_, _, true) = model.content { true } else { false }
            print("  TEXT \(frame.minX + 1 < numbers.ruleThickness ? "under its numbers" : "beside its numbers")\(isWrapped ? frame.maxX > code.bounds.width + 1 ? ", cut off" : ", all of its width" : "")")
        }
        print("PREVIEW \(launcher.model.layout.isPreviewShown ? "shown" : "hidden") of \"\(model.row?.name ?? "")\" \(shown) facts \"\(model.shownDetails.map { $0.label + " " + $0.value }.joined(separator: ", "))\(model.problem.map { " " + $0 } ?? "")\"\(model.finds.map { " found \(model.place + 1) of \($0.count)" } ?? "")\(model.isFocused ? " focused" : "")\(top > 1 ? " scrolled" : "") panel \(Int(launcher.panel.frame.width))x\(Int(launcher.panel.frame.height))")
        if model.isProject {
            let home = model.project
            if let files = home.files { print("  FILES \(files.map { $0.name + ($0.folder.isEmpty ? "" : " in " + $0.folder) })") }
            if let scripts = home.scripts { print("  SCRIPTS \(scripts.map { row in row.name + (row.script.map { $0.words.isEmpty ? "" : " " + $0.words } ?? "") })") }
            if let commits = home.commits { print("  COMMITS \(commits.map(\.subject))") }
            if let item = model.spotItem { print("  ON \(words(item))\(launcher.model.overviewReturn.map { ", Return: " + $0 } ?? "")") }
        }
        if let log = model.folderLog { print("  PART \(log.count) \(log.steps.prefix(2).map { $0.subject + ", " + DateGroups.day($0.date) })\(model.row.map(model.isOnKey) == true ? " with its key" : "")") }
        if let history = model.fileHistory { print("  PART \(history.count) \(history.versions.prefix(2).map { $0.subject + ", " + DateGroups.day($0.date) })") }
    }

    private func view<Kind: NSView>(_ kind: Kind.Type, in whole: NSView?) -> Kind? {
        guard let whole else { return nil }
        if let found = whole as? Kind { return found }
        for part in whole.subviews { if let found = view(kind, in: part) { return found } }
        return nil
    }

    private func words(_ item: ProjectOverview.Item) -> String {
        switch item {
        case .heading(let group): "heading \(group.title)"
        case .file(let file): "file \(file.name)"
        case .script(let row): "script \(row.name)"
        case .commit(let commit): "commit \(commit.subject)"
        }
    }

    private func words(_ body: VersionShown.Body) -> String {
        func plain(_ text: NSAttributedString) -> String { String(text.string.replacingOccurrences(of: "\n", with: "|").prefix(200)) }
        return switch body {
        case .waiting: "waiting"
        case .lines(let text, let signs): "lines [\(plain(text))] +\(signs.count { $0 == .added }) -\(signs.count { $0 == .removed })"
        case .whole(let text, _, let added, let first, _): "whole [\(plain(text))] green \(added) from \(first.map(String.init) ?? "none")"
        case .words(let words): "says [\(words)]"
        case .pictures(let all): "pictures \(all.map { "\($0.words) \($0.image.width)x\($0.image.height)" })"
        case .none: "no lines"
        }
    }

    private func grid(_ model: LauncherModel) {
        guard let tile = model.tile else { return print("GRID none, a list of \(model.lines.count) lines, size \(model.layout.pictureSize)") }
        let tiles = model.lines.compactMap { line in if case .tile(let row, _, let caption) = line.content { (line, row, caption) } else { nil } }
        print("GRID \(tile.columns) in a row \(tile.isBare ? "without names " : "")of \(Int(tile.width))x\(Int(tile.height)) size \(model.layout.pictureSize) panel \(Int(model.layout.size.width))x\(Int(model.layout.size.height))")
        print("  names \(tiles.prefix(12).map(\.2)) others \(model.rows.count - tiles.count)")
        print("  highlight \(model.highlighted) at \(model.line(of: model.highlighted).map { "\(Int($0.x)),\(Int($0.y))" } ?? "none")")
        if let about = model.about { print("  about \(([about.name] + about.facts).joined(separator: " | "))") }
        print("  pictures \(model.pictures.report)")
        for (_, row, _) in tiles.prefix(12) {
            guard let small = model.pictures[row.path] else { continue }
            let kind = small.isCloudOnly ? "cloud" : small.isIcon ? "icon" : small.image == nil ? "no picture" : "picture"
            print("  SMALL \(row.name): \(kind) \(small.dimensions ?? "")\(small.time.map { " long " + $0 } ?? "")\(model.pictures.frames(in: row.path).isEmpty ? "" : " framed \(model.pictures.frames(in: row.path).count)")")
        }
    }

    private func state(_ model: LauncherModel, _ isVisible: Bool) {
        let place = model.nav.folder.map { PathForms.display($0, home: model.home) } ?? "start"
        print("STATE \(isVisible ? NSApp.isHidden ? "hidden" : "open" : "closed") at \(place) text \"\(model.fieldText)\" highlight \"\(model.selected?.name ?? "")\"")
        print("  rows \(model.rows.prefix(12).map(\.name))\(model.empty.map { " empty \"\($0.title)\" \"\($0.text)\" \($0.choices.map(\.title)) choice \"\(model.choice?.title ?? "")\"" } ?? "")\(model.notice.map { " notice " + $0.text + ($0.detail.map { " | " + $0 } ?? "") + ($0.undoes ? " | Undo" : "") } ?? "")")
        if let work = model.work { print("  work \(work.title) \(work.amount ?? "")") }
        if !model.marks.isEmpty { print("  marked \(model.marks.map(\.name))") }
        if let renaming = model.renaming { print("  renaming \(renaming.row.name)") }
        if let paste = model.pasteButton { print("  button \(paste)") }
        if let large = model.large { print("  large \((large as NSString).lastPathComponent)") }
        if let choosing = model.choosing { print("  choosing \(choosing.title)") }
        if model.isOnFolder { print("  on the folder itself") }
        if let kind = model.kind { print("  only \(kind.title)") }
        if model.isInside { print("  only inside files") }
        if model.offersScripts { print("  offers scripts") }
        if model.offersSharing { print("  offers sharing") }
        if !model.shelved.isEmpty { print("  SHELF \(model.shelfRows.count) of \(model.shelved.count) \(model.shelved.map(\.name))") }
        if let page = model.shelfPage { print("  shelf page \"\(page.text)\"") }
        for row in model.rows { if case .lost(let why) = row.kind { print("  LOST \(row.name) \(why)") } }
        if let front = model.front { print("  front \(front.app) \(front.projects.map { ($0.path as NSString).lastPathComponent })\(model.frontTarget.map { " button " + ($0.path as NSString).lastPathComponent } ?? "")") }
        if model.historyOffer != .none { print("  offers versions\(model.historyOffer == .dimmed ? ", dimmed" : "")") }
        if let scripts = model.scripts {
            print("  scripts of \(scripts.found?.project ?? "all")\(scripts.words.map { " words for " + $0.row.script.name } ?? "")\(model.asideBar.map { " | \($0.foot.strong) | \($0.foot.rest)" } ?? "")\(model.laidOut.note.map { " | note " + $0 } ?? "")")
            for row in model.rows.prefix(20) {
                if let script = row.script { print("  SCRIPT \(row.name) | \(script.place ?? row.detail)\(script.when.isEmpty ? "" : " | " + script.when)\(script.wantsWords ? " | wants words" : "")") }
                if let words = row.words { print("  WORDS \(words.words) | \(words.note)") }
            }
        }
        if let history = model.history {
            print("  history of \(history.file.name)\(history.commits?.opened.map { " in \"" + $0.title + "\"" } ?? "")\(model.asideBar.map { " | \($0.foot.strong) | \($0.foot.rest)" } ?? "")")
            if let project = model.widerProject { print("  also all of \(project)") }
            for line in model.lines.prefix(30) {
                if case .header(let title, _) = line.content { print("  SECTION \(title)") }
                if case .row(let row, _) = line.content, let commit = row.commit { print("  COMMIT \(row.name) | \(commit.said) | \(commit.added.map { "+\($0)" } ?? "") \(commit.removed.map { "-\($0)" } ?? "")") }
                if case .row(let row, _) = line.content, let version = row.version { print("  VERSION \(row.name) | \(version.said) | \(version.added.map { "+\($0)" } ?? "") \(version.removed.map { "-\($0)" } ?? "")") }
            }
        }
        if let asking = model.asking { print("  asks \"Run \(asking.script.name)?\" \(asking.reason) | \(asking.command) | \(asking.isOnYes ? "yes" : "no")") }
        for row in model.rows { if let hit = row.hit { print("  SAYS \(row.name) line \(hit.line)\(hit.page.map { " page \($0)" } ?? "") \(hit.count) times \"\(hit.text)\" marks \(hit.marks.map { (hit.text as NSString).substring(with: $0) })") } }
        if let view = model.laidOut.view {
            print("  by size \(view.title) \(model.spaceBar.map { "| \($0.foot.strong) | \($0.foot.rest)\($0.button.map { " | \($0)" } ?? "")" } ?? "")\(model.laidOut.note.map { " | note " + $0 } ?? "")")
            for row in model.rows.prefix(12) { if let space = row.space { print("  SIZE \(row.name) \(space.size)\(space.isLittle ? " little" : "")\(space.isWaiting ? " waiting" : "")\(space.isHidden ? " hidden" : "")\(space.weight.isInCloud ? " cloud" : "")\(space.place.map { " in " + $0 } ?? "")\(space.build.map { " by " + ($0.madeBy ?? "?") } ?? "")") } }
        }
        if let menu = model.dropMenu { print("  small menu \(model.entries(menu.which).map { ($0.isOn ? "*" : "") + $0.title }) highlight \(menu.highlighted)") }
        if let menu = model.menu { print("  menu \(menu.shown.map(\.title)) highlight \"\(menu.selected?.title ?? "")\"")
            if menu.page != .actions || !menu.filter.isEmpty {
                let lines = menu.shown.map { entry -> String in
                    let part = if case .part(let row, _) = entry.kind { menu.pages[row.path].map { "\($0.pages)" } } else { String?.none }
                    return [entry.title, menu.detail(entry), menu.weight(entry), part].compactMap(\.self).joined(separator: " | ")
                }
                print("  page \"\(menu.heading)\" \(lines) \(menu.foot ?? "")\(menu.page == .join ? " join " + menu.joinedWords : "")")
            }
        }
        if let editor = (NSApp.windows.first { $0 is LauncherPanel }?.firstResponder as? NSTextView) {
            print("  field \"\(editor.string)\" selection \(editor.selectedRange())")
        }
    }

    /// From the key to the finished drawing, handed to the screen.
    private func timed(_ launcher: LauncherController, _ work: () -> Void) -> Double {
        let start = ContinuousClock.now
        work()
        let worked = ContinuousClock.now - start
        deciding.append(Double(worked.components.attoseconds) / 1e15)
        launcher.panel.contentView?.layoutSubtreeIfNeeded()
        let laidOut = ContinuousClock.now - start
        layout.append(Double(laidOut.components.attoseconds) / 1e15)
        launcher.panel.displayIfNeeded()
        CATransaction.flush()
        let time = ContinuousClock.now - start
        return Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000
    }

    private func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, _ launcher: LauncherController) {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: launcher.panel.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: isHeld, keyCode: code) else { return }
        // As the system does it, but straight to the panel, which does not have the keyboard.
        if !flags.isDisjoint(with: [.command, .control]), launcher.panel.performKeyEquivalent(with: event) { return }
        launcher.panel.sendEvent(event)
    }

    private func key(_ name: String, _ launcher: LauncherController) {
        let keys: [String: (String, UInt16, NSEvent.ModifierFlags)] = [
            "return": ("\r", 36, []), "cmd-return": ("\r", 36, .command), "tab": ("\t", 48, []), "esc": ("\u{1B}", 53, []),
            "back": ("\u{7F}", 51, []), "down": ("\u{F701}", 125, [.numericPad, .function]), "up": ("\u{F700}", 126, [.numericPad, .function]),
            "cmd-up": ("\u{F700}", 126, [.command, .numericPad, .function]), "cmd-l": ("l", 37, .command), "ctrl-a": ("\u{01}", 0, .control), "cmd-k": ("k", 40, .command),
            "cmd-y": ("y", 16, .command), "shift-cmd-y": ("y", 16, [.command, .shift]), "cmd-p": ("p", 35, .command), "cmd-d": ("d", 2, .command), "cmd-b": ("b", 11, .command), "shift-cmd-b": ("b", 11, [.command, .shift]), "cmd-s": ("s", 1, .command), "cmd-e": ("e", 14, .command), "cmd-t": ("t", 17, .command), "cmd-i": ("i", 34, .command), "cmd-j": ("j", 38, .command), "cmd-g": ("g", 5, .command), "shift-cmd-g": ("g", 5, [.command, .shift]), "cmd-f": ("f", 3, .command), "cmd-r": ("r", 15, .command), "cmd-m": ("m", 46, .command), "cmd-v": ("v", 9, .command), "shift-cmd-v": ("v", 9, [.command, .shift]), "shift-cmd-s": ("s", 1, [.command, .shift]), "cmd-z": ("z", 6, .command),
            "shift-down": ("\u{F701}", 125, [.shift, .numericPad, .function]), "shift-up": ("\u{F700}", 126, [.shift, .numericPad, .function]), "alt-cmd-c": ("c", 8, [.command, .option]),
            "right": ("\u{F703}", 124, [.numericPad, .function]), "space": (" ", 49, []), "shift-space": (" ", 49, .shift), "cmd-c": ("c", 8, .command), "shift-cmd-c": ("c", 8, [.command, .shift]),
            "cmd-1": ("1", 18, .command), "cmd-2": ("2", 19, .command), "cmd-3": ("3", 20, .command), "shift-tab": ("\u{19}", 48, .shift), "cmd-plus": ("+", 24, [.command, .shift]), "cmd-equals": ("=", 24, .command), "cmd-minus": ("-", 27, .command),
            "shift-left": ("\u{F702}", 123, [.shift, .numericPad, .function]), "shift-right": ("\u{F703}", 124, [.shift, .numericPad, .function]), "alt-down": ("\u{F701}", 125, [.option, .numericPad, .function]), "alt-up": ("\u{F700}", 126, [.option, .numericPad, .function]), "alt-left": ("\u{F702}", 123, [.option, .numericPad, .function]),
            "page-up": ("\u{F72C}", 116, .function), "left": ("\u{F702}", 123, [.numericPad, .function]), "cmd-a": ("a", 0, .command), "page": ("\u{F72D}", 121, .function),
        ]
        if let key = keys[name] { press(key.0, key.1, key.2, launcher) } else { print("? key \(name)") }
    }

    private func report(_ title: String, _ times: [Double]) {
        let sorted = times.sorted()
        print(String(format: "%@: half under %.1f ms, 95%% under %.1f ms, worst %.1f ms (%d times)",
            title, sorted[sorted.count / 2], sorted[min(sorted.count * 95 / 100, sorted.count - 1)], sorted.last!, sorted.count))
        let part = deciding.sorted()
        print(String(format: "  before drawing: half under %.1f ms, 95%% under %.1f ms", part[part.count / 2], part[part.count * 95 / 100]))
        deciding = []
        let sofar = layout.sorted()
        print(String(format: "  laid out: half under %.1f ms, 95%% under %.1f ms", sofar[sofar.count / 2], sofar[sofar.count * 95 / 100]))
        layout = []
    }

    private func pause() async { try? await Task.sleep(for: .milliseconds(25)) }

    private func typing(_ launcher: LauncherController) async {
        var times: [Double] = []
        for word in ["projects", "readme", "invoice 2026", "design", "a b c", "proejct", "screenshot", "package.json", "cv", "notes"] {
            launcher.open(overFinder: false)
            for letter in word {
                times.append(timed(launcher) { press(String(letter), 0, [], launcher) })
                await pause()
            }
        }
        report("Key press, to drawn", times)
    }

    /// The design's pass or fail numbers, in the running app.
    private func measure(_ launcher: LauncherController) async {
        var opening: [Double] = []
        for _ in 0..<30 {
            opening.append(timed(launcher) { launcher.open(overFinder: false) })
            await pause()
            launcher.close()
            await pause()
        }
        report("Opening, to drawn", opening)
        await typing(launcher)
        let folder = store.appending(path: "thousand").path(percentEncoded: false)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for item in 0..<1000 { FileManager.default.createFile(atPath: folder + "/Report number \(item).pdf", contents: nil) }
        var stepping: [Double] = []
        for _ in 0..<30 {
            launcher.open(overFinder: false)
            _ = launcher.model.edited(folder)
            await pause()
            stepping.append(timed(launcher) { key("return", launcher) })
            await pause()
        }
        print("  in it: \(launcher.model.rows.count) rows")
        report("Into 1,000 items, to drawn", stepping)
        var arrows: [Double] = []
        for _ in 0..<60 {
            arrows.append(timed(launcher) { key("down", launcher) })
            await pause()
        }
        report("Arrow key, to drawn", arrows)
        launcher.close()
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        print("Memory: \(info.phys_footprint / 1_048_576) MB")
        var before = rusage(), after = rusage()
        getrusage(RUSAGE_SELF, &before)
        try? await Task.sleep(for: .seconds(60))
        getrusage(RUSAGE_SELF, &after)
        func seconds(_ usage: rusage) -> Double {
            Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        print(String(format: "Processor while closed: %.2f%% of one core over 60 s", (seconds(after) - seconds(before)) / 60 * 100))
    }
}
