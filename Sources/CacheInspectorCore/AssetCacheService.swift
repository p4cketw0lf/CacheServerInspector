import Foundation

public struct AssetCacheStatusResponse: Decodable, Sendable {
    public let name: String
    public let result: AssetCacheStatus
}

public struct AssetCacheStatus: Decodable, Encodable, Sendable {
    public let activated: Bool
    public let active: Bool
    public let actualCacheUsed: Int64
    public let cacheDetails: [String: Int64]
    public let cacheFree: Int64
    public let cacheLimit: Int64
    public let cacheStatus: String
    public let cacheUsed: Int64
    public let personalCacheUsed: Int64
    public let port: Int
    public let privateAddresses: [String]
    public let publicAddress: String?
    public let serverGUID: String
    public let startupStatus: String
    public let totalBytesAreSince: String
    public let totalBytesReturnedToClients: Int64
    public let totalBytesReturnedToChildren: Int64
    public let totalBytesReturnedToPeers: Int64
    public let totalBytesStoredFromOrigin: Int64
    public let totalBytesStoredFromParents: Int64
    public let totalBytesStoredFromPeers: Int64
    public let version: String

    enum CodingKeys: String, CodingKey {
        case activated = "Activated"
        case active = "Active"
        case actualCacheUsed = "ActualCacheUsed"
        case cacheDetails = "CacheDetails"
        case cacheFree = "CacheFree"
        case cacheLimit = "CacheLimit"
        case cacheStatus = "CacheStatus"
        case cacheUsed = "CacheUsed"
        case personalCacheUsed = "PersonalCacheUsed"
        case port = "Port"
        case privateAddresses = "PrivateAddresses"
        case publicAddress = "PublicAddress"
        case serverGUID = "ServerGUID"
        case startupStatus = "StartupStatus"
        case totalBytesAreSince = "TotalBytesAreSince"
        case totalBytesReturnedToClients = "TotalBytesReturnedToClients"
        case totalBytesReturnedToChildren = "TotalBytesReturnedToChildren"
        case totalBytesReturnedToPeers = "TotalBytesReturnedToPeers"
        case totalBytesStoredFromOrigin = "TotalBytesStoredFromOrigin"
        case totalBytesStoredFromParents = "TotalBytesStoredFromParents"
        case totalBytesStoredFromPeers = "TotalBytesStoredFromPeers"
        case version = "Version"
    }

    public var usedFraction: Double {
        guard cacheLimit > 0 else { return 0 }
        return min(max(Double(actualCacheUsed) / Double(cacheLimit), 0), 1)
    }
}

public struct AssetCacheSettingsResponse: Decodable, Sendable {
    public let name: String
    public let result: AssetCacheSettings
}

public struct AssetCacheSettings: Decodable, Encodable, Sendable {
    public let allowPersonalCaching: Bool
    public let allowSharedCaching: Bool
    public let allowTetheredCaching: Bool
    public let cacheLimit: Int64
    public let dataPath: String
    public let localSubnetsOnly: Bool

    enum CodingKeys: String, CodingKey {
        case allowPersonalCaching = "AllowPersonalCaching"
        case allowSharedCaching = "AllowSharedCaching"
        case allowTetheredCaching = "AllowTetheredCaching"
        case cacheLimit = "CacheLimit"
        case dataPath = "DataPath"
        case localSubnetsOnly = "LocalSubnetsOnly"
    }
}

public enum AssetCacheServiceError: Error, LocalizedError, Sendable {
    case commandFailed(String, Int32, String)
    case decodingFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case let .commandFailed(cmd, code, stderr):
            return "Command '\(cmd)' failed (exit \(code)): \(stderr)"
        case let .decodingFailed(cmd, msg):
            return "Failed to decode output of '\(cmd)': \(msg)"
        }
    }
}

public enum AssetCacheService {
    public static func fetchStatus() throws -> AssetCacheStatus {
        let data = try runUtil(arguments: ["status", "--json"])
        do {
            let response = try JSONDecoder().decode(AssetCacheStatusResponse.self, from: data)
            return response.result
        } catch {
            throw AssetCacheServiceError.decodingFailed("AssetCacheManagerUtil status --json", "\(error)")
        }
    }

    public static func fetchSettings() throws -> AssetCacheSettings {
        let data = try runUtil(arguments: ["settings", "--json"])
        do {
            let response = try JSONDecoder().decode(AssetCacheSettingsResponse.self, from: data)
            return response.result
        } catch {
            throw AssetCacheServiceError.decodingFailed("AssetCacheManagerUtil settings --json", "\(error)")
        }
    }

    private static func runUtil(arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/AssetCacheManagerUtil")
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let stderrText = String(data: stderrData, encoding: .utf8) ?? ""
            throw AssetCacheServiceError.commandFailed(
                "AssetCacheManagerUtil \(arguments.joined(separator: " "))",
                process.terminationStatus,
                stderrText
            )
        }
        return stdoutData
    }
}
