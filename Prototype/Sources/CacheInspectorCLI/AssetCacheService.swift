import Foundation

struct AssetCacheStatusResponse: Decodable, Sendable {
    let name: String
    let result: AssetCacheStatus
}

struct AssetCacheStatus: Decodable, Encodable, Sendable {
    let activated: Bool
    let active: Bool
    let actualCacheUsed: Int64
    let cacheDetails: [String: Int64]
    let cacheFree: Int64
    let cacheLimit: Int64
    let cacheStatus: String
    let cacheUsed: Int64
    let personalCacheUsed: Int64
    let port: Int
    let serverGUID: String
    let startupStatus: String
    let totalBytesAreSince: String
    let totalBytesReturnedToClients: Int64
    let totalBytesStoredFromOrigin: Int64
    let totalBytesStoredFromParents: Int64
    let totalBytesStoredFromPeers: Int64
    let version: String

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
        case serverGUID = "ServerGUID"
        case startupStatus = "StartupStatus"
        case totalBytesAreSince = "TotalBytesAreSince"
        case totalBytesReturnedToClients = "TotalBytesReturnedToClients"
        case totalBytesStoredFromOrigin = "TotalBytesStoredFromOrigin"
        case totalBytesStoredFromParents = "TotalBytesStoredFromParents"
        case totalBytesStoredFromPeers = "TotalBytesStoredFromPeers"
        case version = "Version"
    }
}

struct AssetCacheSettingsResponse: Decodable, Sendable {
    let name: String
    let result: AssetCacheSettings
}

struct AssetCacheSettings: Decodable, Encodable, Sendable {
    let allowPersonalCaching: Bool
    let allowSharedCaching: Bool
    let allowTetheredCaching: Bool
    let cacheLimit: Int64
    let dataPath: String
    let localSubnetsOnly: Bool

    enum CodingKeys: String, CodingKey {
        case allowPersonalCaching = "AllowPersonalCaching"
        case allowSharedCaching = "AllowSharedCaching"
        case allowTetheredCaching = "AllowTetheredCaching"
        case cacheLimit = "CacheLimit"
        case dataPath = "DataPath"
        case localSubnetsOnly = "LocalSubnetsOnly"
    }
}

enum AssetCacheServiceError: Error, CustomStringConvertible {
    case commandFailed(String, Int32, String)
    case decodingFailed(String, Error)

    var description: String {
        switch self {
        case let .commandFailed(cmd, code, stderr):
            return "Command '\(cmd)' failed (exit \(code)): \(stderr)"
        case let .decodingFailed(cmd, err):
            return "Failed to decode output of '\(cmd)': \(err)"
        }
    }
}

enum AssetCacheService {
    static func fetchStatus() throws -> AssetCacheStatus {
        let data = try runUtil(arguments: ["status", "--json"])
        do {
            let response = try JSONDecoder().decode(AssetCacheStatusResponse.self, from: data)
            return response.result
        } catch {
            throw AssetCacheServiceError.decodingFailed("AssetCacheManagerUtil status --json", error)
        }
    }

    static func fetchSettings() throws -> AssetCacheSettings {
        let data = try runUtil(arguments: ["settings", "--json"])
        do {
            let response = try JSONDecoder().decode(AssetCacheSettingsResponse.self, from: data)
            return response.result
        } catch {
            throw AssetCacheServiceError.decodingFailed("AssetCacheManagerUtil settings --json", error)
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
