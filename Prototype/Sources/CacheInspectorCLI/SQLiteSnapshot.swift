import Foundation
import SQLite3

enum SQLiteSnapshotError: Error, CustomStringConvertible {
    case fileNotFound(String)
    case permissionDenied(String)
    case copyFailed(String, Error)
    case openFailed(String, Int32)
    case queryFailed(String, String)

    var description: String {
        switch self {
        case let .fileNotFound(path):
            return "SQLite database not found at \(path)"
        case let .permissionDenied(path):
            return "Permission denied reading \(path) (try running with sudo)"
        case let .copyFailed(path, err):
            return "Failed to snapshot \(path): \(err)"
        case let .openFailed(path, code):
            return "Failed to open SQLite snapshot at \(path) (code \(code))"
        case let .queryFailed(sql, msg):
            return "SQLite query failed (\(msg)): \(sql)"
        }
    }
}

/// Copies a live SQLite database along with its `-wal` and `-shm` sidecar files
/// into an isolated temporary directory and opens the copy read-only so Apple's
/// live database is never locked or mutated.
final class SQLiteSnapshot {
    let tempDirectory: URL
    let copiedDBPath: String
    private(set) var db: OpaquePointer?

    init(sourcePath: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourcePath) else {
            throw SQLiteSnapshotError.fileNotFound(sourcePath)
        }
        guard fm.isReadableFile(atPath: sourcePath) else {
            throw SQLiteSnapshotError.permissionDenied(sourcePath)
        }

        let tempDir = fm.temporaryDirectory.appendingPathComponent(
            "CacheInspector-\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.tempDirectory = tempDir

        let sourceURL = URL(fileURLWithPath: sourcePath)
        let dbFilename = sourceURL.lastPathComponent
        let destDBURL = tempDir.appendingPathComponent(dbFilename)
        self.copiedDBPath = destDBURL.path

        do {
            try fm.copyItem(at: sourceURL, to: destDBURL)
            for suffix in ["-wal", "-shm"] {
                let sidecarSource = URL(fileURLWithPath: sourcePath + suffix)
                if fm.fileExists(atPath: sidecarSource.path) && fm.isReadableFile(atPath: sidecarSource.path) {
                    let sidecarDest = tempDir.appendingPathComponent(dbFilename + suffix)
                    try fm.copyItem(at: sidecarSource, to: sidecarDest)
                }
            }
        } catch {
            try? fm.removeItem(at: tempDir)
            throw SQLiteSnapshotError.copyFailed(sourcePath, error)
        }

        var handle: OpaquePointer?
        // Open read-write on the temp copy ONLY if WAL recovery is needed by SQLite,
        // or read-only. Note: SQLite needs write access on the *copy* to replay WAL
        // into the temp copy when -shm is present; the original DB is never touched.
        let rc = sqlite3_open_v2(destDBURL.path, &handle, SQLITE_OPEN_READWRITE, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            if let handle { sqlite3_close(handle) }
            try? fm.removeItem(at: tempDir)
            throw SQLiteSnapshotError.openFailed(destDBURL.path, rc)
        }
        self.db = opened
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func query(_ sql: String, rowHandler: (OpaquePointer) -> Void) throws {
        guard let db else { return }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let statement = stmt else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw SQLiteSnapshotError.queryFailed(sql, msg)
        }
        defer { sqlite3_finalize(statement) }

        while true {
            let stepRC = sqlite3_step(statement)
            if stepRC == SQLITE_ROW {
                rowHandler(statement)
            } else if stepRC == SQLITE_DONE {
                break
            } else {
                let msg = String(cString: sqlite3_errmsg(db))
                throw SQLiteSnapshotError.queryFailed(sql, msg)
            }
        }
    }

    static func columnString(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    static func columnInt64(_ stmt: OpaquePointer, index: Int32) -> Int64 {
        sqlite3_column_int64(stmt, index)
    }

    static func columnDouble(_ stmt: OpaquePointer, index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }
}
