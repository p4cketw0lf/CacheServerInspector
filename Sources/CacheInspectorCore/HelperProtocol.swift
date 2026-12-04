import Foundation

public enum HelperConstants {
    public static let appBundleID = "com.cacheserverinspector.app"
    public static let machServiceName = "com.cacheserverinspector.helper"
    public static let daemonPlistName = "com.cacheserverinspector.helper.plist"
}

@objc(CacheInspectorHelperProtocol)
public protocol CacheInspectorHelperProtocol {
    func ping(reply: @escaping @Sendable (String) -> Void)
    func fetchInventory(
        dataPath: String,
        serviceActive: Bool,
        reply: @escaping @Sendable (Data?, String?) -> Void
    )
}
