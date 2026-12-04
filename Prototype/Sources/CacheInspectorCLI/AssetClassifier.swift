import Foundation

enum AssetCategory: String, Encodable, Sendable, CaseIterable {
    case appStore = "App Store"
    case osUpdates = "OS Updates & Installers"
    case systemAssets = "System Assets"
    case mediaAerials = "Aerials & Media"
    case icloudOther = "iCloud & Other"
}

enum AssetReadiness: String, Encodable, Sendable {
    case ready = "Ready"
    case partial = "Partial"
    case missing = "Missing"
    case serviceInactive = "Service Inactive"
}

struct ClassifiedAsset: Encodable, Sendable {
    let guid: String
    let displayName: String
    let detail: String?
    let category: AssetCategory
    let format: PayloadFormat
    let expectedBytes: Int64
    let onDiskLogicalBytes: Int64
    let onDiskAllocatedBytes: Int64
    let readiness: AssetReadiness
    let uri: String
    let bundleID: String?
    let version: String?
    let buildNumber: String?
    let creationDate: Date?
    let lastAccessed: Date?
}

enum AssetClassifier {
    static func classify(
        uri: String,
        archive: ArchiveMetadata
    ) -> (category: AssetCategory, displayName: String, detail: String?) {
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
            var detailParts: [String] = []
            if let bid = archive.bundleID { detailParts.append(bid) }
            if let ver = archive.version { detailParts.append("v\(ver)") }
            if filename.contains(".thinned.") { detailParts.append("Thinned iOS") }
            return (.appStore, name, detailParts.isEmpty ? nil : detailParts.joined(separator: " • "))
        }

        // 2. Aerials & Media (.mov / /itunes-assets/Aerials*)
        if lowerURI.contains("/itunes-assets/aerials") || lowerURI.hasSuffix(".mov") || lowerURI.hasSuffix(".mp4") {
            let cleanName = humanizeAerialFilename(filename)
            return (.mediaAerials, cleanName, filename)
        }

        // 3. OS Updates & Installers
        if lowerURI.hasSuffix(".ipsw")
            || lowerURI.contains("installassistant.pkg")
            || lowerURI.contains("softwareupdate")
            || lowerURI.contains("macosbrain")
            || lowerURI.contains("mobilesoftwareupdate") {
            let name = archive.appName ?? (lowerURI.hasSuffix(".ipsw") ? "OS Restore Image (.ipsw)" : filename)
            var detailParts: [String] = []
            if let ver = archive.version { detailParts.append(ver) }
            if let build = archive.buildNumber { detailParts.append("(\(build))") }
            if !archive.deviceModels.isEmpty {
                detailParts.append(archive.deviceModels.prefix(2).joined(separator: ", "))
            }
            return (.osUpdates, name, detailParts.isEmpty ? nil : detailParts.joined(separator: " "))
        }

        // 4. System Assets (MobileAsset / patches)
        if let mobileAssetName = extractMobileAssetType(from: uri) {
            let readable = humanizeMobileAssetType(mobileAssetName)
            let kind = lowerURI.contains("/patches/") ? "Patch" : "Asset"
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
            "SoftwareUpdate": "iOS/iPadOS Software Update"
        ]
        if let mapped = known[raw] {
            return mapped
        }
        // Convert CamelCase / underscores to spaced words
        let spaced = raw
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return spaced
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
