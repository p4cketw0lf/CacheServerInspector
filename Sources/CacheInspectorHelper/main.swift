import CacheInspectorCore
import Foundation
import Security

final class HelperService: NSObject, CacheInspectorHelperProtocol, @unchecked Sendable {
    func ping(reply: @escaping @Sendable (String) -> Void) {
        reply("ok")
    }

    func fetchInventory(
        dataPath: String,
        serviceActive: Bool,
        reply: @escaping @Sendable (Data?, String?) -> Void
    ) {
        // Security check: only allow reading the active AssetCache DataPath reported by macOS
        guard let settings = try? AssetCacheService.fetchSettings() else {
            reply(nil, "Helper could not verify AssetCache DataPath from AssetCacheManagerUtil.")
            return
        }

        let canonicalRequested = URL(fileURLWithPath: dataPath).standardizedFileURL.path
        let canonicalConfigured = URL(fileURLWithPath: settings.dataPath).standardizedFileURL.path
        guard canonicalRequested == canonicalConfigured else {
            reply(nil, "Requested path does not match active AssetCache DataPath.")
            return
        }

        do {
            let assets = try AssetInventoryReader.loadInventory(
                dataPath: canonicalConfigured,
                serviceActive: serviceActive
            )
            let data = try JSONEncoder().encode(assets)
            reply(data, nil)
        } catch {
            reply(nil, error.localizedDescription)
        }
    }
}

final class HelperListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let exportedService = HelperService()
    private let ownTeamID: String? = HelperListenerDelegate.readOwnTeamID()

    func listener(
        _ listener: NSXPCListener,
        shouldAcceptNewConnection newConnection: NSXPCConnection
    ) -> Bool {
        guard isAuthorizedClient(pid: newConnection.processIdentifier) else {
            return false
        }

        newConnection.exportedInterface = NSXPCInterface(with: CacheInspectorHelperProtocol.self)
        newConnection.exportedObject = exportedService
        newConnection.resume()
        return true
    }

    private func isAuthorizedClient(pid: pid_t) -> Bool {
        var clientCode: SecCode?
        let attrs = [kSecGuestAttributePid: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &clientCode) == errSecSuccess,
              let code = clientCode else {
            return false
        }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess,
              let sCode = staticCode else {
            return false
        }

        var infoCF: CFDictionary?
        guard SecCodeCopySigningInformation(sCode, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any] else {
            return false
        }

        guard let clientID = info[kSecCodeInfoIdentifier as String] as? String,
              clientID == HelperConstants.appBundleID else {
            return false
        }

        if let ownTeamID {
            guard let clientTeamID = info[kSecCodeInfoTeamIdentifier as String] as? String,
                  clientTeamID == ownTeamID else {
                return false
            }
            let reqString = "anchor apple generic and identifier \"\(HelperConstants.appBundleID)\" and certificate leaf[subject.OU] = \"\(ownTeamID)\""
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(reqString as CFString, [], &requirement) == errSecSuccess,
                  let req = requirement else {
                return false
            }
            return SecCodeCheckValidity(code, [], req) == errSecSuccess
        }

        return true
    }

    private static func readOwnTeamID() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let code = selfCode else {
            return nil
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let sCode = staticCode else {
            return nil
        }
        var infoCF: CFDictionary?
        guard SecCodeCopySigningInformation(sCode, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any] else {
            return nil
        }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

let delegate = HelperListenerDelegate()
let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
listener.delegate = delegate
listener.resume()
RunLoop.current.run()
