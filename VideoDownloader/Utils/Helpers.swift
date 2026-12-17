import Foundation
import UIKit

enum Helpers {
    static func formatBytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "未知大小" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    static func formatSpeed(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 { return "" }
        return formatBytes(Int64(bytesPerSecond)) + "/s"
    }

    static func formatDuration(_ seconds: Int) -> String {
        if seconds <= 0 { return "" }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func freeDiskSpace() -> Int64? {
        let path = NSHomeDirectory()
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
              let free = attrs[.systemFreeSize] as? NSNumber else {
            return nil
        }
        return free.int64Value
    }

    /// Make a string safe to use as a file name.
    static func sanitizeFileName(_ name: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        var cleaned = name.components(separatedBy: illegal).joined(separator: " ")
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count > 60 {
            cleaned = String(cleaned.prefix(60))
        }
        if cleaned.isEmpty { cleaned = "视频" }
        return cleaned
    }

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Folder where downloaded files are kept (visible in the Files app
    /// only if file sharing is enabled; always reachable via share sheet).
    static var downloadsDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// If the clipboard currently holds text containing a link, return it.
    static func clipboardLinkText() -> String? {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return nil }
        if LinkParser.extractURL(from: text) != nil {
            return text
        }
        return nil
    }
}
