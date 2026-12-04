import Foundation

public enum AssetCategory: String, Encodable, Decodable, Sendable, CaseIterable, Identifiable {
    case appStore = "App Store"
    case osUpdates = "OS Updates & Installers"
    case systemAssets = "System Assets"
    case mediaAerials = "Aerials & Media"
    case icloudOther = "iCloud & Other"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .appStore: return "app.badge.checkmark"
        case .osUpdates: return "gear.badge.checkmark"
        case .systemAssets: return "cpu"
        case .mediaAerials: return "film"
        case .icloudOther: return "icloud"
        }
    }
}

public enum AssetReadiness: String, Encodable, Decodable, Sendable {
    case ready = "Ready"
    case partial = "Partial"
    case missing = "Missing"
    case serviceInactive = "Service Inactive"
}

public struct CachedAsset: Identifiable, Codable, Sendable, Hashable {
    public var id: String { guid }
    public let guid: String
    public var displayName: String
    public var subtitle: String?
    public let category: AssetCategory
    public let format: PayloadFormat
    public let expectedBytes: Int64
    public let onDiskLogicalBytes: Int64
    public let onDiskAllocatedBytes: Int64
    public let readiness: AssetReadiness
    public let uri: String
    public let diskPath: String
    public var bundleID: String?
    public var version: String?
    public var buildNumber: String?
    public var developerName: String?
    public var iconURL: URL?
    public let creationDate: Date?
    public let lastAccessed: Date?
}

public enum AssetClassifier {
    public static func classify(
        uri: String,
        archive: ArchiveMetadata
    ) -> (category: AssetCategory, displayName: String, subtitle: String?) {
        let lowerURI = uri.lowercased()
        let filename = (uri as NSString).lastPathComponent

        // 1. App Store (.ipa or /itunes-assets/Purple*)
        if lowerURI.contains("/itunes-assets/purple") || lowerURI.hasSuffix(".ipa") {
            let name: String
            if let appName = archive.appName {
                name = appName
            } else if filename.hasPrefix("mzpse.") {
                name = "App Store App (Encrypted Patch)"
            } else {
                name = "App Store App (Encrypted)"
            }
            var parts: [String] = []
            if let bid = archive.bundleID { parts.append(bid) }
            if let ver = archive.version { parts.append("v\(ver)") }
            if filename.contains(".thinned.") { parts.append("Thinned iOS") }
            return (.appStore, name, parts.isEmpty ? nil : parts.joined(separator: " • "))
        }

        // 2. Aerials & Media
        if lowerURI.contains("/itunes-assets/aerials") || lowerURI.hasSuffix(".mov") || lowerURI.hasSuffix(".mp4") {
            return (.mediaAerials, humanizeAerialFilename(filename), filename)
        }

        // 3. OS Updates & Installers
        if lowerURI.hasSuffix(".ipsw")
            || lowerURI.contains("installassistant.pkg")
            || lowerURI.contains("softwareupdate")
            || lowerURI.contains("macosbrain")
            || lowerURI.contains("mobilesoftwareupdate") {
            let name: String
            if let appName = archive.appName {
                name = appName
            } else if lowerURI.contains("softwareupdatedocumentation") {
                name = "Software Update Release Notes"
            } else if lowerURI.hasSuffix(".ipsw") {
                name = "OS Restore Image (.ipsw)"
            } else {
                name = filename
            }
            var parts: [String] = []
            if let ver = archive.version { parts.append(ver) }
            if let build = archive.buildNumber { parts.append("(\(build))") }
            if !archive.deviceModels.isEmpty {
                parts.append(archive.deviceModels.prefix(2).joined(separator: ", "))
            }
            return (.osUpdates, name, parts.isEmpty ? nil : parts.joined(separator: " "))
        }

        // 4. System Assets (MobileAsset / patches)
        if let mobileAssetName = extractMobileAssetType(from: uri) {
            let readable = humanizeMobileAssetType(mobileAssetName)
            let kind = lowerURI.contains("/patches/") ? "Patch" : "MobileAsset"
            return (.systemAssets, readable, "\(kind) • \(mobileAssetName)")
        }

        if lowerURI.contains("/mobileassets/") || lowerURI.contains("/patches/") {
            return (.systemAssets, filename, nil)
        }

        // 5. Fallback
        let fallbackName = archive.appName ?? (filename.isEmpty ? uri : filename)
        return (.icloudOther, fallbackName, nil)
    }

    private static func extractMobileAssetType(from uri: String) -> String? {
        for component in uri.split(separator: "/") {
            if component.hasPrefix("com_apple_MobileAsset_") {
                return String(component.dropFirst("com_apple_MobileAsset_".count))
            }
        }
        return nil
    }

    private static func humanizeMobileAssetType(_ raw: String) -> String {
        let known: [String: String] = [
            "WalletMobileAssets": "Wallet Assets",
            "LinguisticDataAuto": "Linguistic Data (Auto)",
            "LinguisticData": "Linguistic Data",
            "VoiceServices_CustomVoice": "Siri / Custom Voice",
            "VoiceServices_GryphonVoice": "Siri Voice (Gryphon)",
            "TTSAXResourceModelAssets": "Accessibility TTS Voice",
            "NanoRegistryPairingCompatibility": "Apple Watch Pairing Data",
            "CoreSuggestions": "Siri Suggestions Data",
            "CoreSuggestionsModels": "Siri Suggestions Models",
            "Font7": "System Fonts",
            "DictionaryServices_dictionaryOSX": "System Dictionary",
            "DesktopPicture": "macOS Wallpaper",
            "UAF_FM_GenerativeModels": "Apple Intelligence Models",
            "MacSoftwareUpdate": "macOS Software Update",
            "SoftwareUpdate": "iOS/iPadOS Software Update",
            "VideoAppsMusicAssets3": "Video Apps Music Assets",
            "SecureElementServiceAssets": "Secure Element Assets",
            "phoneNumberResolver": "Phone Number Resolver",
            "HomeKitDevices": "HomeKit Device Metadata",
            "PSUSConfigAutoAssetSetTarget": "Pre-Software Update Config"
        ]
        if let mapped = known[raw] {
            return mapped
        }
        return raw
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
    }

    private static func humanizeAerialFilename(_ filename: String) -> String {
        var tags: [String] = []
        if filename.contains("4K") { tags.append("4K") }
        else if filename.contains("2K") { tags.append("2K") }
        if filename.contains("HDR") { tags.append("HDR") }
        else if filename.contains("SDR") { tags.append("SDR") }
        if filename.contains("HEVC") { tags.append("HEVC") }
        let suffix = tags.isEmpty ? "" : " (\(tags.joined(separator: " ")))"
        return "Aerial Screensaver\(suffix)"
    }
}
