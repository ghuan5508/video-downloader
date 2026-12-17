import Foundation
import CryptoKit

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

    static func post(for url: URL, body: Data, contentType: String,
                     headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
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
            return try await YouTubeExtractor.extract(url: url)
        case .directMedia:
            return try await DirectExtractor.extract(url: url)
        case .bilibili:
            return try await BilibiliExtractor.extract(url: url)
        case .douyin:
            return try await DouyinExtractor.extract(url: url)
        case .xiaohongshu:
            return try await XiaohongshuExtractor.extract(url: url)
        case .kuaishou:
            return try await KuaishouExtractor.extract(url: url)
        case .weibo:
            return try await WeiboExtractor.extract(url: url)
        case .twitter:
            return try await TwitterExtractor.extract(url: url)
        case .tiktok:
            return try await TikTokExtractor.extract(url: url)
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

/// Bilibili via its WBI-signed web APIs. Unsigned API calls now get
/// risk-controlled (HTTP 412 / HTML error page), so every request is
/// signed and carries buvid cookies. Without login the platform caps
/// quality (usually 1080P via the html5 endpoint).
enum BilibiliExtractor {
    static var baseHeaders: [String: String] {
        ["Referer": "https://www.bilibili.com/", "User-Agent": HTTP.desktopUA]
    }

    /// Cached buvid cookie + WBI mixin key, refreshed hourly.
    private actor SessionCache {
        var cookie: String?
        var mixinKey: String?
        var fetchedAt: Date?

        func store(cookie: String, mixinKey: String) {
            self.cookie = cookie
            self.mixinKey = mixinKey
            self.fetchedAt = Date()
        }

        func invalidate() {
            cookie = nil
            mixinKey = nil
            fetchedAt = nil
        }

        func current() -> (cookie: String, mixinKey: String)? {
            guard let cookie, let mixinKey, let fetchedAt,
                  Date().timeIntervalSince(fetchedAt) < 3600 else {
                return nil
            }
            return (cookie, mixinKey)
        }
    }
    private static let cache = SessionCache()

    static func session() async throws -> (cookie: String, mixinKey: String) {
        if let cached = await cache.current() {
            return cached
        }
        let spiURL = URL(string: "https://api.bilibili.com/x/frontend/finger/spi")!
        let (spiData, _) = try await HTTP.data(for: spiURL, headers: baseHeaders)
        let spi = (HTTP.jsonObject(spiData)?["data"] as? [String: Any]) ?? [:]
        let buvid3 = spi["b_3"] as? String ?? ""
        let buvid4 = spi["b_4"] as? String ?? ""
        let cookie = "buvid3=\(buvid3); buvid4=\(buvid4)"

        var navHeaders = baseHeaders
        navHeaders["Cookie"] = cookie
        let navURL = URL(string: "https://api.bilibili.com/x/web-interface/nav")!
        let (navData, _) = try await HTTP.data(for: navURL, headers: navHeaders)
        guard let nav = HTTP.jsonObject(navData)?["data"] as? [String: Any],
              let wbi = nav["wbi_img"] as? [String: Any],
              let imgURL = wbi["img_url"] as? String,
              let subURL = wbi["sub_url"] as? String else {
            throw ExtractError.message("B站接口没返回数据，稍后再试")
        }
        let imgKey = keyFromURL(imgURL)
        let subKey = keyFromURL(subURL)
        let mixin = mixinKey(imgKey: imgKey, subKey: subKey)
        await cache.store(cookie: cookie, mixinKey: mixin)
        return (cookie, mixin)
    }

    static func keyFromURL(_ urlString: String) -> String {
        let file = urlString.split(separator: "/").last.map(String.init) ?? ""
        return file.split(separator: ".").first.map(String.init) ?? ""
    }

    static let mixinTable = [
        46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
        27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
        37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4,
        22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52
    ]

    static func mixinKey(imgKey: String, subKey: String) -> String {
        let raw = Array(imgKey + subKey)
        guard raw.count >= 64 else { return String(raw.prefix(32)) }
        return String(mixinTable.prefix(32).map { raw[$0] })
    }

    static func signedQuery(_ params: [String: String], mixinKey: String) -> String {
        var all = params
        all["wts"] = String(Int(Date().timeIntervalSince1970))
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~"))
        let query = all.sorted { $0.key < $1.key }.map { key, value in
            let cleaned = value.filter { !"!'()*".contains($0) }
            let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: allowed) ?? cleaned
            return "\(key)=\(encoded)"
        }.joined(separator: "&")
        let digest = Insecure.MD5.hash(data: Data((query + mixinKey).utf8))
        let wrid = digest.map { String(format: "%02x", $0) }.joined()
        return query + "&w_rid=" + wrid
    }

    static func signedGET(_ base: String, params: [String: String]) async throws -> [String: Any] {
        let session = try await session()
        let query = signedQuery(params, mixinKey: session.mixinKey)
        guard let url = URL(string: "\(base)?\(query)") else {
            throw ExtractError.message("B站接口地址拼错了")
        }
        var headers = baseHeaders
        headers["Cookie"] = session.cookie
        let (data, _) = try await HTTP.data(for: url, headers: headers)
        if let json = HTTP.jsonObject(data), json["code"] is Int {
            return json
        }
        // Likely 412 risk control with a stale session: refresh once.
        await cache.invalidate()
        let fresh = try await self.session()
        let retryQuery = signedQuery(params, mixinKey: fresh.mixinKey)
        guard let retryURL = URL(string: "\(base)?\(retryQuery)") else {
            throw ExtractError.message("B站接口没返回数据，稍后再试")
        }
        var retryHeaders = baseHeaders
        retryHeaders["Cookie"] = fresh.cookie
        let (retryData, _) = try await HTTP.data(for: retryURL, headers: retryHeaders)
        guard let json = HTTP.jsonObject(retryData), json["code"] is Int else {
            throw ExtractError.message("B站接口没返回数据，稍后再试")
        }
        return json
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        let needsResolve = url.host == "b23.tv"
            || (!url.absoluteString.contains("BV") && !url.absoluteString.contains("/av"))
        if needsResolve {
            pageURL = try await HTTP.resolveRedirect(url, headers: baseHeaders)
        }
        let text = pageURL.absoluteString
        let requestedPage = firstMatch(#"[?&]p=(\d+)"#, in: text, group: 1).flatMap { Int($0) }
        let idParams: [String: String]
        if let bv = firstMatch(#"BV[0-9A-Za-z]{10}"#, in: text) {
            idParams = ["bvid": bv]
        } else if let av = firstMatch(#"/av(\d+)"#, in: text, group: 1) {
            idParams = ["aid": av]
        } else {
            throw ExtractError.message("没认出这是哪个 B站视频，链接里应该有 BV 号，检查一下复制全了没")
        }

        let viewJSON = try await signedGET(
            "https://api.bilibili.com/x/web-interface/wbi/view",
            params: idParams
        )
        let code = viewJSON["code"] as? Int ?? -1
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
        let pageIndex = max(0, (requestedPage ?? 1) - 1)
        let page = pageIndex < pages.count ? pages[pageIndex] : pages.first
        guard let cid = (page?["cid"] as? Int) ?? (data["cid"] as? Int) else {
            throw ExtractError.message("没拿到视频分P信息，稍后再试")
        }
        var playIDParams = idParams
        if let bvid = data["bvid"] as? String {
            playIDParams = ["bvid": bvid]
        } else if let aid = data["aid"] as? Int {
            playIDParams = ["aid": String(aid)]
        }

        let session = try await session()
        var downloadHeaders = baseHeaders
        downloadHeaders["Cookie"] = session.cookie

        let first = try await playURL(idParams: playIDParams, cid: cid, qn: 127)
        var formats: [VideoFormat] = []
        var seenQualities: Set<Int> = []
        for (index, qn) in first.acceptQuality.enumerated() {
            // Unauthenticated requests above the granted quality all
            // return the same rendition; only offer real distinct ones.
            if qn > first.quality && seenQualities.contains(first.quality) {
                continue
            }
            let label = index < first.acceptDescription.count
                ? first.acceptDescription[index]
                : "清晰度 \(qn)"
            let result: PlayResult
            if qn == first.quality {
                result = first
            } else if let fetched = try? await playURL(idParams: playIDParams, cid: cid, qn: qn) {
                result = fetched
            } else {
                continue
            }
            guard let firstURL = result.durlURLs.first else { continue }
            if seenQualities.contains(result.quality) { continue }
            seenQualities.insert(result.quality)
            formats.append(VideoFormat(
                qualityLabel: label,
                url: firstURL,
                segmentURLs: result.durlURLs.count > 1 ? result.durlURLs : [],
                sizeBytes: result.totalSize > 0 ? result.totalSize : nil,
                headers: downloadHeaders,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        if formats.isEmpty {
            throw ExtractError.message("没拿到可下载的清晰度，这个视频可能需要登录或大会员")
        }

        var note: String? = nil
        if pages.count > 1 {
            note = "这是多P视频（共 \(pages.count) P），当前下载第 \(pageIndex + 1) P"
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

    static func playURL(idParams: [String: String], cid: Int, qn: Int) async throws -> PlayResult {
        var params = idParams
        params["cid"] = String(cid)
        params["qn"] = String(qn)
        params["fnval"] = "1"
        params["fourk"] = "1"
        params["platform"] = "html5"
        params["high_quality"] = "1"
        let json = try await signedGET(
            "https://api.bilibili.com/x/player/wbi/playurl",
            params: params
        )
        guard let code = json["code"] as? Int, code == 0,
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

/// Douyin via the iesdouyin share page, which embeds the video data
/// as window._ROUTER_DATA JSON. The desktop video page is risk
/// controlled for unauthenticated requests; the share page is not.
enum DouyinExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.douyin.com/", "User-Agent": HTTP.mobileUA]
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

        let page = URL(string: "https://www.iesdouyin.com/share/video/\(id)/")!
        let (data, _) = try await HTTP.data(for: page, headers: headers)
        guard let html = String(data: data, encoding: .utf8),
              let routerJSON = extractRouterData(from: html) else {
            throw ExtractError.message("抖音解析失败，可能被平台风控了。稍后再试，或者用网页嗅探打开这个链接")
        }

        let detail = findDict(in: routerJSON) { dict in
            dict["desc"] is String && dict["video"] is [String: Any]
        }
        let video = (detail?["video"] as? [String: Any])
            ?? findDict(in: routerJSON) { $0["play_addr"] != nil }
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
        for (label, ratio) in [("高清 · 无水印", "1080p"), ("标清 · 无水印", "720p")] {
            let variant = setRatio(noWatermark, ratio: ratio)
            if let u = URL(string: variant) {
                formats.append(VideoFormat(
                    qualityLabel: label,
                    url: u,
                    sizeBytes: nil,
                    headers: headers,
                    isHLS: false,
                    fileExtension: "mp4"
                ))
            }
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

    static func setRatio(_ urlString: String, ratio: String) -> String {
        guard var components = URLComponents(string: urlString) else { return urlString }
        var items = components.queryItems ?? []
        if let index = items.firstIndex(where: { $0.name == "ratio" }) {
            items[index].value = ratio
        } else {
            items.append(URLQueryItem(name: "ratio", value: ratio))
        }
        components.queryItems = items
        return components.string ?? urlString
    }

    static func extractID(from text: String) -> String? {
        for pattern in [#"/video/(\d{10,})"#, #"modal_id=(\d{10,})"#, #"item_ids=(\d{10,})"#] {
            if let id = BilibiliExtractor.firstMatch(pattern, in: text, group: 1) {
                return id
            }
        }
        return nil
    }

    /// The share page embeds its data as
    /// <script>window._ROUTER_DATA = {...}</script>.
    static func extractRouterData(from html: String) -> [String: Any]? {
        let pattern = #"window\._ROUTER_DATA\s*=\s*(\{.*?\})\s*</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let jsonText = String(html[range])
        guard let data = jsonText.data(using: .utf8) else { return nil }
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
