import Foundation

enum Platform {
    case bilibili
    case douyin
    case xiaohongshu
    case kuaishou
    case weibo
    case twitter
    case tiktok
    case youtube
    case directMedia
    case web

    var displayName: String {
        switch self {
        case .bilibili: return "B站"
        case .douyin: return "抖音"
        case .xiaohongshu: return "小红书"
        case .kuaishou: return "快手"
        case .weibo: return "微博"
        case .twitter: return "X"
        case .tiktok: return "TikTok"
        case .youtube: return "YouTube"
        case .directMedia: return "直链"
        case .web: return "网页"
        }
    }
}

enum LinkError: LocalizedError {
    case empty
    case notALink

    var errorDescription: String? {
        switch self {
        case .empty:
            return "先粘贴一个视频链接吧"
        case .notALink:
            return "没找到链接，检查一下是不是复制全了"
        }
    }
}

enum LinkParser {
    private static let mediaExtensions: Set<String> = [
        "mp4", "mov", "m4v", "webm", "mkv", "m3u8", "ts", "flv", "avi"
    ]

    /// Pull the first usable URL out of arbitrary text (share messages
    /// usually wrap the link in a sentence).
    static func extractURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }

        // Whole input is already a URL. (iOS 17+ URL(string:) happily
        // encodes spaces/Chinese, so guard against share text here.)
        if !trimmed.contains(where: { $0.isWhitespace }),
           trimmed.allSatisfy({ $0.isASCII }),
           let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return url
        }

        // Search inside the text.
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            let matches = detector.matches(in: trimmed, options: [], range: range)
            for match in matches {
                if let url = match.url,
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    return clean(url)
                }
            }
        }

        // Scheme-less domain like "b23.tv/xxxx" or "www.bilibili.com/video/BV...".
        let domainPattern = #"(?i)\b((?:[a-z0-9-]+\.)+(?:com|cn|tv|net|org|io|me|cc|xyz|top|site|online|link|live|video|app)(?:/[^\s]*)?)"#
        if let regex = try? NSRegularExpression(pattern: domainPattern),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let range = Range(match.range(at: 1), in: trimmed) {
            let candidate = "https://" + String(trimmed[range])
            if let url = URL(string: candidate) {
                return clean(url)
            }
        }
        return nil
    }

    /// Strip trailing punctuation that share text often glues to the link.
    private static func clean(_ url: URL) -> URL {
        var s = url.absoluteString
        let trailing = CharacterSet(charactersIn: "）】》」』。，、；：！？…·)]}>.,;:!?\"'")
        while let last = s.unicodeScalars.last, trailing.contains(last) {
            s.removeLast()
        }
        return URL(string: s) ?? url
    }

    static func validate(_ text: String) throws -> URL {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LinkError.empty
        }
        guard let url = extractURL(from: text) else {
            throw LinkError.notALink
        }
        return url
    }

    static func isDirectMedia(_ url: URL) -> Bool {
        mediaExtensions.contains(url.pathExtension.lowercased())
    }

    static func platform(for url: URL) -> Platform {
        if isDirectMedia(url) { return .directMedia }
        let host = (url.host ?? "").lowercased()
        if host == "b23.tv" || host.hasSuffix("bilibili.com") || host.hasSuffix("bilibili.tv") {
            return .bilibili
        }
        if host.hasSuffix("douyin.com") || host.hasSuffix("iesdouyin.com") {
            return .douyin
        }
        if host.contains("xiaohongshu.com") || host.contains("xhslink") || host.contains("rednote.com") {
            return .xiaohongshu
        }
        if host.contains("kuaishou.com") || host.contains("gifshow.com") || host.contains("kwai.com") {
            return .kuaishou
        }
        if host.hasSuffix("weibo.com") || host.hasSuffix("weibo.cn") || host == "t.cn" {
            return .weibo
        }
        if host == "twitter.com" || host.hasSuffix(".twitter.com")
            || host == "x.com" || host.hasSuffix(".x.com") || host == "t.co" {
            return .twitter
        }
        if host.contains("tiktok.com") {
            return .tiktok
        }
        if host == "youtu.be" || host.hasSuffix("youtube.com") {
            return .youtube
        }
        return .web
    }
}
