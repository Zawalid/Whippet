import FileIndex
import Foundation

/// What is in a ZIP file, as the preview shows it.
public struct ArchiveList: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var name: String
        public var isFolder: Bool
        public var size: Int64
        /// It is in the folder above it.
        public var isInside: Bool
    }

    /// Folders with what is directly in them.
    public var items: [Item] = []
    /// How many there are of these, of which `items` may only be the first.
    public var count = 0
    public var files = 0
    public var bytes: Int64 = 0
    /// It has more than was read.
    public var isCut = false
}

/// ZIP files and the like, by way of macOS's own tool.
enum Archive {
    typealias Problem = FileWork.Problem

    private static let endings = [".zip", ".tar", ".tgz", ".tar.gz"]
    private static let mark = "com.apple.quarantine"

    static func ending(_ name: String) -> String? { endings.first { name.lowercased().hasSuffix($0) && name.count > $0.count } }
    static func isArchive(_ name: String) -> Bool { ending(name) != nil }

    // MARK: Looking inside

    struct Entry: Equatable {
        var path: String
        var kind: Character
        var size: Int64
    }

    static func list(_ path: String, patience: TimeInterval, most: Int = 50_000) -> ArchiveList? {
        guard let entries = entries(path, patience: patience, most: most) else { return nil }
        var list = arrange(entries.all)
        list.isCut = entries.isCut
        return list
    }

    private static func entries(_ path: String, patience: TimeInterval, most: Int) -> (all: [Entry], isCut: Bool)? {
        guard ItemFacts.read(path)?.isCloudOnly == false else { return nil }
        var all: [Entry] = []
        let end = ArchiveTool.run(["-tvf", path, "--numeric-owner"], until: .now.addingTimeInterval(patience), isStopped: { all.count >= most }) { line, isError in
            if !isError, let entry = parse(line) { all.append(entry) }
        }
        // One that is damaged further on has a beginning, which says nothing about the rest.
        return end.code == 0 || end.isCut && !all.isEmpty ? (all, end.isCut) : nil
    }

    /// `drwxr-xr-x  0 501 20  0 Dec 26 14:02 the name`: seven fields after the first, and then the name after one space.
    static func parse(_ line: String) -> Entry? {
        var rest = Substring(line)
        var fields: [Substring] = []
        while fields.count < 8 {
            rest = rest.drop { $0 == " " }
            let field = rest.prefix { $0 != " " }
            if field.isEmpty { return nil }
            fields.append(field)
            rest = rest.dropFirst(field.count)
        }
        guard let kind = fields[0].first, let size = Int64(fields[4]) else { return nil }
        var name = String(rest.dropFirst())
        if kind == "l", let arrow = name.range(of: " -> ") { name = String(name[..<arrow.lowerBound]) }
        if kind == "h", let arrow = name.range(of: " link to ") { name = String(name[..<arrow.lowerBound]) }
        return Entry(path: unescaped(name), kind: kind, size: size)
    }

    /// The tool writes what is no letter as `\303`.
    private static func unescaped(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var (bytes, rest): ([UInt8], Substring) = ([], text[...])
        while let next = rest.first {
            rest.removeFirst()
            guard next == "\\" else {
                bytes += String(next).utf8
                continue
            }
            if let byte = UInt8(rest.prefix(3), radix: 8), rest.count >= 3 {
                bytes.append(byte)
                rest.removeFirst(3)
            } else {
                bytes += rest.first == "n" ? [32] : rest.first == "t" ? [32] : rest.first.map { Array(String($0).utf8) } ?? []
                rest = rest.dropFirst()
            }
        }
        // Old Windows programs do not say which letters they use, which mostly are these.
        let old = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatinUS.rawValue)))
        return String(validating: bytes, as: UTF8.self) ?? String(bytes: bytes, encoding: old) ?? String(decoding: bytes, as: UTF8.self)
    }

    /// Two levels of it, folders first and by name.
    static func arrange(_ entries: [Entry], most: Int = 400) -> ArchiveList {
        struct Place {
            var isFolder = false
            var size: Int64 = 0
        }
        var list = ArchiveList()
        var top: [String: Place] = [:]
        var inside: [String: [String: Place]] = [:]
        for entry in entries {
            let parts = entry.path.split(separator: "/").filter { $0 != "." }.map(String.init)
            // What only macOS understands of the file beside it, and puts back in there when it is unzipped.
            guard let first = parts.first, parts.last?.hasPrefix("._") != true else { continue }
            let isFolder = entry.kind == "d" || entry.path.hasSuffix("/")
            if !isFolder {
                list.files += 1
                list.bytes += entry.size
            }
            top[first, default: Place()].isFolder = parts.count > 1 || isFolder || top[first]?.isFolder == true
            top[first]?.size += entry.size
            if parts.count > 1 {
                inside[first, default: [:]][parts[1], default: Place()].isFolder = parts.count > 2 || isFolder || inside[first]?[parts[1]]?.isFolder == true
                inside[first]?[parts[1]]?.size += entry.size
            }
        }
        func sorted(_ places: [String: Place]) -> [(key: String, value: Place)] {
            places.sorted { $0.value.isFolder != $1.value.isFolder ? $0.value.isFolder : $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        }
        for (name, place) in sorted(top) {
            list.count += 1 + (inside[name]?.count ?? 0)
            guard list.items.count < most else { continue }
            list.items.append(.init(name: name, isFolder: place.isFolder, size: place.size, isInside: false))
            for (name, place) in sorted(inside[name] ?? [:]).prefix(most) { list.items.append(.init(name: name, isFolder: place.isFolder, size: place.size, isInside: true)) }
        }
        return list
    }

    // MARK: Making one

    static func zip(_ paths: [String], to held: String, _ progress: (Int64, Int64) -> Void, _ isStopped: () -> Bool) throws(Problem) {
        // Where it goes first: a large folder takes long, and it would be for nothing.
        let folder = PathForms.parent(held) ?? "/"
        guard access(folder, W_OK) == 0 else { throw FileWork.identity(folder) == nil ? .folderGone : .notAllowed }
        // Links with the names they get, so that two of the same name both fit and no name is taken for a command.
        let desk = NSTemporaryDirectory() + "pathbar-zip-" + UUID().uuidString
        guard mkdir(desk, 0o700) == 0 else { throw FileWork.problem(errno, desk) }
        defer { try? FileManager.default.removeItem(atPath: desk) }
        guard mkdir(desk + "/in", 0o700) == 0 else { throw FileWork.problem(errno, desk) }
        var (names, sizes, all): (Data, [String: Int64], Int64) = (Data(), [:], 0)
        var taken: Set<String> = []
        for path in paths {
            if isStopped() { throw .stopped }
            let tree = try Tree(path)
            let own = (path as NSString).lastPathComponent
            var (name, number) = (own, 1)
            // Some disks take A and a for one.
            while !taken.insert(name.lowercased()).inserted {
                number += 1
                let ending = NewFile.ending(of: own)
                name = NewFile.name(ending.isEmpty ? own : (own as NSString).deletingPathExtension, number, ending)
            }
            guard symlink(path, desk + "/in/" + name) == 0 else { throw FileWork.problem(errno, path) }
            names.append(contentsOf: Data(name.utf8) + [0])
            for entry in tree.entries where entry.size > 0 { sizes[name + entry.path] = entry.size }
            all += tree.bytes
        }
        do { try names.write(to: URL(filePath: desk + "/names")) } catch { throw .full }
        var count = Counter(sizes: sizes)
        progress(0, all)
        // Without what only macOS understands, which others see as a second file beside each.
        let words = ["-cvf", held, "--format", "zip", "-H", "--no-mac-metadata", "--exclude", ".DS_Store", "-C", desk + "/in", "--null", "-T", desk + "/names"]
        let end = ArchiveTool.run(words, isStopped: isStopped, asks: true) { line, isError in
            if isError, count.read(line) { progress(min(count.done, all), all) }
        }
        if end.isCut { throw .stopped }
        if end.code != 0 {
            // It does not say why it could not write.
            var disk = statfs()
            if end.said.contains("Write error"), statfs(folder, &disk) == 0, UInt64(disk.f_bavail) * UInt64(disk.f_bsize) < 1 << 20 { throw .full }
            throw problem(end.said)
        }
    }

    // MARK: Taking one apart

    /// One new folder beside it. What is in it alone and has its name comes out by itself, so there is no folder in a
    /// folder of the same name.
    static func unzip(_ path: String, by held: String, _ progress: (Int64, Int64) -> Void, _ isStopped: () -> Bool) throws(Problem) -> FileWork.Made {
        guard let facts = ItemFacts.read(path) else { throw .gone }
        if facts.isCloudOnly { throw .cloudOnly }
        guard access(path, R_OK) == 0 else { throw FileWork.problem(errno, path) }
        guard mkdir(held, 0o777) == 0 else { throw FileWork.problem(errno, PathForms.parent(held) ?? "/") }
        let name = (path as NSString).lastPathComponent
        let ending = ending(name) ?? ""
        // A ZIP file says at its end what is in it. Others would have to be read whole for that.
        let entries = ending == ".zip" ? entries(path, patience: 5, most: 500_000).flatMap { $0.isCut ? nil : $0.all } : nil
        let all = entries?.reduce(0) { $0 + $1.size } ?? 0
        progress(0, all)
        var isTwice = false
        var end = extract(path, held, [], entries ?? [], all, &isTwice, progress, isStopped)
        if !end.isCut, end.code != 0, ending == ".zip", end.said.contains("Illegal byte sequence") {
            // Its names are in the letters of old Windows programs.
            Tree.discard(held)
            guard mkdir(held, 0o777) == 0 else { throw FileWork.problem(errno, PathForms.parent(held) ?? "/") }
            end = extract(path, held, ["--options", "zip:hdrcharset=CP437"], entries ?? [], all, &isTwice, progress, isStopped)
        }
        if end.isCut { throw .stopped }
        if end.code != 0 { throw problem(end.said) }
        if isTwice { throw .other("names in it differ only in capitals, and this disk would keep just one of them") }
        try passOn(from: path, to: held)
        if isStopped() { throw .stopped }
        let found = (try? FileManager.default.contentsOfDirectory(atPath: held)) ?? []
        if found.isEmpty { throw .other("there is nothing in it") }
        let (folder, stem) = (PathForms.parent(path) ?? "/", String(name.dropLast(ending.count)))
        guard found.count == 1, found[0].precomposedStringWithCanonicalMapping == stem.precomposedStringWithCanonicalMapping else {
            return try FileWork.keep(held, in: folder, as: stem, ending: "")
        }
        let inner = held + "/" + found[0]
        var info = stat()
        let isFolder = lstat(inner, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
        // A folder that may not be changed cannot be moved either.
        if isFolder { chmod(inner, info.st_mode & 0o777 | 0o700) }
        // An app is a folder too, and would be none without its ending.
        let own = isFolder && !IndexRules.isPackage(stem) ? "" : NewFile.ending(of: stem)
        let made = try FileWork.keep(inner, in: folder, as: own.isEmpty ? stem : (stem as NSString).deletingPathExtension, ending: own)
        rmdir(held)
        return made
    }

    private static func extract(
        _ path: String, _ held: String, _ more: [String], _ entries: [Entry], _ all: Int64, _ isTwice: inout Bool, _ progress: (Int64, Int64) -> Void, _ isStopped: () -> Bool
    ) -> ArchiveTool.End {
        // A second `Readme` would quietly take the place of `README`.
        let isStrict = pathconf(held, _PC_CASE_SENSITIVE) == 1
        var names: [String: String] = [:]
        isTwice = false
        var hasTwo = false
        defer { isTwice = hasTwo }
        var count = Counter(sizes: Dictionary(entries.map { ($0.path, $0.size) }) { first, _ in first })
        // Any password will do: without one it would ask for it where nobody sees that.
        let words = ["-xvf", path, "-C", held, "--no-fflags", "--no-acls", "--passphrase", "none"] + more
        return ArchiveTool.run(words, isStopped: {
            // A long file says nothing until it is done.
            if all > 0, let current = count.current {
                var info = stat()
                if lstat(held + "/" + current, &info) == 0, info.st_mode & S_IFMT == S_IFREG { progress(min(count.done + Int64(info.st_size), all), all) }
            }
            return isStopped()
        }) { line, isError in
            guard isError, count.read(line) else { return }
            if all > 0 { progress(min(count.done, all), all) }
            // Two folders become one, and nothing is lost by that.
            if !isStrict, let name = count.current, !name.hasSuffix("/"), let other = names.updateValue(name, forKey: name.precomposedStringWithCanonicalMapping.lowercased()), other != name { hasTwo = true }
        }
    }

    /// macOS marks what came from the internet, and asks before it is opened for the first time. What was in it is no safer.
    private static func passOn(from path: String, to held: String) throws(Problem) {
        let size = getxattr(path, mark, nil, 0, 0, 0)
        guard size > 0 else { return }
        var value = [UInt8](repeating: 0, count: size)
        guard getxattr(path, mark, &value, size, 0, 0) == size else { throw FileWork.problem(errno, path) }
        for entry in try Tree(held).entries where entry.kind != S_IFLNK && !entry.isExtra {
            let item = held + entry.path
            if setxattr(item, mark, value, size, 0, XATTR_NOFOLLOW) == 0 { continue }
            // One that may not be written to.
            var info = stat()
            guard lstat(item, &info) == 0, chmod(item, info.st_mode & 0o777 | 0o600) == 0, setxattr(item, mark, value, size, 0, XATTR_NOFOLLOW) == 0 else { throw .other("it could not be marked as coming from the internet") }
            chmod(item, info.st_mode & 0o777)
        }
    }

    /// What the tool said, in our words.
    private static func problem(_ said: String) -> Problem {
        func has(_ words: String...) -> Bool { words.contains { said.localizedCaseInsensitiveContains($0) } }
        if has("No space left", "Disc quota") { return .full }
        if has("passphrase", "encrypted") { return .other("it has a password") }
        if has("contains '..'", "through symlink") { return .other("something in it would end up outside its folder") }
        if has("Permission denied", "not permitted") { return .notAllowed }
        if has("Unrecognized archive", "Truncated", "decompression failed", "damaged", "bad CRC", "malformed", "invalid", "Error opening archive", "bad data") { return .other("it is damaged") }
        return .other("macOS could not finish it")
    }

    /// How far the tool is, from what it says while it works.
    struct Counter {
        let sizes: [String: Int64]
        private(set) var current: String?
        private var finished: Int64 = 0
        private var part: Int64 = 0

        init(sizes: [String: Int64]) { self.sizes = sizes }

        var done: Int64 { finished + part }

        /// `a name` or `x name` when one begins, and `Current: name (copied/size bytes)` when it was asked.
        mutating func read(_ line: String) -> Bool {
            if line.hasPrefix("a ") || line.hasPrefix("x ") {
                if let current { finished += sizes[current] ?? 0 }
                (current, part) = (unescaped(String(line.dropFirst(2))), 0)
                return true
            }
            guard line.hasPrefix("Current: "), let open = line.lastIndex(of: "("), let slash = line[open...].firstIndex(of: "/"), let copied = Int64(line[line.index(after: open)..<slash]) else { return false }
            part = copied
            return true
        }
    }
}

/// One run of `bsdtar`, which comes with macOS and reads and writes ZIP files too.
enum ArchiveTool {
    struct End {
        var code: Int32
        /// What it complained about.
        var said: String
        /// It was stopped before it was done.
        var isCut: Bool
    }

    /// `isStopped` is asked several times a second. `asks` makes the tool say how far it is each time.
    static func run(_ words: [String], until end: Date = .distantFuture, isStopped: () -> Bool, asks: Bool = false, line use: (_ line: String, _ isError: Bool) -> Void) -> End {
        let process = Process()
        (process.executableURL, process.arguments) = (URL(filePath: "/usr/bin/bsdtar"), words)
        // Only so that it knows letters beyond the English ones.
        process.environment = ["PATH": "/usr/bin:/bin", "LC_CTYPE": "en_US.UTF-8", "TMPDIR": NSTemporaryDirectory()]
        process.currentDirectoryURL = URL(filePath: "/")
        let (out, errors) = (Pipe(), Pipe())
        (process.standardOutput, process.standardError, process.standardInput) = (out, errors, FileHandle.nullDevice)
        let isDone = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in isDone.signal() }
        do { try process.run() } catch { return End(code: -1, said: "", isCut: false) }
        try? out.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
        var files = [out, errors].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var rests = [Data(), Data()]
        var said: [String] = []
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        var (isCut, asked) = (false, Date.now)
        func take(_ index: Int, _ line: Data) {
            let line = String(decoding: line, as: UTF8.self)
            use(line, index == 1)
            // A complaint follows the name of the file on the same line. The first ones say what went wrong.
            if index == 1, line.contains(": "), !line.hasPrefix("In: "), !line.hasPrefix("Current: "), said.count < 50 { said.append(line) }
        }
        while files.contains(where: { $0.fd >= 0 }) {
            if isStopped() || Date.now > end {
                isCut = true
                break
            }
            if asks, asked.timeIntervalSinceNow < -0.2 {
                asked = .now
                kill(process.processIdentifier, SIGINFO)
            }
            guard poll(&files, 2, 100) > 0 else { continue }
            for index in files.indices where files[index].fd >= 0 && files[index].revents != 0 {
                let got = Darwin.read(files[index].fd, &buffer, buffer.count)
                if got < 0, errno == EINTR { continue }
                guard got > 0 else {
                    if !rests[index].isEmpty { take(index, rests[index]) }
                    files[index].fd = -1
                    continue
                }
                rests[index].append(contentsOf: buffer[..<got])
                let lines = rests[index].split(separator: 10, omittingEmptySubsequences: false)
                for line in lines.dropLast() { take(index, line) }
                rests[index] = Data(lines.last ?? Data())
            }
        }
        if isCut { process.terminate() }
        if isDone.wait(timeout: isCut ? .now() + 1 : .distantFuture) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
            isDone.wait()
        }
        return End(code: process.terminationReason == .exit ? process.terminationStatus : -1, said: said.joined(separator: "\n"), isCut: isCut)
    }
}
