import Foundation
import SQLite3

/// Reads the folders Zed has open from its database, which is in use while it is read. No lock is taken and no file is
/// made beside it: what was written last is read from the log without the file the processes share. When it cannot be
/// read at once it is left.
enum ZedDatabase {
    private static let query = "SELECT paths FROM workspaces WHERE remote_connection_id IS NULL ORDER BY timestamp DESC LIMIT 20"

    static func folders(_ path: String) -> [String] {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return [] }
        // A change half written there would be read as if it were done.
        if stat(path + "-journal", &info) == 0, info.st_size > 0 { return [] }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#;")
        guard let name = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return [] }
        // Without a log all is in the database, which is then not to be changed under the reader.
        let how = stat(path + "-wal", &info) == 0 ? "?mode=ro&vfs=unix-none" : "?mode=ro&immutable=1"
        var database: OpaquePointer?, statement: OpaquePointer?
        defer {
            sqlite3_finalize(statement)
            sqlite3_close(database)
        }
        guard sqlite3_open_v2("file:" + name + how, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
            // Without this a log cannot be read where nothing may be locked.
            sqlite3_exec(database, "PRAGMA locking_mode=EXCLUSIVE", nil, nil, nil) == SQLITE_OK,
            sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        var all: [String] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) { all += String(cString: text).split(whereSeparator: \.isNewline).map(String.init) }
            step = sqlite3_step(statement)
        }
        return step == SQLITE_DONE ? all : []
    }
}
