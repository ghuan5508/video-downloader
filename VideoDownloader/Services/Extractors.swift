import Foundation

enum ExtractError: LocalizedError {
    case unsupportedYouTube
    case needsWebSniff(URL)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedYouTube:
            return "YouTube 暂时不支持：它的解析需要签名破解，手机上没有稳定方案。建议用电脑下载，或换其他平台的链接。"
        case .needsWebSniff:
            return "这个网站需要用网页嗅探打开"
        case .message(let text):
            return text
        }
    }
}

/// Small HTTP helper with friendly Chinese errors.
enum HTTP {
    static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func data(for url: URL, headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            return try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            throw ExtractError.message(friendly(error))
        }
    }

    /// Follow redirects and return the final URL (for short links).
    static func resolveRedirect(_ url: URL, headers: [String: String] = [:]) async throws -> URL {
        let (_, response) = try await data(for: url, headers: headers)
        return response.url ?? url
    }

    static func friendly(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost:
            return "网络断了，检查一下连接再重试"
        case .timedOut:
            return "请求超时，网络可能比较慢，再试一次"
        case .cannotFindHost, .dnsLookupFailed:
            return "打不开这个地址，链接可能失效了，或者需要开代理"
        case .cancelled:
            return "已取消"
        default:
            return "网络请求失败（\(error.code.rawValue)），稍后再试"
        }
    }

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Entry point: dispatch by platform.
enum Extractor {
    static func extract(url: URL) async throws -> VideoInfo {
        switch LinkParser.platform(for: url) {
        case .youtube:
            throw ExtractError.unsupportedYouTube
        case .directMedia:
            return try await DirectExtractor.extract(url: url)
        case .bilibili:
            return try await BilibiliExtractor.extract(url: url)
        case .douyin:
            return try await DouyinExtractor.extract(url: url)
        case .web:
            throw ExtractError.needsWebSniff(url)
        }
    }
}

/// Direct media file link (mp4 / m3u8 / ...).
enum DirectExtractor {
    static func extract(url: URL) async throws -> VideoInfo {
        let ext = url.pathExtension.lowercased()
        let isHLS = ext == "m3u8"
        var size: Int64? = nil
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue(HTTP.desktopUA, forHTTPHeaderField: "User-Agent")
        if let (_, response) = try? await URLSession.shared.data(for: request),
           response.expectedContentLength > 0 {
            size = response.expectedContentLength
        }
        let rawName = url.deletingPathExtension().lastPathComponent
        let title = rawName.isEmpty ? "视频直链" : (rawName.removingPercentEncoding ?? rawName)
        let format = VideoFormat(
            qualityLabel: isHLS ? "HLS 流媒体" : "原画 \(ext.uppercased())",
            url: url,
            sizeBytes: size,
            headers: ["User-Agent": HTTP.desktopUA],
            isHLS: isHLS,
            fileExtension: isHLS ? "ts" : ext
        )
        return VideoInfo(
            title: title,
            coverURL: nil,
            durationSeconds: nil,
            author: nil,
            sourceName: "直链",
            pageURL: url,
            formats: [format]
        )
    }
}

/// Bilibili via its public web APIs. Without login the platform caps
/// quality (usually 720P); that limit is surfaced in the UI note.
enum BilibiliExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.bilibili.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        let needsResolve = url.host == "b23.tv"
            || (!url.absoluteString.contains("BV") && !url.absoluteString.contains("/av"))
        if needsResolve {
            pageURL = try await HTTP.resolveRedirect(url, headers: headers)
        }
        let text = pageURL.absoluteString
        let query: String
        if let bv = firstMatch(#"BV[0-9A-Za-z]{10}"#, in: text) {
            query = "bvid=\(bv)"
        } else if let av = firstMatch(#"/av(\d+)"#, in: text, group: 1) {
            query = "aid=\(av)"
        } else {
            throw ExtractError.message("没认出这是哪个 B站视频，链接里应该有 BV 号，检查一下复制全了没")
        }

        let viewURL = URL(string: "https://api.bilibili.com/x/web-interface/view?\(query)")!
        let (viewData, _) = try await HTTP.data(for: viewURL, headers: headers)
        guard let viewJSON = HTTP.jsonObject(viewData),
              let code = viewJSON["code"] as? Int else {
            throw ExtractError.message("B站接口没返回数据，稍后再试")
        }
        if code != 0 {
            let msg = viewJSON["message"] as? String ?? ""
            throw ExtractError.message("B站返回错误：\(msg.isEmpty ? "视频可能不存在或已删除" : msg)")
        }
        guard let data = viewJSON["data"] as? [String: Any] else {
            throw ExtractError.message("B站接口数据异常，稍后再试")
        }

        let title = data["title"] as? String ?? "B站视频"
        let cover = (data["pic"] as? String).flatMap { URL(string: $0) }
        let duration = data["duration"] as? Int
        let author = (data["owner"] as? [String: Any])?["name"] as? String
        let pages = data["pages"] as? [[String: Any]] ?? []
        guard let cid = (pages.first?["cid"] as? Int) ?? (data["cid"] as? Int) else {
            throw ExtractError.message("没拿到视频分P信息，稍后再试")
        }
        let idQuery: String
        if let bvid = data["bvid"] as? String {
            idQuery = "bvid=\(bvid)"
        } else if let aid = data["aid"] as? Int {
            idQuery = "aid=\(aid)"
        } else {
            idQuery = query
        }

        let first = try await playURL(idQuery: idQuery, cid: cid, qn: 127)
        var formats: [VideoFormat] = []
        for (index, qn) in first.acceptQuality.enumerated() {
            let label = index < first.acceptDescription.count
                ? first.acceptDescription[index]
                : "清晰度 \(qn)"
            let result: PlayResult
            if qn == first.quality {
                result = first
            } else if let fetched = try? await playURL(idQuery: idQuery, cid: cid, qn: qn) {
                result = fetched
            } else {
                continue
            }
            guard let firstURL = result.durlURLs.first else { continue }
            formats.append(VideoFormat(
                qualityLabel: label,
                url: firstURL,
                segmentURLs: result.durlURLs.count > 1 ? result.durlURLs : [],
                sizeBytes: result.totalSize > 0 ? result.totalSize : nil,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        if formats.isEmpty {
            throw ExtractError.message("没拿到可下载的清晰度，这个视频可能需要登录或大会员")
        }

        var note: String? = nil
        if pages.count > 1 {
            note = "这是多P视频（共 \(pages.count) P），当前下载第 1 P"
        } else if (first.acceptQuality.max() ?? 0) <= 64 {
            note = "未登录状态下 B站只给到这个清晰度"
        }

        return VideoInfo(
            title: title,
            coverURL: cover,
            durationSeconds: duration,
            author: author,
            sourceName: "B站",
            pageURL: pageURL,
            formats: formats,
            note: note
        )
    }

    struct PlayResult {
        var quality: Int
        var acceptQuality: [Int]
        var acceptDescription: [String]
        var durlURLs: [URL]
        var totalSize: Int64
    }

    static func playURL(idQuery: String, cid: Int, qn: Int) async throws -> PlayResult {
        let urlString = "https://api.bilibili.com/x/player/playurl?\(idQuery)&cid=\(cid)&qn=\(qn)&fnval=1&fourk=1&platform=html5&high_quality=1"
        guard let url = URL(string: urlString) else {
            throw ExtractError.message("B站接口地址拼错了")
        }
        let (data, _) = try await HTTP.data(for: url, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let code = json["code"] as? Int, code == 0,
              let payload = json["data"] as? [String: Any] else {
            throw ExtractError.message("B站播放接口没返回数据，稍后再试")
        }
        let quality = payload["quality"] as? Int ?? qn
        let acceptQuality = payload["accept_quality"] as? [Int] ?? [quality]
        let acceptDescription = payload["accept_description"] as? [String] ?? []
        var urls: [URL] = []
        var total: Int64 = 0
        if let durl = payload["durl"] as? [[String: Any]] {
            for part in durl {
                if let s = part["url"] as? String, let u = URL(string: s) {
                    urls.append(u)
                }
                if let size = part["size"] as? NSNumber {
                    total += size.int64Value
                }
            }
        }
        return PlayResult(
            quality: quality,
            acceptQuality: acceptQuality,
            acceptDescription: acceptDescription,
            durlURLs: urls,
            totalSize: total
        )
    }

    static func firstMatch(_ pattern: String, in text: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              group < match.numberOfRanges,
              let range = Range(match.range(at: group), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

/// Douyin via the share page's embedded JSON. Fragile by nature:
/// when the platform risk-controls the request we say so plainly.
enum DouyinExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.douyin.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var videoID = extractID(from: url.absoluteString)
        if videoID == nil {
            let resolved = try await HTTP.resolveRedirect(url, headers: headers)
            videoID = extractID(from: resolved.absoluteString)
        }
        guard let id = videoID else {
            throw ExtractError.message("没认出抖音视频 ID，确认链接是从抖音分享出来的")
        }

        let page = URL(string: "https://www.douyin.com/video/\(id)")!
        let (data, _) = try await HTTP.data(for: page, headers: headers)
        guard let html = String(data: data, encoding: .utf8),
              let renderJSON = extractRenderData(from: html) else {
            throw ExtractError.message("抖音解析失败，可能被平台风控了。稍后再试，或者用网页嗅探打开这个链接")
        }

        let detail = findDict(in: renderJSON) { dict in
            dict["desc"] is String && dict["video"] is [String: Any]
        }
        let video = (detail?["video"] as? [String: Any])
            ?? findDict(in: renderJSON) { $0["play_addr"] != nil }
        guard let videoDict = video,
              let playString = firstURLString(in: videoDict["play_addr"]) else {
            throw ExtractError.message("没找到视频地址，可能被平台风控了，稍后再试")
        }

        let title = (detail?["desc"] as? String) ?? "抖音视频"
        let author = (detail?["author"] as? [String: Any])?["nickname"] as? String
        let durationMs = videoDict["duration"] as? Int
        let coverString = firstURLString(in: videoDict["cover"])
            ?? firstURLString(in: videoDict["origin_cover"])

        var formats: [VideoFormat] = []
        let noWatermark = playString.replacingOccurrences(of: "playwm", with: "play")
        if let u = URL(string: noWatermark) {
            formats.append(VideoFormat(
                qualityLabel: "原画 · 无水印",
                url: u,
                sizeBytes: nil,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        if noWatermark != playString, let u = URL(string: playString) {
            formats.append(VideoFormat(
                qualityLabel: "原画 · 带水印",
                url: u,
                sizeBytes: nil,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        if formats.isEmpty {
            throw ExtractError.message("没找到可下载的视频地址")
        }

        return VideoInfo(
            title: title.isEmpty ? "抖音视频" : title,
            coverURL: coverString.flatMap { URL(string: $0) },
            durationSeconds: durationMs.map { $0 / 1000 },
            author: author,
            sourceName: "抖音",
            pageURL: page,
            formats: formats
        )
    }

    static func extractID(from text: String) -> String? {
        for pattern in [#"/video/(\d{10,})"#, #"modal_id=(\d{10,})"#, #"item_ids=(\d{10,})"#] {
            if let id = BilibiliExtractor.firstMatch(pattern, in: text, group: 1) {
                return id
            }
        }
        return nil
    }

    /// The video page embeds its data as URL-encoded JSON in
    /// <script id="RENDER_DATA" type="application/json">...</script>.
    static func extractRenderData(from html: String) -> [String: Any]? {
        let pattern = #"<script id="RENDER_DATA"[^>]*>(.*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let encoded = String(html[range])
        let decoded = encoded.removingPercentEncoding ?? encoded
        guard let data = decoded.data(using: .utf8) else { return nil }
        return HTTP.jsonObject(data)
    }

    /// Depth-limited recursive search for a dictionary matching a predicate.
    static func findDict(in value: Any, depth: Int = 0, where predicate: ([String: Any]) -> Bool) -> [String: Any]? {
        if depth > 12 { return nil }
        if let dict = value as? [String: Any] {
            if predicate(dict) { return dict }
            for child in dict.values {
                if let found = findDict(in: child, depth: depth + 1, where: predicate) {
                    return found
                }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = findDict(in: child, depth: depth + 1, where: predicate) {
                    return found
                }
            }
        }
        return nil
    }

    /// Douyin media fields look like {"url_list": ["https://...", ...]}.
    static func firstURLString(in value: Any?) -> String? {
        guard let dict = value as? [String: Any],
              let list = dict["url_list"] as? [String] else {
            return nil
        }
        return list.first { !$0.isEmpty }
    }
}
