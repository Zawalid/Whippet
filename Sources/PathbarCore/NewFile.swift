import FileIndex
import Foundation

/// Making a file by typing `new notes.md` inside a folder.
public enum NewFile {
    public enum Request: Equatable, Sendable {
        /// Which sorts of file there are; `stem` is a name typed without an ending.
        case kinds(stem: String?)
        case create(name: String)
    }

    /// A file of the owner's to start from.
    public struct Template: Equatable, Sendable {
        public let path: String

        public init(path: String) { self.path = path }

        var name: String { (path as NSString).lastPathComponent }
        public var title: String { ending.isEmpty ? name : (name as NSString).deletingPathExtension }
        public var ending: String { NewFile.ending(of: name) }
    }

    /// What was typed, with everything needed to list it.
    public struct Offer: Sendable {
        let request: Request
        let templates: [Template]
        /// The template picked from the list of kinds.
        let chosen: Template?

        public init?(_ query: String, templates: [Template], chosen: Template?) {
            guard var request = NewFile.request(query) else { return nil }
            // What follows a template such as Makefile is the whole name.
            if case .kinds(let stem?) = request, chosen?.ending == "" { request = .create(name: stem) }
            (self.request, self.templates, self.chosen) = (request, templates, chosen)
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case taken, notAllowed, nameTooLong, folderGone
        case other(String)
    }

    public static let word = "new"

    /// Nil for an ordinary search.
    public static func request(_ query: String) -> Request? {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.prefix(word.count).lowercased() == word else { return nil }
        let rest = query.dropFirst(word.count)
        if rest.isEmpty { return .kinds(stem: nil) }
        guard rest.first == " ", !rest.contains("/") else { return nil }
        let name = rest.trimmingCharacters(in: .whitespaces)
        if !ending(of: name).isEmpty || name.hasPrefix(".") && name.contains(where: { $0 != "." }) { return .create(name: name) }
        let stem = String(name.reversed().drop { $0 == "." }.reversed())
        return stem.isEmpty ? nil : .kinds(stem: stem)
    }

    /// Empty when what follows the last dot is not one, as in `Dr. Smith` and `plan 2.0`.
    public static func ending(of name: String) -> String {
        let ending = (name as NSString).pathExtension
        return ending.contains(where: \.isLetter) && !ending.contains(where: \.isWhitespace) ? ending : ""
    }

    /// The visible files directly in the Templates folder, by name.
    public static func templates(in folder: String) -> [Template] {
        let contents = try? FolderContents.read(folder)
        return (contents?.items ?? []).filter { !$0.isFolder && !$0.isHidden }.map { Template(path: folder + "/" + $0.name) }.filter(isOwn)
    }

    /// Pathbar may read what other programs may not. A template that is a link, or a Templates folder that is one, could
    /// make it copy such a file to where they can.
    private static func isOwn(_ template: Template) -> Bool {
        [template.path, PathForms.parent(template.path) ?? "/"].allSatisfy { path in
            var info = stat()
            return lstat(path, &info) == 0 && info.st_mode & S_IFMT != S_IFLNK
        }
    }

    /// The sorts of file there are.
    static func kinds(_ templates: [Template]) -> [(title: String, ending: String, template: Template?)] {
        [("Text file", "txt", nil), ("Markdown file", "md", nil)] + templates.map { ($0.title, $0.ending, $0) }
    }

    static func name(_ stem: String, _ number: Int, _ ending: String) -> String {
        stem + (number == 1 ? "" : " \(number)") + (ending.isEmpty ? "" : "." + ending)
    }

    /// Makes `untitled.txt`, or the first numbered one that is free, and returns its path.
    public static func makeUntitled(in folder: String, ending: String, from template: Template?) throws(Failure) -> String {
        let stem = ending.isEmpty ? template?.title ?? "untitled" : "untitled"
        for number in 1...10_000 {
            let path = (folder == "/" ? "" : folder) + "/" + name(stem, number, ending)
            do throws(Failure) {
                try make(path, from: template)
                return path
            } catch {
                if error != .taken { throw error }
            }
        }
        throw .taken
    }

    /// Fails when the name is taken. The disk decides that while it makes the file, so nothing is ever overwritten.
    public static func make(_ path: String, from template: Template?) throws(Failure) {
        if let template {
            let source = template.path
            var info = stat()
            // Copying a file onto itself would count as done.
            if lstat(path, &info) == 0 { throw .taken }
            guard lstat(source, &info) == 0 else { throw failure(errno) }
            guard isOwn(template) else { throw .other("a template cannot be a link") }
            if info.st_mode & S_IFMT == S_IFDIR {
                try copyFolder(source, path)
            } else {
                // A quick copy that never replaces anything.
                guard copyfile(source, path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 else { throw failure(errno) }
            }
            // The template may be locked, to keep it as it is. What is made from it must not be.
            if lstat(path, &info) == 0 {
                lchflags(path, info.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND))
                lchmod(path, info.st_mode & 0o7777 | S_IWUSR)
            }
            let now = Date()
            try? FileManager.default.setAttributes([.creationDate: now, .modificationDate: now], ofItemAtPath: path)
        } else {
            let file = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
            guard file >= 0 else { throw failure(errno) }
            close(file)
        }
    }

    /// Some documents, such as rich text with pictures, are folders.
    private static func copyFolder(_ source: String, _ path: String) throws(Failure) {
        do {
            try FileManager.default.copyItem(atPath: source, toPath: path)
        } catch {
            let error = error as NSError
            if error.code == NSFileWriteFileExistsError { throw .taken }
            let reason = error.underlyingErrors.first as NSError?
            throw reason?.domain == NSPOSIXErrorDomain ? failure(Int32(reason!.code)) : .other(error.localizedDescription)
        }
    }

    private static func failure(_ code: Int32) -> Failure {
        switch code {
        case EEXIST: .taken
        case EACCES, EPERM, EROFS: .notAllowed
        case ENAMETOOLONG: .nameTooLong
        case ENOENT, ENOTDIR: .folderGone
        default: .other(String(cString: strerror(code)))
        }
    }
}

extension ListBuilder {
    /// The rows for what was asked, and whether they go before what was found.
    func newFile(_ offer: NewFile.Offer, in contents: FolderContents) -> LauncherList.Section {
        let base = contents.path == "/" ? "/" : contents.path + "/"
        func item(named name: String) -> FolderContents.Item? {
            contents.items.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        switch offer.request {
        case .create(let name):
            if let taken = item(named: name) {
                let row = LauncherRow(path: base + taken.name, name: taken.name, isFolder: taken.isFolder, size: taken.size)
                return LauncherList.Section("Already in \(title(contents.path))", [row], counted: false)
            }
            var sources: [NewFile.Template?] = [nil]
            sources += offer.templates.filter { $0.ending.caseInsensitiveCompare(NewFile.ending(of: name)) == .orderedSame }
            if let chosen = offer.chosen, let index = sources.firstIndex(of: chosen) { sources.insert(sources.remove(at: index), at: 0) }
            let rows = sources.map { source in
                LauncherRow(
                    kind: .create(source), path: base + name, name: "Create \(name)", isFolder: false,
                    detail: source.map { "from \($0.title)" } ?? "empty, in \(title(contents.path))")
            }
            return LauncherList.Section("New file", rows, counted: false)
        case .kinds(let stem):
            let rows = NewFile.kinds(offer.templates).map { kind in
                let name = free(stem ?? (kind.ending.isEmpty ? kind.title : "untitled"), kind.ending, isTaken: { stem == nil && item(named: $0) != nil })
                return LauncherRow(kind: .newKind(kind.template, name: name), path: base + name, name: kind.title, isFolder: false, detail: name)
            }
            return LauncherList.Section("New file", rows, counted: false)
        }
    }

    private func free(_ stem: String, _ ending: String, isTaken: (String) -> Bool) -> String {
        NewFile.name(stem, (1...).first { !isTaken(NewFile.name(stem, $0, ending)) } ?? 1, ending)
    }
}
