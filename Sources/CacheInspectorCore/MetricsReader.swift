import Foundation

public enum MetricsTimeWindow: String, CaseIterable, Identifiable, Sendable {
    case hours24 = "24 Hours"
    case days7 = "7 Days"
    case days30 = "30 Days"

    public var id: String { rawValue }

    public var durationSeconds: TimeInterval {
        switch self {
        case .hours24: return 24 * 3600
        case .days7: return 7 * 86_400
        case .days30: return 30 * 86_400
        }
    }

    public var bucketIntervalSeconds: TimeInterval {
        switch self {
        case .hours24: return 3600          // Hourly buckets
        case .days7: return 6 * 3600        // 6-hour buckets
        case .days30: return 86_400         // Daily buckets
        }
    }
}

public struct MetricsSample: Sendable {
    public let timestamp: Date
    public let bytesFromCacheToClient: Int64
    public let bytesFromOriginToClient: Int64
    public let bytesFromParentToClient: Int64
    public let bytesFromPeerToClient: Int64
    public let requestsFromClient: Int64
    public let repliesFromCacheToClient: Int64
    public let repliesFromOriginToClient: Int64
}

public struct MetricsBucket: Identifiable, Sendable {
    public var id: Date { startDate }
    public let startDate: Date
    public let bytesFromCache: Int64
    public let bytesFromOrigin: Int64
    public let bytesFromParent: Int64
    public let bytesFromPeer: Int64
    public let requests: Int64

    public var totalBytes: Int64 {
        bytesFromCache + bytesFromOrigin + bytesFromParent + bytesFromPeer
    }

    public var hitRate: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesFromCache) / Double(totalBytes)
    }
}

public struct MetricsWindowData: Sendable {
    public let window: MetricsTimeWindow
    public let buckets: [MetricsBucket]
    public let totalBytesFromCache: Int64
    public let totalBytesFromOrigin: Int64
    public let totalBytesFromParent: Int64
    public let totalBytesFromPeer: Int64
    public let totalRequests: Int64
    public let repliesFromCache: Int64
    public let repliesFromOrigin: Int64

    public var totalBytesServed: Int64 {
        totalBytesFromCache + totalBytesFromOrigin + totalBytesFromParent + totalBytesFromPeer
    }

    public var cacheHitRatio: Double {
        guard totalBytesServed > 0 else { return 0 }
        return Double(totalBytesFromCache) / Double(totalBytesServed)
    }

    public var hasPeerOrParentTraffic: Bool {
        totalBytesFromParent > 0 || totalBytesFromPeer > 0
    }
}

public struct MetricsSnapshot: Sendable {
    public let totalRows: Int
    public let windows: [MetricsTimeWindow: MetricsWindowData]
}

public enum MetricsReader {
    public static let defaultPath = "/Library/Application Support/Apple/AssetCache/Metrics/Metrics.db"

    public static func loadSnapshot(dbPath: String = defaultPath) throws -> MetricsSnapshot {
        let snapshot = try SQLiteSnapshot(sourcePath: dbPath)
        let now = Date()
        let cutoff30d = now.addingTimeInterval(-30 * 86_400).timeIntervalSinceReferenceDate

        var totalRows = 0
        try snapshot.query("SELECT COUNT(*) FROM ZMETRIC;") { stmt in
            totalRows = Int(SQLiteSnapshot.columnInt64(stmt, index: 0))
        }

        var samples: [MetricsSample] = []
        let sql = """
        SELECT
            ZCREATIONDATE,
            COALESCE(ZBYTESFROMCACHETOCLIENT, 0),
            COALESCE(ZBYTESFROMORIGINTOCLIENT, 0),
            COALESCE(ZBYTESFROMPARENTTOCLIENT, 0),
            COALESCE(ZBYTESFROMPEERTOCLIENT, 0),
            COALESCE(ZREQUESTSFROMCLIENT, 0),
            COALESCE(ZREPLIESFROMCACHETOCLIENT, 0),
            COALESCE(ZREPLIESFROMORIGINTOCLIENT, 0)
        FROM ZMETRIC
        WHERE ZCREATIONDATE >= \(cutoff30d)
        ORDER BY ZCREATIONDATE ASC;
        """

        try snapshot.query(sql) { stmt in
            guard let ts = SQLiteSnapshot.columnDouble(stmt, index: 0) else { return }
            samples.append(MetricsSample(
                timestamp: Date(timeIntervalSinceReferenceDate: ts),
                bytesFromCacheToClient: SQLiteSnapshot.columnInt64(stmt, index: 1),
                bytesFromOriginToClient: SQLiteSnapshot.columnInt64(stmt, index: 2),
                bytesFromParentToClient: SQLiteSnapshot.columnInt64(stmt, index: 3),
                bytesFromPeerToClient: SQLiteSnapshot.columnInt64(stmt, index: 4),
                requestsFromClient: SQLiteSnapshot.columnInt64(stmt, index: 5),
                repliesFromCacheToClient: SQLiteSnapshot.columnInt64(stmt, index: 6),
                repliesFromOriginToClient: SQLiteSnapshot.columnInt64(stmt, index: 7)
            ))
        }

        var windows: [MetricsTimeWindow: MetricsWindowData] = [:]
        for window in MetricsTimeWindow.allCases {
            windows[window] = aggregate(samples: samples, for: window, endingAt: now)
        }

        return MetricsSnapshot(totalRows: totalRows, windows: windows)
    }

    private static func aggregate(
        samples: [MetricsSample],
        for window: MetricsTimeWindow,
        endingAt now: Date
    ) -> MetricsWindowData {
        let interval = window.bucketIntervalSeconds
        let start = now.addingTimeInterval(-window.durationSeconds)
        let alignedStartEpoch = floor(start.timeIntervalSince1970 / interval) * interval
        let alignedEndEpoch = floor(now.timeIntervalSince1970 / interval) * interval

        var bucketMap: [TimeInterval: (cache: Int64, origin: Int64, parent: Int64, peer: Int64, req: Int64)] = [:]
        var cursor = alignedStartEpoch
        while cursor <= alignedEndEpoch {
            bucketMap[cursor] = (0, 0, 0, 0, 0)
            cursor += interval
        }

        var totalCache: Int64 = 0
        var totalOrigin: Int64 = 0
        var totalParent: Int64 = 0
        var totalPeer: Int64 = 0
        var totalReq: Int64 = 0
        var totalCacheReplies: Int64 = 0
        var totalOriginReplies: Int64 = 0

        for sample in samples where sample.timestamp >= start {
            totalCache += sample.bytesFromCacheToClient
            totalOrigin += sample.bytesFromOriginToClient
            totalParent += sample.bytesFromParentToClient
            totalPeer += sample.bytesFromPeerToClient
            totalReq += sample.requestsFromClient
            totalCacheReplies += sample.repliesFromCacheToClient
            totalOriginReplies += sample.repliesFromOriginToClient

            let key = floor(sample.timestamp.timeIntervalSince1970 / interval) * interval
            var entry = bucketMap[key] ?? (0, 0, 0, 0, 0)
            entry.cache += sample.bytesFromCacheToClient
            entry.origin += sample.bytesFromOriginToClient
            entry.parent += sample.bytesFromParentToClient
            entry.peer += sample.bytesFromPeerToClient
            entry.req += sample.requestsFromClient
            bucketMap[key] = entry
        }

        let sortedBuckets = bucketMap.keys.sorted().map { epoch -> MetricsBucket in
            let v = bucketMap[epoch]!
            return MetricsBucket(
                startDate: Date(timeIntervalSince1970: epoch),
                bytesFromCache: v.cache,
                bytesFromOrigin: v.origin,
                bytesFromParent: v.parent,
                bytesFromPeer: v.peer,
                requests: v.req
            )
        }

        return MetricsWindowData(
            window: window,
            buckets: sortedBuckets,
            totalBytesFromCache: totalCache,
            totalBytesFromOrigin: totalOrigin,
            totalBytesFromParent: totalParent,
            totalBytesFromPeer: totalPeer,
            totalRequests: totalReq,
            repliesFromCache: totalCacheReplies,
            repliesFromOrigin: totalOriginReplies
        )
    }
}
