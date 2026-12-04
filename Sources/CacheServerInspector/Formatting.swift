import Foundation

enum Formatters {
    static func bytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        return formatter.string(fromByteCount: value)
    }

    static func compactBytes(_ value: Double) -> String {
        bytes(Int64(max(0, value)))
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.1f%%", fraction * 100.0)
    }

    static func integer(_ value: Int64) -> String {
        value.formatted(.number)
    }
}
