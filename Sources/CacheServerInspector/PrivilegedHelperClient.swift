import CacheInspectorCore
import Foundation
import ServiceManagement

enum PrivilegedHelperError: Error, LocalizedError {
    case notRegistered
    case requiresApproval
    case xpcError(String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .notRegistered:
            return "Privileged helper is not installed yet."
        case .requiresApproval:
            return "Privileged helper needs approval in System Settings → General → Login Items & Extensions."
        case let .xpcError(msg):
            return "Helper XPC error: \(msg)"
        case let .decodingError(msg):
            return "Failed to decode helper inventory: \(msg)"
        }
    }
}

private final class OnceContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private let connection: NSXPCConnection
    private let continuation: CheckedContinuation<[CachedAsset], Error>

    init(connection: NSXPCConnection, continuation: CheckedContinuation<[CachedAsset], Error>) {
        self.connection = connection
        self.continuation = continuation
    }

    func finish(_ result: Result<[CachedAsset], Error>) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        connection.invalidate()
        continuation.resume(with: result)
    }
}

enum PrivilegedHelperClient {
    static var service: SMAppService {
        SMAppService.daemon(plistName: HelperConstants.daemonPlistName)
    }

    static var status: SMAppService.Status {
        service.status
    }

    static func register() throws {
        try service.register()
    }

    static func unregister() async throws {
        try await service.unregister()
    }

    @MainActor
    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func fetchInventory(dataPath: String, serviceActive: Bool) async throws -> [CachedAsset] {
        let currentStatus = service.status
        switch currentStatus {
        case .requiresApproval:
            throw PrivilegedHelperError.requiresApproval
        case .notRegistered, .notFound:
            throw PrivilegedHelperError.notRegistered
        case .enabled:
            break
        @unknown default:
            break
        }

        return try await withCheckedThrowingContinuation { continuation in
            let connection = NSXPCConnection(
                machServiceName: HelperConstants.machServiceName,
                options: .privileged
            )
            connection.remoteObjectInterface = NSXPCInterface(with: CacheInspectorHelperProtocol.self)

            let box = OnceContinuationBox(connection: connection, continuation: continuation)

            connection.interruptionHandler = {
                box.finish(.failure(PrivilegedHelperError.xpcError("Connection interrupted.")))
            }
            connection.invalidationHandler = {
                box.finish(.failure(PrivilegedHelperError.xpcError("Connection invalidated.")))
            }

            connection.resume()

            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                box.finish(.failure(PrivilegedHelperError.xpcError(error.localizedDescription)))
            }) as? CacheInspectorHelperProtocol else {
                box.finish(.failure(PrivilegedHelperError.xpcError("Could not obtain helper XPC proxy.")))
                return
            }

            proxy.fetchInventory(dataPath: dataPath, serviceActive: serviceActive) { data, errorMessage in
                if let errorMessage {
                    box.finish(.failure(PrivilegedHelperError.xpcError(errorMessage)))
                    return
                }
                guard let data else {
                    box.finish(.failure(PrivilegedHelperError.xpcError("Empty response from helper.")))
                    return
                }
                do {
                    let assets = try JSONDecoder().decode([CachedAsset].self, from: data)
                    box.finish(.success(assets))
                } catch {
                    box.finish(.failure(PrivilegedHelperError.decodingError(error.localizedDescription)))
                }
            }
        }
    }
}
