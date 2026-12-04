import Foundation
import SQLite3

struct MetricsWindowSummary: Encodable, Sendable {
    let label: String
    let days: Int
    let rowCount: Int
    let bytesFromCacheToClient: Int64
    let bytesFromOriginToClient: Int64
    let bytesFromParentToClient: Int64
    let bytesFromPeerToClient: Int64
    let requestsFromClient: Int64
    let repliesFromCacheToClient: Int64
    let repliesFromOriginToClient: Int64

    var totalBytesToClient: Int64 {
        bytesFromCacheToClient + bytesFromOriginToClient + bytesFromParentToClient + bytesFromPeerToClient
    }

    var cacheHitRatio: Double {
        guard totalBytesToClient > 0 else { return 0 }
        return Double(bytesFromCacheToClient) / Double(totalBytesToClient)
    }
}

struct MetricsReport: Encodable, Sendable {
    let totalRows: Int
    let earliestTimestamp: Date?
    let latestTimestamp: Date?
    let windows: [MetricsWindowSummary]
}

enum MetricsReader {
    static let defaultPath = "/Library/Application Support/Apple/AssetCache/Metrics/Metrics.db"

    static func loadReport(dbPath: String = defaultPath) throws -> MetricsReport {
        let snapshot = try SQLiteSnapshot(sourcePath: dbPath)

        var totalRows = 0
        var minTS: Double?
        var maxTS: Double?

        try snapshot.query("SELECT COUNT(*), MIN(ZCREATIONDATE), MAX(ZCREATIONDATE) FROM ZMETRIC;") { stmt in
            totalRows = Int(SQLiteSnapshot.columnInt64(stmt, index: 0))
            minTS = SQLiteSnapshot.columnDouble(stmt, index: 1)
            maxTS = SQLiteSnapshot.columnDouble(stmt, index: 2)
        }

        let now = Date()
        let windowSpecs: [(String, Int)] = [
            ("24 Hours", 1),
            ("7 Days", 7),
            ("30 Days", 30)
        ]

        var windows: [MetricsWindowSummary] = []
        for (label, days) in windowSpecs {
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400).timeIntervalSinceReferenceDate
            let sql = """
            SELECT
                COUNT(*),
                COALESCE(SUM(ZBYTESFROMCACHETOCLIENT), 0),
                COALESCE(SUM(ZBYTESFROMORIGINTOCLIENT), 0),
                COALESCE(SUM(ZBYTESFROMPARENTTOCLIENT), 0),
                COALESCE(SUM(ZBYTESFROMPEERTOCLIENT), 0),
                COALESCE(SUM(ZREQUESTSFROMCLIENT), 0),
                COALESCE(SUM(ZREPLIESFROMCACHETOCLIENT), 0),
                COALESCE(SUM(ZREPLIESFROMORIGINTOCLIENT), 0)
            FROM ZMETRIC
            WHERE ZCREATIONDATE >= \(cutoff);
            """

            try snapshot.query(sql) { stmt in
                windows.append(MetricsWindowSummary(
                    label: label,
                    days: days,
                    rowCount: Int(SQLiteSnapshot.columnInt64(stmt, index: 0)),
                    bytesFromCacheToClient: SQLiteSnapshot.columnInt64(stmt, index: 1),
                    bytesFromOriginToClient: SQLiteSnapshot.columnInt64(stmt, index: 2),
                    bytesFromParentToClient: SQLiteSnapshot.columnInt64(stmt, index: 3),
                    bytesFromPeerToClient: SQLiteSnapshot.columnInt64(stmt, index: 4),
                    requestsFromClient: SQLiteSnapshot.columnInt64(stmt, index: 5),
                    repliesFromCacheToClient: SQLiteSnapshot.columnInt64(stmt, index: 6),
                    repliesFromOriginToClient: SQLiteSnapshot.columnInt64(stmt, index: 7)
                ))
            }
        }

        return MetricsReport(
            totalRows: totalRows,
            earliestTimestamp: minTS.map { Date(timeIntervalSinceReferenceDate: $0) },
            latestTimestamp: maxTS.map { Date(timeIntervalSinceReferenceDate: $0) },
            windows: windows
        )
    }
}
