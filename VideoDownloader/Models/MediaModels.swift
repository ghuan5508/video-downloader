import Foundation

/// One downloadable rendition (a quality option) of a video.
struct VideoFormat: Identifiable, Hashable {
    let qualityLabel: String
    let url: URL
    /// When a video is split into multiple files (e.g. some Bilibili
    /// renditions), all segment URLs in order. Empty means single file.
    var segmentURLs: [URL] = []
    /// Separate audio track (e.g. YouTube HD) merged in after download.
    var audioURL: URL? = nil
    let sizeBytes: Int64?
    /// Extra HTTP headers required to fetch the file (Referer, UA...).
    let headers: [String: String]
    let isHLS: Bool
    let fileExtension: String

    var id: String { qualityLabel + "|" + url.absoluteString }
    var allURLs: [URL] { segmentURLs.isEmpty ? [url] : segmentURLs }
}

/// Result of parsing a page link.
struct VideoInfo: Identifiable {
    let id = UUID()
    let title: String
    let coverURL: URL?
    let durationSeconds: Int?
    let author: String?
    let sourceName: String
    let pageURL: URL
    let formats: [VideoFormat]
    /// Optional hint shown under the title (limits, multi-part, ...).
    var note: String? = nil
}

enum DownloadState: String, Codable {
    case waiting
    case downloading
    case paused
    case finished
    case failed
    case cancelled

    var label: String {
        switch self {
        case .waiting: return "等待中"
        case .downloading: return "下载中"
        case .paused: return "已暂停"
        case .finished: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}

/// A download task, persisted to disk so it survives app restarts.
struct DownloadItem: Identifiable, Codable {
    var id: UUID = UUID()
    var title: String
    var sourceName: String
    var pageURLString: String
    var downloadURLString: String
    var segmentURLStrings: [String] = []
    var audioURLString: String? = nil
    var qualityLabel: String
    var fileExtension: String
    var isHLS: Bool
    var headers: [String: String] = [:]
    var totalBytes: Int64 = 0
    var downloadedBytes: Int64 = 0
    var speedBytesPerSecond: Double = 0
    var state: DownloadState = .waiting
    var localFileName: String? = nil
    /// Dated subfolder under 网盘下载文件 for pan downloads.
    var saveSubfolder: String? = nil
    var savedToPhotos: Bool = false
    var errorMessage: String? = nil
    var hlsSegmentIndex: Int = 0
    var hlsSegmentCount: Int = 0
    var createdAt: Date = Date()
    var finishedAt: Date? = nil

    var progress: Double {
        if state == .finished { return 1 }
        if isHLS && hlsSegmentCount > 0 {
            return min(1, Double(hlsSegmentIndex) / Double(hlsSegmentCount))
        }
        if totalBytes > 0 {
            return min(1, Double(downloadedBytes) / Double(totalBytes))
        }
        return 0
    }

    var isActive: Bool {
        state == .downloading || state == .waiting
    }
}

/// One entry in the parse history.
struct HistoryEntry: Identifiable, Codable {
    var id: UUID = UUID()
    var title: String
    var sourceName: String
    var pageURLString: String
    var coverURLString: String? = nil
    var date: Date = Date()
    /// "video" or "pan"; nil (old records) counts as video.
    var kind: String? = nil
}
