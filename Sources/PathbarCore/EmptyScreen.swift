import FileIndex
import Foundation

/// What fills the panel when there is nothing to list: why, and what can be done about it.
public struct EmptyScreen: Equatable, Sendable {
    public enum Picture: Equatable, Sendable { case folder(String), lock, page, terminal, history }

    public enum Action: Equatable, Sendable {
        case searchInFinder(String)
        /// Types this instead.
        case type(String)
        case showAllTypes
        case newFile
        case paste
        /// What was copied, as a new file here.
        case pasteAsFile
        case openInFinder(String)
        /// What is being moved or copied goes into the folder shown.
        case putHere
        case goUp
        case goTo(String)
        case searchEverywhere
        case systemSettings
        case settings
        /// Between looking inside files and looking for names.
        case toggleInside
        /// What was found while the files are still being read.
        case showSoFar
        /// A terminal in this folder.
        case openInWarp(String)
    }

    public struct Choice: Equatable, Sendable {
        public var action: Action
        public var title: String
        /// Said beside Return at the bottom right.
        public var short: String
        public var detail: String
        public var keys: [String]

        init(_ action: Action, _ title: String, short: String? = nil, detail: String = "", keys: [String] = []) {
            (self.action, self.title, self.short, self.detail, self.keys) = (action, title, short ?? title, detail, keys)
        }
    }

    public var picture: Picture?
    public var title: String
    /// The title is a number that goes up.
    public var isCount = false
    public var text: String
    public var choices: [Choice]

    init(_ title: String, _ text: String, picture: Picture? = nil, _ choices: [Choice] = []) {
        (self.title, self.text, self.picture, self.choices) = (title, text, picture, choices)
    }

    /// Whether files that were copied can be put here.
    public var takesFiles: Bool { choices.contains { $0.action == .newFile } }

    /// Offers to paste, when something was copied. `count` is how many files, which win over anything else.
    public func offering(copied count: Int, or other: Pasted.Offer? = nil) -> EmptyScreen {
        guard let place = choices.firstIndex(where: { $0.action == .newFile }) else { return self }
        let choice: Choice
        if count > 0 {
            choice = Choice(.paste, "Paste \(count == 1 ? "1 file" : "\(count) files") here", short: "Paste", keys: ["⌘", "V"])
        } else if let other, let title = other.kind.title {
            // With text copied, Command-V is for the field.
            choice = Choice(.pasteAsFile, title, short: "Paste", keys: other.hasWords ? ["⇧", "⌘", "V"] : ["⌘", "V"])
        } else {
            return self
        }
        var screen = self
        screen.choices.insert(choice, at: place + 1)
        return screen
    }
}

extension EmptyScreen {
    /// Without what would close the panel, since that forgets what is being moved.
    func staying(or back: [Choice]) -> EmptyScreen {
        var screen = self
        screen.choices.removeAll { choice in
            switch choice.action {
            case .searchInFinder, .openInFinder, .systemSettings, .settings: true
            default: false
            }
        }
        if screen.choices.isEmpty { screen.choices = back }
        return screen
    }
}

/// What the person is choosing a folder for.
public struct Putting: Equatable, Sendable {
    public var name: String
    public var isCopy: Bool

    public init(name: String, isCopy: Bool) { (self.name, self.isCopy) = (name, isCopy) }

    var verb: String { isCopy ? "Copy" : "Move" }
}

/// A search that found nothing.
public struct Miss: Sendable {
    public enum Index: Equatable, Sendable { case ready, reading(Int), erased, failed }

    public var query: String
    /// The one kind that was looked for.
    public var kind: KindFilter?
    /// How many things of another kind have this name.
    public var others = 0
    /// Fewer of the words, which do find something, and how much.
    public var fewer: (text: String, count: Int)?
    /// A better reason than the usual one.
    public var reason: String?
    public var index = Index.ready
    public var hasFullDiskAccess = true
    /// Only folders were looked for.
    public var putting: Putting?

    public init(query: String) { self.query = query }

    /// What to try with fewer words, the most promising first: all but one, then each on its own.
    public static func fewer(than query: String) -> [String] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard (2...8).contains(words.count) else { return [] }
        let without = words.indices.reversed().map { gone in words.indices.filter { $0 != gone }.map { words[$0] }.joined(separator: " ") }
        let alone = words.sorted { $0.count > $1.count }
        var seen: Set<String> = []
        // A filter on its own finds far too much.
        return Array((without + alone).filter { seen.insert($0).inserted && !TypedSearch($0).words.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(5))
    }
}

extension ListBuilder {
    private typealias Choice = EmptyScreen.Choice

    private func quoted(_ text: String) -> String { "\u{201C}\(text)\u{201D}" }
    private func count(_ number: Int, _ one: String) -> String { number == 1 ? "1 \(one)" : "\(number.formatted()) \(one)s" }
    private func toFinder(_ folder: String) -> EmptyScreen.Choice { Choice(.openInFinder(folder), "Open in Finder", keys: ["⌘", "↩"]) }
    private func back(from folder: String) -> [EmptyScreen.Choice] {
        folder == home || Navigator.isTop(folder) ? [] : [Choice(.goUp, "Back to \(title(PathForms.parent(folder) ?? "/"))", keys: ["⌘", "↑"])]
    }

    /// The same screen while something is being moved.
    public func whileMoving(_ screen: EmptyScreen, in folder: String?) -> EmptyScreen {
        screen.staying(or: folder.map(back) ?? [])
    }

    /// While the names are read for the first time.
    public func reading(_ count: Int) -> EmptyScreen {
        if count == 0 { return EmptyScreen("Reading the names of your files", "This happens once and takes a few seconds.") }
        var screen = EmptyScreen(count.formatted(), "files and folders read so far. You can already search them.")
        screen.isCount = true
        return screen
    }

    /// Nothing is pinned and nothing was opened yet.
    public func nothingYet(putting: Putting? = nil) -> EmptyScreen {
        putting == nil ? EmptyScreen("Type to find a file or folder", "What you open and pin will be listed here.")
            : EmptyScreen("Type to find a folder", "The folders you use will be listed here.")
    }

    public func emptyFolder(_ contents: FolderContents, made: Date? = nil) -> EmptyScreen {
        let hidden = contents.items.filter { $0.isHidden && ![".DS_Store", ".localized"].contains($0.name) }.count
        let text = hidden > 0 ? "It only holds \(count(hidden, "hidden item"))."
            : made.map { "Made on \($0.formatted(Date.FormatStyle(date: .long, time: .omitted)))." } ?? "Nothing was put in it yet."
        return EmptyScreen("\(title(contents.path)) is empty", text, picture: .folder(contents.path), [
            Choice(.newFile, "New file", detail: "new"), toFinder(contents.path),
        ])
    }

    public func noFolders(in contents: FolderContents, putting: Putting) -> EmptyScreen {
        let files = contents.items.filter { !$0.isHidden && !$0.isFolder }.count
        return EmptyScreen(
            "No folders in \(title(contents.path))", files == 0 ? "It is empty." : "It holds \(count(files, "file")).", picture: .folder(contents.path),
            [Choice(.putHere, "\(putting.verb) \(putting.name) here", short: "\(putting.verb) here", keys: ["↩"])] + back(from: contents.path))
    }

    /// macOS hides it until Pathbar has Full Disk Access.
    public func closed(_ folder: String) -> EmptyScreen {
        EmptyScreen("macOS keeps \(title(folder)) closed", "Turn on Pathbar under Full Disk Access to see what is in here.", picture: .lock, [
            Choice(.systemSettings, "Open System Settings", keys: ["↩"]), Choice(.searchEverywhere, "Search everything else"),
        ])
    }

    public func unreadable(_ folder: String, isForbidden: Bool) -> EmptyScreen {
        EmptyScreen(
            "\(title(folder)) cannot be read", isForbidden ? "Your account on this Mac may not look into it." : "macOS could not list what is in it.",
            picture: isForbidden ? .lock : .folder(folder), [toFinder(folder)] + back(from: folder))
    }

    /// `nearest` is the closest folder above that is still there.
    public func gone(_ folder: String, isTyped: Bool, nearest: String?) -> EmptyScreen {
        let choices = (nearest.map { [Choice(.goTo($0), "Go to \(title($0))", keys: ["↩"])] } ?? []) + [Choice(.searchEverywhere, "Search everywhere")]
        if isTyped { return EmptyScreen("No folder \(quoted(title(folder)))", "Nothing is at \(PathForms.display(folder, home: home)).", choices) }
        let isDrive = folder.hasPrefix("/Volumes/") && nearest == nil
        return EmptyScreen("\(title(folder)) is no longer here", isDrive ? "Its drive is not connected." : "It was moved, renamed or deleted.", choices)
    }

    /// Nothing in a folder starts with what was typed of a path.
    public func noneStarting(with name: String, in folder: String) -> EmptyScreen {
        EmptyScreen(quoted(name), "Nothing in \(title(folder)) starts with this.", [Choice(.goTo(folder), "Go to \(title(folder))")])
    }

    /// Why a search in a folder can miss what is in it.
    public func unsearchedReason(in folder: String?, contents: FolderContents?, searched: Bool) -> String? {
        if let folder, !searched { return "Folders inside \(title(folder)) are not searched." }
        return contents.flatMap(unsearched)
    }

    public func nothingFound(_ miss: Miss) -> EmptyScreen {
        if miss.index == .erased {
            return EmptyScreen("The list of your files was deleted", "Read it again in Settings to search.", [Choice(.settings, "Open Settings", keys: ["⌘", ","])])
        }
        if miss.index == .failed {
            return EmptyScreen("Your home folder could not be read", "Pathbar cannot search until it can read it.", [Choice(.systemSettings, "Open System Settings")])
        }
        let words = TypedSearch(miss.query).words.trimmingCharacters(in: .whitespaces)
        let inFinder = words.isEmpty || miss.putting != nil ? [] : [Choice(.searchInFinder(words), "Search in Finder", detail: "also looks inside files")]
        let allTypes = Choice(.showAllTypes, "Show all types", keys: ["esc"])
        if let kind = miss.kind, miss.others > 0 || miss.query.isEmpty {
            let others = miss.others >= Self.limit ? "\(miss.others) or more" : "\(miss.others)"
            let text = miss.query.isEmpty ? "Other types are hidden." : miss.others == 1 ? "1 other thing has this name." : "\(others) other things have this name."
            return EmptyScreen(kind.none(named: miss.query.isEmpty ? nil : quoted(miss.query)), text, [allTypes] + inFinder)
        }
        var text = miss.putting != nil ? "No folder has this in its name."
            : TypedSearch(miss.query).filter != nil ? "Nothing fits all of this." : "No file or folder has this in its name."
        var choices = inFinder
        if let fewer = miss.fewer {
            choices.append(Choice(.type(fewer.text), "Look for \(quoted(fewer.text)) only", short: "Look for this", detail: "\(fewer.count)\(fewer.count >= Self.limit ? "+" : "") found"))
        }
        if case .reading(let count) = miss.index {
            text = "Not found yet. \(count.formatted()) files and folders read so far."
        } else if !miss.hasFullDiskAccess {
            text = "Without Full Disk Access, Desktop, Documents, Downloads and cloud folders are left out."
            choices.insert(Choice(.systemSettings, "Open System Settings"), at: 0)
        } else if let reason = miss.reason {
            text = reason
        }
        return EmptyScreen(quoted(miss.query), text, choices)
    }
}
