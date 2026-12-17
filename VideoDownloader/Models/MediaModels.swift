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

    init(title: String, sourceName: String, pageURLString: String,
         downloadURLString: String, segmentURLStrings: [String] = [],
         audioURLString: String? = nil, qualityLabel: String,
         fileExtension: String, isHLS: Bool,
         headers: [String: String] = [:], totalBytes: Int64 = 0) {
        self.title = title
        self.sourceName = sourceName
        self.pageURLString = pageURLString
        self.downloadURLString = downloadURLString
        self.segmentURLStrings = segmentURLStrings
        self.audioURLString = audioURLString
        self.qualityLabel = qualityLabel
        self.fileExtension = fileExtension
        self.isHLS = isHLS
        self.headers = headers
        self.totalBytes = totalBytes
    }

    enum CodingKeys: String, CodingKey {
        case id, title, sourceName, pageURLString, downloadURLString
        case segmentURLStrings, audioURLString, qualityLabel, fileExtension
        case isHLS, headers, totalBytes, downloadedBytes, speedBytesPerSecond
        case state, localFileName, saveSubfolder, savedToPhotos, errorMessage
        case hlsSegmentIndex, hlsSegmentCount, createdAt, finishedAt
    }

    /// Tolerant decoding: missing fields (older app versions) fall back
    /// to defaults instead of wiping the whole task list.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "未命名"
        sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName) ?? ""
        pageURLString = try c.decodeIfPresent(String.self, forKey: .pageURLString) ?? ""
        downloadURLString = try c.decodeIfPresent(String.self, forKey: .downloadURLString) ?? ""
        segmentURLStrings = try c.decodeIfPresent([String].self, forKey: .segmentURLStrings) ?? []
        audioURLString = try c.decodeIfPresent(String.self, forKey: .audioURLString)
        qualityLabel = try c.decodeIfPresent(String.self, forKey: .qualityLabel) ?? ""
        fileExtension = try c.decodeIfPresent(String.self, forKey: .fileExtension) ?? "mp4"
        isHLS = try c.decodeIfPresent(Bool.self, forKey: .isHLS) ?? false
        headers = try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        totalBytes = try c.decodeIfPresent(Int64.self, forKey: .totalBytes) ?? 0
        downloadedBytes = try c.decodeIfPresent(Int64.self, forKey: .downloadedBytes) ?? 0
        speedBytesPerSecond = 0
        state = try c.decodeIfPresent(DownloadState.self, forKey: .state) ?? .paused
        localFileName = try c.decodeIfPresent(String.self, forKey: .localFileName)
        saveSubfolder = try c.decodeIfPresent(String.self, forKey: .saveSubfolder)
        savedToPhotos = try c.decodeIfPresent(Bool.self, forKey: .savedToPhotos) ?? false
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
        hlsSegmentIndex = try c.decodeIfPresent(Int.self, forKey: .hlsSegmentIndex) ?? 0
        hlsSegmentCount = try c.decodeIfPresent(Int.self, forKey: .hlsSegmentCount) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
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

    init(title: String, sourceName: String, pageURLString: String,
         coverURLString: String? = nil, kind: String? = nil) {
        self.title = title
        self.sourceName = sourceName
        self.pageURLString = pageURLString
        self.coverURLString = coverURLString
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case id, title, sourceName, pageURLString, coverURLString, date, kind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "未命名"
        sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName) ?? ""
        pageURLString = try c.decodeIfPresent(String.self, forKey: .pageURLString) ?? ""
        coverURLString = try c.decodeIfPresent(String.self, forKey: .coverURLString)
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
    }
}
