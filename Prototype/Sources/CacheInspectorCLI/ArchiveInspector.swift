import Compression
import Foundation

enum PayloadFormat: String, Encodable, Sendable {
    case zip = "ZIP"
    case partiallyEncryptedIPA = "IPA (FairPlay ZIP)"
    case xar = "XAR (.pkg)"
    case aea = "AEA1"
    case quickTime = "QuickTime/MP4"
    case encryptedOrOpaque = "Encrypted/Opaque"
    case missing = "Missing"
}

struct ArchiveMetadata: Encodable, Sendable {
    var format: PayloadFormat
    var appName: String?
    var bundleID: String?
    var version: String?
    var buildNumber: String?
    var deviceModels: [String] = []
    var entryCount: Int?
}

enum ArchiveInspector {
    /// Inspects a cached payload file directly from disk without decompressing the archive.
    static func inspect(filePath: String) -> ArchiveMetadata {
        guard let handle = FileHandle(forReadingAtPath: filePath) else {
            return ArchiveMetadata(format: .missing)
        }
        defer { try? handle.close() }

        let fileSize: UInt64
        do {
            fileSize = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
        } catch {
            return ArchiveMetadata(format: .missing)
        }

        let header = (try? handle.read(upToCount: 32)) ?? Data()
        guard header.count >= 4 else {
            return ArchiveMetadata(format: .encryptedOrOpaque)
        }

        // Check magic bytes at start of file
        let magic4 = Array(header.prefix(4))
        if magic4 == [0x50, 0x4B, 0x03, 0x04] || magic4 == [0x50, 0x4B, 0x05, 0x06] {
            return inspectZIP(handle: handle, fileSize: fileSize, isPartiallyEncrypted: false)
        }
        if magic4 == [0x78, 0x61, 0x72, 0x21] { // "xar!"
            return inspectXAR(handle: handle, header: header)
        }
        if magic4 == [0x41, 0x45, 0x41, 0x31] { // "AEA1"
            return ArchiveMetadata(format: .aea)
        }
        if header.count >= 8 && Array(header[4..<8]) == [0x66, 0x74, 0x79, 0x70] { // "ftyp"
            return ArchiveMetadata(format: .quickTime)
        }

        // Modern FairPlay-encrypted .ipa files do NOT start with PK\x03\x04,
        // yet still have a readable ZIP EOCD + partially plaintext Central Directory at the end.
        if let zipMeta = tryInspectTailZIP(handle: handle, fileSize: fileSize) {
            return zipMeta
        }

        return ArchiveMetadata(format: .encryptedOrOpaque)
    }

    // MARK: - ZIP / FairPlay IPA Central Directory Inspection

    private static func tryInspectTailZIP(handle: FileHandle, fileSize: UInt64) -> ArchiveMetadata? {
        guard fileSize >= 22 else { return nil }
        let meta = inspectZIP(handle: handle, fileSize: fileSize, isPartiallyEncrypted: true)
        if meta.entryCount != nil {
            return meta
        }
        return nil
    }

    private static func inspectZIP(
        handle: FileHandle,
        fileSize: UInt64,
        isPartiallyEncrypted: Bool
    ) -> ArchiveMetadata {
        let format: PayloadFormat = isPartiallyEncrypted ? .partiallyEncryptedIPA : .zip
        var meta = ArchiveMetadata(format: format)

        guard fileSize >= 22 else { return meta }
        let tailWindow = min(fileSize, 65_557)
        let tailStart = fileSize - tailWindow
        do {
            try handle.seek(toOffset: tailStart)
        } catch {
            return meta
        }
        guard let tail = try? handle.read(upToCount: Int(tailWindow)), tail.count >= 22 else {
            return meta
        }

        // Find EOCD signature PK\x05\x06 scanning backwards
        let eocdSig: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        guard let eocdOffset = lastIndexOf(eocdSig, in: tail), eocdOffset + 22 <= tail.count else {
            return meta
        }

        let entriesTotal = Int(readUInt16LE(tail, at: eocdOffset + 10))
        let cdSize = UInt64(readUInt32LE(tail, at: eocdOffset + 12))
        let cdOffset = UInt64(readUInt32LE(tail, at: eocdOffset + 16))

        guard cdSize > 0, cdSize <= 50_000_000, cdOffset + cdSize <= fileSize else {
            return meta
        }

        meta.entryCount = entriesTotal

        do {
            try handle.seek(toOffset: cdOffset)
        } catch {
            return meta
        }
        guard let cd = try? handle.read(upToCount: Int(cdSize)), !cd.isEmpty else {
            return meta
        }

        struct TargetEntry {
            let name: String
            let compMethod: UInt16
            let compSize: UInt32
            let uncompSize: UInt32
            let localHeaderOffset: UInt32
        }

        var plistTargets: [TargetEntry] = []

        // Scan resiliently for PK\x01\x02 central directory headers so encrypted chunks don't halt parsing
        let cdBytes = [UInt8](cd)
        var i = 0
        let limit = cdBytes.count - 46
        while i <= limit {
            if cdBytes[i] == 0x50 && cdBytes[i + 1] == 0x4B && cdBytes[i + 2] == 0x01 && cdBytes[i + 3] == 0x02 {
                let compMethod = readUInt16LE(cdBytes, at: i + 10)
                let compSize = readUInt32LE(cdBytes, at: i + 20)
                let uncompSize = readUInt32LE(cdBytes, at: i + 24)
                let nameLen = Int(readUInt16LE(cdBytes, at: i + 28))
                let extraLen = Int(readUInt16LE(cdBytes, at: i + 30))
                let commentLen = Int(readUInt16LE(cdBytes, at: i + 32))
                let localHeaderOffset = readUInt32LE(cdBytes, at: i + 42)

                if nameLen > 0 && nameLen < 512 && i + 46 + nameLen <= cdBytes.count {
                    let nameSlice = cdBytes[(i + 46)..<(i + 46 + nameLen)]
                    if let name = String(bytes: nameSlice, encoding: .utf8),
                       name.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 }) {
                        // 1) App name from Payload/<AppName>.app/...
                        if meta.appName == nil, name.hasPrefix("Payload/") {
                            let rest = name.dropFirst("Payload/".count)
                            if let dotAppRange = rest.range(of: ".app/") ?? (rest.hasSuffix(".app") ? rest.range(of: ".app") : nil) {
                                let candidate = String(rest[..<dotAppRange.lowerBound])
                                if !candidate.isEmpty && !candidate.contains("/") {
                                    meta.appName = candidate
                                }
                            }
                        }

                        // 2) Bundle ID from com.apple.installmetadata.<bundleID>.bundle/...
                        if meta.bundleID == nil, name.hasPrefix("com.apple.installmetadata.") {
                            let rest = name.dropFirst("com.apple.installmetadata.".count)
                            if let bundleRange = rest.range(of: ".bundle/") {
                                let candidate = String(rest[..<bundleRange.lowerBound])
                                if !candidate.isEmpty && !candidate.contains("/") {
                                    meta.bundleID = candidate
                                }
                            }
                        }

                        // 3) Candidate plist files for deeper metadata (only on unencrypted ZIPs)
                        if !isPartiallyEncrypted && compSize > 0 && compSize < 5_000_000 {
                            let isTopInfoPlist = name.hasPrefix("Payload/") && name.hasSuffix(".app/Info.plist") && name.split(separator: "/").count == 3
                            let isITunesMeta = name == "iTunesMetadata.plist"
                            let isBuildManifest = name == "BuildManifest.plist" || name.hasSuffix("/BuildManifest.plist")
                            let isAssetInfoPlist = name == "Info.plist"
                            if isTopInfoPlist || isITunesMeta || isBuildManifest || isAssetInfoPlist {
                                plistTargets.append(TargetEntry(
                                    name: name,
                                    compMethod: compMethod,
                                    compSize: compSize,
                                    uncompSize: uncompSize,
                                    localHeaderOffset: localHeaderOffset
                                ))
                            }
                        }
                    }

                    let step = 46 + nameLen + extraLen + commentLen
                    if step > 0 && i + step <= cdBytes.count {
                        i += step
                        continue
                    }
                }
            }
            i += 1
        }

        // Attempt to read targeted plists on unencrypted ZIPs
        for target in plistTargets {
            if let data = extractSingleZIPEntry(
                handle: handle,
                localHeaderOffset: UInt64(target.localHeaderOffset),
                compMethod: target.compMethod,
                compSize: Int(target.compSize),
                uncompSize: Int(target.uncompSize)
            ),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                if let displayName = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
                    ?? (plist["itemName"] as? String), !displayName.isEmpty {
                    meta.appName = displayName
                }
                if let bid = (plist["CFBundleIdentifier"] as? String)
                    ?? (plist["softwareVersionBundleId"] as? String), !bid.isEmpty {
                    meta.bundleID = bid
                }
                if let ver = (plist["CFBundleShortVersionString"] as? String)
                    ?? (plist["ProductVersion"] as? String), !ver.isEmpty {
                    meta.version = ver
                }
                if let build = (plist["ProductBuildVersion"] as? String)
                    ?? (plist["CFBundleVersion"] as? String), !build.isEmpty {
                    meta.buildNumber = build
                }
                if let devices = plist["SupportedProductTypes"] as? [String], !devices.isEmpty {
                    meta.deviceModels = devices
                }
            }
        }

        return meta
    }

    private static func extractSingleZIPEntry(
        handle: FileHandle,
        localHeaderOffset: UInt64,
        compMethod: UInt16,
        compSize: Int,
        uncompSize: Int
    ) -> Data? {
        do {
            try handle.seek(toOffset: localHeaderOffset)
            guard let localHdr = try handle.read(upToCount: 30), localHdr.count == 30 else { return nil }
            let hdrBytes = [UInt8](localHdr)
            guard hdrBytes[0] == 0x50, hdrBytes[1] == 0x4B, hdrBytes[2] == 0x03, hdrBytes[3] == 0x04 else {
                return nil
            }
            let nameLen = UInt64(readUInt16LE(hdrBytes, at: 26))
            let extraLen = UInt64(readUInt16LE(hdrBytes, at: 28))
            try handle.seek(toOffset: localHeaderOffset + 30 + nameLen + extraLen)
            guard let payload = try handle.read(upToCount: compSize), payload.count == compSize else {
                return nil
            }

            switch compMethod {
            case 0: // Stored
                return payload
            case 8: // Deflate
                return decompress(payload, algorithm: COMPRESSION_ZLIB, expectedSize: max(uncompSize, compSize * 4))
            case 99: // Apple LZFSE in ZIP
                return decompress(payload, algorithm: COMPRESSION_LZFSE, expectedSize: max(uncompSize, compSize * 4))
            default:
                return nil
            }
        } catch {
            return nil
        }
    }

    // MARK: - XAR (.pkg) Header Inspection

    private static func inspectXAR(handle: FileHandle, header: Data) -> ArchiveMetadata {
        var meta = ArchiveMetadata(format: .xar)
        guard header.count >= 28 else { return meta }
        let bytes = [UInt8](header)
        let headerSize = UInt64(readUInt16BE(bytes, at: 4))
        let tocCompLen = readUInt64BE(bytes, at: 8)
        let tocUncompLen = readUInt64BE(bytes, at: 16)
        guard tocCompLen > 0, tocCompLen < 5_000_000, tocUncompLen > 0, tocUncompLen < 20_000_000 else {
            return meta
        }

        do {
            try handle.seek(toOffset: headerSize)
            guard let compTOC = try handle.read(upToCount: Int(tocCompLen)), compTOC.count == Int(tocCompLen) else {
                return meta
            }
            // XAR TOC is zlib-wrapped (2-byte zlib header); strip first 2 bytes for raw deflate in Compression
            let deflateSlice = compTOC.count > 2 ? compTOC.dropFirst(2) : compTOC
            guard let tocData = decompress(Data(deflateSlice), algorithm: COMPRESSION_ZLIB, expectedSize: Int(tocUncompLen) + 1024),
                  let xml = String(data: tocData, encoding: .utf8) else {
                return meta
            }
            // Look for <name>*.pkg</name> or <title>...</title> in TOC XML
            if let title = firstRegexCapture(pattern: "<name>([^<]+\\.pkg)</name>", in: xml) {
                meta.appName = title
            }
        } catch {
            return meta
        }
        return meta
    }

    // MARK: - Helpers

    private static func decompress(_ data: Data, algorithm: compression_algorithm, expectedSize: Int) -> Data? {
        let bufferSize = max(expectedSize, 4096)
        var dst = Data(count: bufferSize)
        let decodedSize = dst.withUnsafeMutableBytes { dstPtr in
            data.withUnsafeBytes { srcPtr in
                guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(dstBase, bufferSize, srcBase, data.count, nil, algorithm)
            }
        }
        guard decodedSize > 0 else { return nil }
        dst.count = decodedSize
        return dst
    }

    private static func lastIndexOf(_ needle: [UInt8], in haystack: Data) -> Int? {
        let bytes = [UInt8](haystack)
        guard bytes.count >= needle.count else { return nil }
        for idx in stride(from: bytes.count - needle.count, through: 0, by: -1) {
            if bytes[idx] == needle[0] && bytes[idx + 1] == needle[1] &&
                bytes[idx + 2] == needle[2] && bytes[idx + 3] == needle[3] {
                return idx
            }
        }
        return nil
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func readUInt16BE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func readUInt64BE(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        var result: UInt64 = 0
        for i in 0..<8 {
            result = (result << 8) | UInt64(bytes[offset + i])
        }
        return result
    }

    private static func firstRegexCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}
