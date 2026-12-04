import Foundation

public enum AssetInventoryReader {
    public static func loadInventory(dataPath: String, serviceActive: Bool) throws -> [CachedAsset] {
        let dbPath = (dataPath as NSString).appendingPathComponent("AssetInfo.db")
        let snapshot = try SQLiteSnapshot(sourcePath: dbPath)

        struct RawRow {
            let guid: String
            let uri: String
            let totalBytes: Int64
            let creationDate: Date?
            let lastAccessed: Date?
        }

        var rawRows: [RawRow] = []
        let sql = """
        SELECT ZGUID, ZURI, ZTOTALBYTES, ZCREATIONDATE, ZLASTACCESSED
        FROM ZASSET
        ORDER BY ZTOTALBYTES DESC;
        """

        try snapshot.query(sql) { stmt in
            guard let guid = SQLiteSnapshot.columnString(stmt, index: 0),
                  let uri = SQLiteSnapshot.columnString(stmt, index: 1) else {
                return
            }
            let totalBytes = SQLiteSnapshot.columnInt64(stmt, index: 2)
            let created = SQLiteSnapshot.columnDouble(stmt, index: 3).map { Date(timeIntervalSinceReferenceDate: $0) }
            let accessed = SQLiteSnapshot.columnDouble(stmt, index: 4).map { Date(timeIntervalSinceReferenceDate: $0) }
            rawRows.append(RawRow(
                guid: guid,
                uri: uri,
                totalBytes: totalBytes,
                creationDate: created,
                lastAccessed: accessed
            ))
        }

        let fm = FileManager.default
        var results: [CachedAsset] = []
        results.reserveCapacity(rawRows.count)

        for row in rawRows {
            let assetDir = (dataPath as NSString).appendingPathComponent(row.guid)
            let diskStats = measureOnDiskChunks(directory: assetDir, fm: fm)

            let primaryChunkPath = (assetDir as NSString).appendingPathComponent("0")
            let archiveMeta = ArchiveInspector.inspect(filePath: primaryChunkPath)
            let classification = AssetClassifier.classify(uri: row.uri, archive: archiveMeta)

            let readiness: AssetReadiness
            if !serviceActive {
                readiness = .serviceInactive
            } else if diskStats.fileCount == 0 {
                readiness = .missing
            } else if diskStats.logicalBytes == row.totalBytes && diskStats.allocatedBytes >= row.totalBytes {
                readiness = .ready
            } else {
                readiness = .partial
            }

            results.append(CachedAsset(
                guid: row.guid,
                displayName: classification.displayName,
                subtitle: classification.subtitle,
                category: classification.category,
                format: archiveMeta.format,
                expectedBytes: row.totalBytes,
                onDiskLogicalBytes: diskStats.logicalBytes,
                onDiskAllocatedBytes: diskStats.allocatedBytes,
                readiness: readiness,
                uri: row.uri,
                diskPath: assetDir,
                bundleID: archiveMeta.bundleID,
                version: archiveMeta.version,
                buildNumber: archiveMeta.buildNumber,
                developerName: nil,
                iconURL: nil,
                creationDate: row.creationDate,
                lastAccessed: row.lastAccessed
            ))
        }

        return results
    }

    private static func measureOnDiskChunks(
        directory: String,
        fm: FileManager
    ) -> (fileCount: Int, logicalBytes: Int64, allocatedBytes: Int64) {
        guard let entries = try? fm.contentsOfDirectory(atPath: directory) else {
            return (0, 0, 0)
        }
        var count = 0
        var logical: Int64 = 0
        var allocated: Int64 = 0

        for entry in entries where !entry.hasPrefix(".") {
            let fullPath = (directory as NSString).appendingPathComponent(entry)
            var st = stat()
            if stat(fullPath, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG {
                count += 1
                logical += Int64(st.st_size)
                allocated += Int64(st.st_blocks) * 512
            }
        }
        return (count, logical, allocated)
    }
}
