import Foundation
import PathbarCore
import SQLite3
import Synchronization

/// What the files say, kept in one file: for every three letters in a row, the files that have them. It only narrows down
/// where to look, and what it names is read again. Uses the SQLite of macOS.
public final class InsideStore: @unchecked Sendable {
    public struct Entry: Sendable {
        public var path: String
        /// In seconds since 1970, as the list of names has it.
        public var changed: UInt32
        public var kind: InsideKind
        public var text: String
        /// For what takes long to read again: the text itself is kept too.
        public var isKept: Bool

        public init(path: String, changed: UInt32, kind: InsideKind, text: String, isKept: Bool = false) {
            (self.path, self.changed, self.kind, self.text, self.isKept) = (path, changed, kind, text, isKept)
        }
    }

    struct Known: Sendable {
        var changed: UInt32 = 0
        var kind = InsideKind.document
        /// False where a number is not used.
        var isThere = false
    }

    static let version = 1
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let file: String
    private let writer: OpaquePointer
    private let writing = NSLock()
    private let readers = Mutex<[OpaquePointerBox]>([])
    /// By number, for sorting without asking the disk.
    private let known = Mutex<[Known]>([])

    struct OpaquePointerBox: @unchecked Sendable { let pointer: OpaquePointer }

    /// Opens the one there, or makes a new one. An unreadable or older one is made again.
    public init?(file: URL) {
        self.file = file.path(percentEncoded: false)
        var opened = Self.open(self.file)
        // The one before may still be closing it, which is no reason to throw it away.
        let start = ContinuousClock.now
        while case .busy = opened, start.duration(to: .now) < .seconds(Self.patience) {
            usleep(50_000)
            opened = Self.open(self.file)
        }
        if case .unreadable = opened {
            Self.remove(file)
            opened = Self.open(self.file)
        }
        guard case .ready(let made) = opened else { return nil }
        writer = made
        load()
    }

    private enum Opened { case ready(OpaquePointer), busy, unreadable }

    /// Seconds to wait for another to let go of it.
    private static let patience = 10

    private static func open(_ file: String) -> Opened {
        var made: OpaquePointer?
        guard sqlite3_open_v2(file, &made, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let made else {
            sqlite3_close_v2(made)
            return .unreadable
        }
        sqlite3_busy_timeout(made, 2000)
        // Only the person's own account may read what their files say.
        chmod(file, 0o600)
        let isReady = Self.run(made, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA cache_size=-16000; PRAGMA journal_size_limit=16000000;")
            && [0, Self.version].contains(Self.number(made, "PRAGMA user_version"))
            && Self.run(made, """
                CREATE TABLE IF NOT EXISTS files(id INTEGER PRIMARY KEY, path TEXT NOT NULL UNIQUE, changed INTEGER NOT NULL, kind INTEGER NOT NULL);
                CREATE TABLE IF NOT EXISTS texts(id INTEGER PRIMARY KEY, text BLOB NOT NULL);
                CREATE TABLE IF NOT EXISTS marks(name TEXT PRIMARY KEY, value INTEGER NOT NULL);
                CREATE VIRTUAL TABLE IF NOT EXISTS said USING fts5(text, content='', contentless_delete=1, detail=none, tokenize='trigram case_sensitive 1');
                PRAGMA user_version=\(version);
                """)
        guard isReady else {
            let isBusy = [SQLITE_BUSY, SQLITE_LOCKED].contains(sqlite3_errcode(made))
            sqlite3_close_v2(made)
            return isBusy ? .busy : .unreadable
        }
        return .ready(made)
    }

    deinit {
        readers.withLock { $0 }.forEach { sqlite3_close_v2($0.pointer) }
        sqlite3_close_v2(writer)
    }

    public static func remove(_ file: URL) {
        for ending in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path(percentEncoded: false) + ending) }
    }

    /// On the disk, in bytes.
    public var size: Int64 {
        ["", "-wal"].reduce(0) { total, ending in
            var info = stat()
            return total + (stat(file + ending, &info) == 0 ? info.st_size : 0)
        }
    }

    public var count: Int { known.withLock { $0.count(where: \.isThere) } }

    private func load() {
        var all: [Known] = []
        Self.each(writer, "SELECT id, changed, kind FROM files") { row in
            let id = Int(sqlite3_column_int64(row, 0))
            while all.count <= id { all.append(Known()) }
            all[id] = Known(changed: UInt32(clamping: sqlite3_column_int64(row, 1)), kind: InsideKind(rawValue: Int(sqlite3_column_int(row, 2))) ?? .document, isThere: true)
            return true
        }
        known.withLock { $0 = all }
    }

    /// Everything was read once.
    public var isComplete: Bool {
        get {
            var isDone = false
            reading { isDone = Self.number($0, "SELECT value FROM marks WHERE name = 'complete'") == 1 }
            return isDone
        }
        set { writing.withLock { _ = Self.run(writer, "INSERT OR REPLACE INTO marks(name, value) VALUES('complete', \(newValue ? 1 : 0))") } }
    }

    // MARK: Changing

    /// All of them or none.
    @discardableResult
    public func put(_ entries: [Entry]) -> Bool {
        writing.withLock {
            guard Self.run(writer, "BEGIN IMMEDIATE") else { return false }
            var new: [(Int, Known)] = []
            for entry in entries {
                let old = Self.id(writer, of: entry.path)
                if let old, !drop(old) { return undo() }
                guard Self.change(writer, "INSERT INTO files(id, path, changed, kind) VALUES(?, ?, ?, ?)", {
                    if let old { sqlite3_bind_int64($0, 1, old) }
                    sqlite3_bind_text($0, 2, entry.path, -1, Self.transient)
                    sqlite3_bind_int64($0, 3, Int64(entry.changed))
                    sqlite3_bind_int($0, 4, Int32(entry.kind.rawValue))
                }) else { return undo() }
                let id = sqlite3_last_insert_rowid(writer)
                let folded = Folding.fold(entry.text)
                new.append((Int(id), Known(changed: entry.changed, kind: entry.kind, isThere: true)))
                // Nothing to find in it, which is remembered too.
                if folded.isEmpty { continue }
                guard Self.change(writer, "INSERT INTO said(rowid, text) VALUES(?, ?)", { row in
                    sqlite3_bind_int64(row, 1, id)
                    _ = folded.withUnsafeBytes { bytes in sqlite3_bind_text(row, 2, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count), Self.transient) }
                }) else { return undo() }
                if entry.isKept, let packed = try? (Data(entry.text.utf8) as NSData).compressed(using: .lzfse) {
                    guard Self.change(writer, "INSERT INTO texts(id, text) VALUES(?, ?)", {
                        sqlite3_bind_int64($0, 1, id)
                        sqlite3_bind_blob($0, 2, packed.bytes, Int32(packed.length), Self.transient)
                    }) else { return undo() }
                }
            }
            guard Self.run(writer, "COMMIT") else { return undo() }
            known.withLock { known in
                for (id, value) in new {
                    while known.count <= id { known.append(Known()) }
                    known[id] = value
                }
            }
            return true
        }
    }

    /// Files, or folders with everything in them.
    public func remove(_ paths: [String]) {
        writing.withLock {
            guard Self.run(writer, "BEGIN IMMEDIATE") else { return }
            var gone: [Int64] = []
            for path in paths {
                if let id = Self.id(writer, of: path) { gone.append(id) }
                // Everything between "folder/" and "folder0", the letter after the slash.
                Self.each(writer, "SELECT id FROM files WHERE path > ? AND path < ?", {
                    sqlite3_bind_text($0, 1, path + "/", -1, Self.transient)
                    sqlite3_bind_text($0, 2, path + "0", -1, Self.transient)
                }) { gone.append(sqlite3_column_int64($0, 0)); return true }
            }
            guard gone.allSatisfy(drop), Self.run(writer, "COMMIT") else { return _ = undo() }
            known.withLock { known in gone.forEach { known[Int($0)].isThere = false } }
        }
    }

    private func drop(_ id: Int64) -> Bool {
        ["DELETE FROM said WHERE rowid = ?", "DELETE FROM texts WHERE id = ?", "DELETE FROM files WHERE id = ?"].allSatisfy { sql in
            Self.change(writer, sql) { sqlite3_bind_int64($0, 1, id) }
        }
    }

    private func undo() -> Bool {
        _ = Self.run(writer, "ROLLBACK")
        return false
    }

    /// Makes searching quicker after much was added.
    public func tidy() { writing.withLock { _ = Self.run(writer, "INSERT INTO said(said) VALUES('optimize'); PRAGMA wal_checkpoint(TRUNCATE);") } }

    // MARK: Asking

    /// Every path and when it had changed.
    public func all() -> [String: UInt32] {
        var result: [String: UInt32] = [:]
        reading { Self.each($0, "SELECT path, changed FROM files") { row in
            result[Self.text(row, 0)] = UInt32(clamping: sqlite3_column_int64(row, 1))
            return true
        } }
        return result
    }

    /// The numbers of files that may say it, the last changed first, and apart by kind.
    func candidates(_ query: InsideQuery, under folder: String? = nil, isWanted: (UInt32) -> Bool = { _ in true }, isOutdated: () -> Bool) -> [InsideKind: [Int]] {
        guard let match = Self.match(query) else { return [:] }
        var known = known.withLock { $0 }
        if let folder {
            var here = [Known](repeating: Known(), count: known.count)
            reading { Self.each($0, "SELECT id FROM files WHERE path > ? AND path < ?", {
                sqlite3_bind_text($0, 1, folder + "/", -1, Self.transient)
                sqlite3_bind_text($0, 2, folder + "0", -1, Self.transient)
            }) { row in
                let id = Int(sqlite3_column_int64(row, 0))
                if id < known.count { here[id] = known[id] }
                return true
            } }
            known = here
        }
        var result: [InsideKind: [Int]] = [:]
        reading { reader in
            Self.each(reader, "SELECT rowid FROM said WHERE said MATCH ?", { sqlite3_bind_text($0, 1, match, -1, Self.transient) }) { row in
                let id = Int(sqlite3_column_int64(row, 0))
                if id < known.count, known[id].isThere, isWanted(known[id].changed) { result[known[id].kind, default: []].append(id) }
                return id & 1023 != 0 || !isOutdated()
            }
        }
        return result.mapValues { $0.sorted { (known[$0].changed, $0) > (known[$1].changed, $1) } }
    }

    func path(_ id: Int) -> String? {
        var path: String?
        reading { Self.each($0, "SELECT path FROM files WHERE id = ?", { sqlite3_bind_int64($0, 1, Int64(id)) }) { row in
            path = Self.text(row, 0)
            return false
        } }
        return path
    }

    /// The text kept of a file, unless the file has changed since.
    public func kept(_ path: String, notOlderThan date: Date? = nil) -> String? {
        var text: String?
        reading { Self.each($0, "SELECT texts.text, files.changed FROM files JOIN texts ON texts.id = files.id WHERE path = ?", { sqlite3_bind_text($0, 1, path, -1, Self.transient) }) { row in
            if let date, Double(sqlite3_column_int64(row, 1)) + 1 < date.timeIntervalSince1970 { return false }
            if let bytes = sqlite3_column_blob(row, 0) {
                let data = NSData(bytes: bytes, length: Int(sqlite3_column_bytes(row, 0)))
                text = (try? data.decompressed(using: .lzfse)).map { String(decoding: $0 as Data, as: UTF8.self) }
            }
            return false
        } }
        return text
    }

    /// Every three letters of the words, all of which a file must have.
    private static func match(_ query: InsideQuery) -> String? {
        var parts: [String] = []
        for term in query.terms {
            let letters = Array(String(decoding: term, as: UTF8.self).unicodeScalars)
            guard letters.count >= 3 else { continue }
            for start in 0...(letters.count - 3) {
                parts.append("\"" + String(String.UnicodeScalarView(letters[start..<start + 3])).replacing("\"", with: "\"\"") + "\"")
            }
        }
        var seen = Set<String>()
        parts = parts.filter { seen.insert($0).inserted }
        // More of them cost time and hardly leave out more.
        if parts.count > 16 { parts = stride(from: 0, to: 16, by: 1).map { parts[$0 * parts.count / 16] } }
        return parts.isEmpty ? nil : parts.joined(separator: " AND ")
    }

    // MARK: SQLite

    /// Several may read at once, also while something is written.
    private func reading(_ work: (OpaquePointer) -> Void) {
        var reader = readers.withLock { $0.popLast()?.pointer }
        if reader == nil {
            var made: OpaquePointer?
            guard sqlite3_open_v2(file, &made, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let made else {
                sqlite3_close_v2(made)
                return
            }
            sqlite3_busy_timeout(made, 1000)
            _ = Self.run(made, "PRAGMA cache_size=-4000; PRAGMA mmap_size=1073741824;")
            reader = made
        }
        guard let reader else { return }
        work(reader)
        let box = OpaquePointerBox(pointer: reader)
        let isKept = readers.withLock { all in
            if all.count < 4 { all.append(box) } else { return false }
            return true
        }
        if !isKept { sqlite3_close_v2(reader) }
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    private static func id(_ base: OpaquePointer, of path: String) -> Int64? {
        var id: Int64?
        each(base, "SELECT id FROM files WHERE path = ?", { sqlite3_bind_text($0, 1, path, -1, transient) }) { id = sqlite3_column_int64($0, 0); return false }
        return id
    }

    private static func number(_ base: OpaquePointer, _ sql: String) -> Int {
        var number = -1
        each(base, sql) { number = Int(sqlite3_column_int64($0, 0)); return false }
        return number
    }

    private static func run(_ base: OpaquePointer, _ sql: String) -> Bool { sqlite3_exec(base, sql, nil, nil, nil) == SQLITE_OK }

    private static func change(_ base: OpaquePointer, _ sql: String, _ bind: (OpaquePointer) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(base, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        return sqlite3_step(statement) == SQLITE_DONE
    }

    /// Goes on while `body` says so.
    private static func each(_ base: OpaquePointer, _ sql: String, _ bind: (OpaquePointer) -> Void = { _ in }, _ body: (OpaquePointer) -> Bool) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(base, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        while sqlite3_step(statement) == SQLITE_ROW, body(statement) {}
    }
}
