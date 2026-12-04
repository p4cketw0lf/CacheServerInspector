import Foundation
import SQLite3

public enum SQLiteSnapshotError: Error, LocalizedError, Sendable {
    case fileNotFound(String)
    case permissionDenied(String)
    case copyFailed(String, String)
    case openFailed(String, Int32)
    case queryFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case let .fileNotFound(path):
            return "SQLite database not found at \(path)"
        case let .permissionDenied(path):
            return "Permission denied reading \(path)"
        case let .copyFailed(path, msg):
            return "Failed to copy \(path): \(msg)"
        case let .openFailed(path, code):
            return "Failed to open SQLite snapshot at \(path) (code \(code))"
        case let .queryFailed(sql, msg):
            return "SQLite query failed (\(msg)): \(sql)"
        }
    }
}

/// Safely copies a live SQLite database along with its `-wal` and `-shm` files
/// into an isolated temporary directory so Apple's live database is never locked.
public final class SQLiteSnapshot {
    public let tempDirectory: URL
    private(set) var db: OpaquePointer?

    public init(sourcePath: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourcePath) else {
            throw SQLiteSnapshotError.fileNotFound(sourcePath)
        }
        guard fm.isReadableFile(atPath: sourcePath) else {
            throw SQLiteSnapshotError.permissionDenied(sourcePath)
        }

        let tempDir = fm.temporaryDirectory.appendingPathComponent(
            "CacheServerInspector-\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.tempDirectory = tempDir

        let sourceURL = URL(fileURLWithPath: sourcePath)
        let dbFilename = sourceURL.lastPathComponent
        let destDBURL = tempDir.appendingPathComponent(dbFilename)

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
            throw SQLiteSnapshotError.copyFailed(sourcePath, "\(error)")
        }

        var handle: OpaquePointer?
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

    public func query(_ sql: String, rowHandler: (OpaquePointer) -> Void) throws {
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

    public static func columnString(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    public static func columnInt64(_ stmt: OpaquePointer, index: Int32) -> Int64 {
        sqlite3_column_int64(stmt, index)
    }

    public static func columnDouble(_ stmt: OpaquePointer, index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }
}
