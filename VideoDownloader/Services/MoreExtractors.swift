import Foundation

/// Shared helpers for digging through embedded page JSON.
enum JSONSearch {
    /// Extract `window.<name> = {...}` style embedded JSON.
    static func embeddedJSON(named name: String, in html: String) -> [String: Any]? {
        let pattern = "window\\.\(name)\\s*=\\s*(\\{.*?\\})\\s*</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        var jsonText = String(html[range])
        // Some sites emit bare `undefined`, which is not valid JSON.
        jsonText = jsonText.replacingOccurrences(of: ":undefined", with: ":null")
        jsonText = jsonText.replacingOccurrences(of: "[undefined", with: "[null")
        jsonText = jsonText.replacingOccurrences(of: ",undefined", with: ",null")
        guard let data = jsonText.data(using: .utf8) else { return nil }
        return HTTP.jsonObject(data)
    }

    /// Extract JSON from <script id="...">...</script>.
    static func scriptJSON(id: String, in html: String) -> [String: Any]? {
        let pattern = "<script id=\"\(id)\"[^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let jsonText = String(html[range])
        guard let data = jsonText.data(using: .utf8) else { return nil }
        return HTTP.jsonObject(data)
    }

    static func findDict(in value: Any, depth: Int = 0, where predicate: ([String: Any]) -> Bool) -> [String: Any]? {
        if depth > 14 { return nil }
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

    static func findAllDicts(in value: Any, depth: Int = 0, where predicate: ([String: Any]) -> Bool) -> [[String: Any]] {
        if depth > 14 { return [] }
        var results: [[String: Any]] = []
        if let dict = value as? [String: Any] {
            if predicate(dict) { results.append(dict) }
            for child in dict.values {
                results += findAllDicts(in: child, depth: depth + 1, where: predicate)
            }
        } else if let array = value as? [Any] {
            for child in array {
                results += findAllDicts(in: child, depth: depth + 1, where: predicate)
            }
        }
        return results
    }

    static func firstString(in value: Any?, keys: [String]) -> String? {
        guard let dict = value as? [String: Any] else { return nil }
        for key in keys {
            if let s = dict[key] as? String, !s.isEmpty {
                return s
            }
        }
        return nil
    }
}

/// Xiaohongshu: share link carries an xsec_token; the note page SSR
/// embeds __INITIAL_STATE__ with video stream URLs (masterUrl).
enum XiaohongshuExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.xiaohongshu.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        if url.host?.contains("xhslink") == true {
            pageURL = try await HTTP.resolveRedirect(url, headers: headers)
        }
        let (data, response) = try await HTTP.data(for: pageURL, headers: headers)
        if let final = response.url {
            pageURL = final
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw ExtractError.message("小红书页面打不开，稍后再试")
        }
        var streams: [[String: Any]] = []
        var title: String? = nil
        var author: String? = nil
        var cover: String? = nil
        var duration: Int? = nil
        if let state = JSONSearch.embeddedJSON(named: "__INITIAL_STATE__", in: html) {
            streams = JSONSearch.findAllDicts(in: state) { dict in
                (dict["masterUrl"] as? String)?.isEmpty == false
            }
            let note = JSONSearch.findDict(in: state) { dict in
                dict["title"] is String && dict["video"] is [String: Any]
            } ?? JSONSearch.findDict(in: state) { dict in
                dict["desc"] is String && dict["video"] is [String: Any]
            }
            title = JSONSearch.firstString(in: note, keys: ["title", "desc"])
            author = JSONSearch.firstString(in: note?["user"] as? [String: Any], keys: ["nickname", "name"])
            if let video = note?["video"] as? [String: Any] {
                duration = (video["capa"] as? [String: Any])?["duration"] as? Int
                cover = JSONSearch.firstString(in: video["image"] as? [String: Any], keys: ["url", "urlDefault"])
            }
        }
        if streams.isEmpty {
            // Fallback: regex the raw HTML for masterUrl values.
            let pattern = #""masterUrl"\s*:\s*"(https?:[^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
                for match in matches {
                    if let range = Range(match.range(at: 1), in: html) {
                        let raw = String(html[range]).replacingOccurrences(of: "\\u002F", with: "/")
                        streams.append(["masterUrl": raw])
                    }
                }
            }
        }
        guard !streams.isEmpty else {
            throw ExtractError.message("小红书解析失败，链接可能过期了。回小红书重新分享复制一条新链接再试")
        }

        let sorted = streams.sorted {
            (($0["videoBitrate"] as? Int) ?? 0) > (($1["videoBitrate"] as? Int) ?? 0)
        }
        var formats: [VideoFormat] = []
        var seen = Set<String>()
        for stream in sorted {
            guard let raw = stream["masterUrl"] as? String, !seen.contains(raw),
                  let u = URL(string: raw) else { continue }
            seen.insert(raw)
            let height = stream["height"] as? Int
            let label = height.map { "\($0)P" } ?? "原画"
            formats.append(VideoFormat(
                qualityLabel: label,
                url: u,
                sizeBytes: (stream["size"] as? NSNumber)?.int64Value,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        guard !formats.isEmpty else {
            throw ExtractError.message("小红书解析失败，重新分享复制链接再试")
        }
        return VideoInfo(
            title: (title?.isEmpty == false ? title! : "小红书视频"),
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "小红书",
            pageURL: pageURL,
            formats: formats
        )
    }
}

/// Kuaishou: short link resolves to a photo page whose Apollo state
/// carries mainMvUrls (the watermark-free source file).
enum KuaishouExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.kuaishou.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        let resolved = try await HTTP.resolveRedirect(url, headers: headers)
        pageURL = resolved
        let text = resolved.absoluteString
        if let photoID = BilibiliExtractor.firstMatch(#"/short-video/([A-Za-z0-9_-]+)"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"photoId=([A-Za-z0-9_-]+)"#, in: text, group: 1) {
            pageURL = URL(string: "https://www.kuaishou.com/short-video/\(photoID)")!
        }
        let (data, _) = try await HTTP.data(for: pageURL, headers: headers)
        guard let html = String(data: data, encoding: .utf8) else {
            throw ExtractError.message("快手页面打不开，稍后再试")
        }

        var title: String? = nil
        var author: String? = nil
        var cover: String? = nil
        var duration: Int? = nil
        var videoURLs: [String] = []

        for stateName in ["__APOLLO_STATE__", "INIT_STATE", "__INITIAL_STATE__"] {
            guard let state = JSONSearch.embeddedJSON(named: stateName, in: html) else { continue }
            let photo = JSONSearch.findDict(in: state) { dict in
                dict["mainMvUrls"] is [[String: Any]] || dict["main_mv_urls"] is [[String: Any]]
            }
            if let photo {
                title = JSONSearch.firstString(in: photo, keys: ["caption", "title"])
                author = JSONSearch.firstString(in: photo, keys: ["userName", "authorName"])
                duration = (photo["duration"] as? Int).map { $0 / 1000 }
                if let covers = photo["coverUrls"] as? [[String: Any]] {
                    cover = covers.first?["url"] as? String
                }
                cover = cover ?? JSONSearch.firstString(in: photo, keys: ["poster", "coverUrl"])
                let mv = (photo["mainMvUrls"] as? [[String: Any]])
                    ?? (photo["main_mv_urls"] as? [[String: Any]]) ?? []
                videoURLs = mv.compactMap { $0["url"] as? String }.filter { !$0.isEmpty }
            }
            if !videoURLs.isEmpty { break }
        }
        if videoURLs.isEmpty {
            let pattern = #"https?:\\?/\\?/[^"\\]+\.mp4[^"\\]*"#
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range, in: html) {
                let raw = String(html[range])
                    .replacingOccurrences(of: "\\/", with: "/")
                    .replacingOccurrences(of: "\\u002F", with: "/")
                videoURLs = [raw]
            }
        }
        guard let first = videoURLs.first, let videoURL = URL(string: first) else {
            throw ExtractError.message("快手解析失败，作品可能已删除或设为私密，换一条链接试试")
        }
        let format = VideoFormat(
            qualityLabel: "原画 · 无水印",
            url: videoURL,
            sizeBytes: nil,
            headers: headers,
            isHLS: false,
            fileExtension: "mp4"
        )
        return VideoInfo(
            title: (title?.isEmpty == false ? title! : "快手视频"),
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "快手",
            pageURL: pageURL,
            formats: [format]
        )
    }
}

/// Weibo via the web ajax status API (playback_list carries every
/// quality), with the TV component API for weibo.com/tv/show links.
enum WeiboExtractor {
    static var headers: [String: String] {
        ["Referer": "https://weibo.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        if url.host == "t.cn" {
            pageURL = try await HTTP.resolveRedirect(url, headers: headers)
        }
        let text = pageURL.absoluteString
        if let oid = BilibiliExtractor.firstMatch(#"/tv/show/([0-9]+:[0-9]+)"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"fid=([0-9]+:[0-9]+)"#, in: text, group: 1) {
            return try await extractTV(oid: oid, pageURL: pageURL)
        }
        let statusID = BilibiliExtractor.firstMatch(#"/status/([A-Za-z0-9]+)"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"/detail/([A-Za-z0-9]+)"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"weibo\.com/\d+/([A-Za-z0-9]{6,})"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"m\.weibo\.cn/\d+/(\d+)"#, in: text, group: 1)
        guard let id = statusID else {
            throw ExtractError.message("没认出微博链接，确认是从微博分享出来的")
        }
        let api = URL(string: "https://weibo.com/ajax/statuses/show?id=\(id)&isGetLongText=true")!
        let (data, _) = try await HTTP.data(for: api, headers: headers)
        guard let json = HTTP.jsonObject(data) else {
            throw ExtractError.message("微博解析失败，稍后再试")
        }
        let payload = (json["data"] as? [String: Any]) ?? json
        let pageInfo = payload["page_info"] as? [String: Any]
        let mediaInfo = pageInfo?["media_info"] as? [String: Any]

        var formats: [VideoFormat] = []
        var seen = Set<String>()
        if let playback = mediaInfo?["playback_list"] as? [[String: Any]] {
            let sorted = playback.sorted {
                let a = (($0["play_info"] as? [String: Any])?["bitrate"] as? Int) ?? 0
                let b = (($1["play_info"] as? [String: Any])?["bitrate"] as? Int) ?? 0
                return a > b
            }
            for entry in sorted {
                guard let info = entry["play_info"] as? [String: Any],
                      var raw = info["url"] as? String, !raw.isEmpty else { continue }
                if raw.hasPrefix("//") { raw = "https:" + raw }
                guard !seen.contains(raw), let u = URL(string: raw) else { continue }
                seen.insert(raw)
                let label = (info["quality_desc"] as? String)
                    ?? (info["height"] as? Int).map { "\($0)P" }
                    ?? "原画"
                formats.append(VideoFormat(
                    qualityLabel: label,
                    url: u,
                    sizeBytes: (info["size"] as? NSNumber)?.int64Value,
                    headers: headers,
                    isHLS: raw.contains(".m3u8"),
                    fileExtension: raw.contains(".m3u8") ? "ts" : "mp4"
                ))
            }
        }
        if formats.isEmpty {
            let candidates: [(String, String)] = [
                ("高清", "mp4_hd_url"),
                ("标清", "mp4_sd_url"),
                ("原画", "stream_url_hd"),
                ("流畅", "stream_url")
            ]
            for (label, key) in candidates {
                guard var raw = mediaInfo?[key] as? String, !raw.isEmpty else { continue }
                if raw.hasPrefix("//") { raw = "https:" + raw }
                guard !seen.contains(raw), let u = URL(string: raw) else { continue }
                seen.insert(raw)
                formats.append(VideoFormat(
                    qualityLabel: label,
                    url: u,
                    sizeBytes: nil,
                    headers: headers,
                    isHLS: raw.contains(".m3u8"),
                    fileExtension: raw.contains(".m3u8") ? "ts" : "mp4"
                ))
            }
        }
        guard !formats.isEmpty else {
            throw ExtractError.message("这条微博里没找到视频，可能只是图文微博")
        }
        let rawTitle = JSONSearch.firstString(in: mediaInfo, keys: ["video_title", "kol_title", "name"])
            ?? JSONSearch.firstString(in: pageInfo, keys: ["title"])
            ?? JSONSearch.firstString(in: payload, keys: ["text_raw", "text"])
        let title = rawTitle.map(stripHTML) ?? "微博视频"
        let author = JSONSearch.firstString(
            in: payload["user"] as? [String: Any],
            keys: ["screen_name"]
        )
        var cover = JSONSearch.firstString(in: pageInfo, keys: ["page_pic"])
            ?? JSONSearch.firstString(
                in: pageInfo?["page_pic"] as? [String: Any],
                keys: ["url"]
            )
        if cover?.hasPrefix("//") == true { cover = "https:" + cover! }
        let duration = mediaInfo?["duration"] as? Int
        return VideoInfo(
            title: title.isEmpty ? "微博视频" : title,
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "微博",
            pageURL: pageURL,
            formats: formats
        )
    }

    static func extractTV(oid: String, pageURL: URL) async throws -> VideoInfo {
        let api = URL(string: "https://weibo.com/tv/api/component?page=/tv/show/\(oid)")!
        let payload = "{\"Component_Play_Playinfo\":{\"oid\":\"\(oid)\"}}"
        let encoded = payload.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? payload
        let body = Data("data=\(encoded)".utf8)
        let (data, _) = try await HTTP.post(
            for: api,
            body: body,
            contentType: "application/x-www-form-urlencoded",
            headers: headers
        )
        guard let json = HTTP.jsonObject(data),
              let component = (json["data"] as? [String: Any])?["Component_Play_Playinfo"] as? [String: Any] else {
            throw ExtractError.message("微博视频解析失败，稍后再试")
        }
        var formats: [VideoFormat] = []
        var seen = Set<String>()
        if let urls = component["urls"] as? [String: String] {
            let numericSort: (String) -> Int = { label in
                Int(label.filter { $0.isNumber }) ?? 0
            }
            for (label, rawValue) in urls.sorted(by: { numericSort($0.key) > numericSort($1.key) }) {
                var raw = rawValue
                if raw.hasPrefix("//") { raw = "https:" + raw }
                guard !seen.contains(raw), let u = URL(string: raw) else { continue }
                seen.insert(raw)
                formats.append(VideoFormat(
                    qualityLabel: label,
                    url: u,
                    sizeBytes: nil,
                    headers: headers,
                    isHLS: raw.contains(".m3u8"),
                    fileExtension: raw.contains(".m3u8") ? "ts" : "mp4"
                ))
            }
        }
        guard !formats.isEmpty else {
            throw ExtractError.message("没找到这个微博视频的下载地址")
        }
        let title = JSONSearch.firstString(in: component, keys: ["text", "title"]) ?? "微博视频"
        var cover = JSONSearch.firstString(in: component, keys: ["cover_image"])
        if cover?.hasPrefix("//") == true { cover = "https:" + cover! }
        let duration = component["duration_time"] as? Int
        return VideoInfo(
            title: title,
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: nil,
            sourceName: "微博",
            pageURL: pageURL,
            formats: formats
        )
    }

    static func stripHTML(_ text: String) -> String {
        var result = text
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>") {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: ""
            )
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// X / Twitter via the public syndication endpoint (no login).
enum TwitterExtractor {
    static var headers: [String: String] {
        ["User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        if url.host == "t.co" {
            pageURL = try await HTTP.resolveRedirect(url, headers: headers)
        }
        guard let id = BilibiliExtractor.firstMatch(
            #"/status/(\d+)"#, in: pageURL.absoluteString, group: 1
        ) else {
            throw ExtractError.message("没认出 X 帖子链接，确认链接里有 /status/ 和数字 ID")
        }
        let token = syndicationToken(id: id)
        var json: [String: Any]? = nil
        let attempts: [(lang: String, ua: String)] = [
            ("zh", HTTP.desktopUA),
            ("en", HTTP.mobileUA),
        ]
        for attempt in attempts {
            let api = URL(string: "https://cdn.syndication.twimg.com/tweet-result?id=\(id)&lang=\(attempt.lang)&token=\(token)")!
            if let (data, _) = try? await HTTP.data(
                for: api, headers: ["User-Agent": attempt.ua]),
               let parsed = HTTP.jsonObject(data),
               parsed["mediaDetails"] != nil {
                json = parsed
                break
            }
        }
        guard let json else {
            throw ExtractError.message("X 解析失败，帖子可能已删除或设为私密")
        }
        var formats: [VideoFormat] = []
        var cover: String? = nil
        var duration: Int? = nil
        let mediaList = json["mediaDetails"] as? [[String: Any]] ?? []
        for media in mediaList {
            cover = cover ?? (media["media_url_https"] as? String)
            guard let info = media["video_info"] as? [String: Any],
                  let variants = info["variants"] as? [[String: Any]] else { continue }
            if let ms = info["duration_millis"] as? Int {
                duration = ms / 1000
            }
            let mp4s = variants
                .filter { ($0["content_type"] as? String) == "video/mp4" }
                .sorted { (($0["bitrate"] as? Int) ?? 0) > (($1["bitrate"] as? Int) ?? 0) }
            for variant in mp4s {
                guard let raw = variant["url"] as? String, let u = URL(string: raw) else { continue }
                let label = resolutionLabel(from: raw)
                    ?? (variant["bitrate"] as? Int).map { "\($0 / 1000)kbps" }
                    ?? "原画"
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
        guard !formats.isEmpty else {
            throw ExtractError.message("这条帖子里没找到视频，或者视频需要登录才能看")
        }
        let title = (json["text"] as? String) ?? "X 视频"
        let user = json["user"] as? [String: Any]
        let author = JSONSearch.firstString(in: user, keys: ["name", "screen_name"])
        return VideoInfo(
            title: title.isEmpty ? "X 视频" : title,
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "X",
            pageURL: pageURL,
            formats: formats
        )
    }

    static func resolutionLabel(from urlString: String) -> String? {
        guard let match = BilibiliExtractor.firstMatch(#"/(\d+)x(\d+)/"#, in: urlString, group: 0),
              let height = BilibiliExtractor.firstMatch(#"/\d+x(\d+)/"#, in: urlString, group: 1) else {
            return nil
        }
        _ = match
        return "\(height)P"
    }

    /// Token algorithm from X's embed widget:
    /// ((id / 1e15) * PI).toString(36) with zeros and dots stripped.
    static func syndicationToken(id: String) -> String {
        guard let numeric = Double(id) else { return "" }
        let value = (numeric / 1e15) * Double.pi
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        var intPart = Int(value)
        var result = ""
        if intPart == 0 {
            result = "0"
        }
        while intPart > 0 {
            result = String(digits[intPart % 36]) + result
            intPart /= 36
        }
        var frac = value - Double(Int(value))
        if frac > 0 {
            result += "."
            for _ in 0..<20 {
                frac *= 36
                let digit = Int(frac)
                result += String(digits[digit])
                frac -= Double(digit)
                if frac == 0 { break }
            }
        }
        return result.filter { $0 != "0" && $0 != "." }
    }
}

/// TikTok via the video page's rehydration JSON. Needs a network
/// route that can reach TikTok (VPN) from mainland China.
enum TikTokExtractor {
    static var headers: [String: String] {
        ["Referer": "https://www.tiktok.com/", "User-Agent": HTTP.desktopUA]
    }

    static func extract(url: URL) async throws -> VideoInfo {
        var pageURL = url
        let host = url.host ?? ""
        if host.contains("vm.tiktok") || host.contains("vt.tiktok") || !url.absoluteString.contains("/video/") {
            pageURL = try await HTTP.resolveRedirect(url, headers: headers)
        }
        let (data, response) = try await HTTP.data(for: pageURL, headers: headers)
        if let final = response.url {
            pageURL = final
        }
        guard let html = String(data: data, encoding: .utf8),
              let state = JSONSearch.scriptJSON(id: "__UNIVERSAL_DATA_FOR_REHYDRATION__", in: html) else {
            throw ExtractError.message("TikTok 解析失败，确认代理开着且能打开 TikTok，再重试")
        }
        let video = JSONSearch.findDict(in: state) { dict in
            (dict["playAddr"] as? String)?.isEmpty == false
                || (dict["downloadAddr"] as? String)?.isEmpty == false
        }
        guard let videoDict = video else {
            throw ExtractError.message("没找到 TikTok 视频地址，可能被平台风控了")
        }
        let detail = JSONSearch.findDict(in: state) { dict in
            dict["desc"] is String && dict["video"] is [String: Any]
        }
        let title = (detail?["desc"] as? String) ?? "TikTok 视频"
        let author = JSONSearch.firstString(
            in: detail?["author"] as? [String: Any],
            keys: ["nickname", "uniqueId"]
        )
        let duration = videoDict["duration"] as? Int
        let cover = JSONSearch.firstString(in: videoDict, keys: ["cover", "dynamicCover", "originCover"])

        var formats: [VideoFormat] = []
        if let raw = videoDict["playAddr"] as? String, let u = URL(string: raw) {
            formats.append(VideoFormat(
                qualityLabel: "原画 · 无水印",
                url: u,
                sizeBytes: nil,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        if let raw = videoDict["downloadAddr"] as? String,
           raw != (videoDict["playAddr"] as? String),
           let u = URL(string: raw) {
            formats.append(VideoFormat(
                qualityLabel: "下载版",
                url: u,
                sizeBytes: nil,
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            ))
        }
        guard !formats.isEmpty else {
            throw ExtractError.message("没找到可下载的 TikTok 视频地址")
        }
        return VideoInfo(
            title: title.isEmpty ? "TikTok 视频" : title,
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "TikTok",
            pageURL: pageURL,
            formats: formats
        )
    }
}

/// YouTube via the Innertube player API with the ANDROID_VR client,
/// which returns direct format URLs without signature deciphering.
/// HD renditions are video-only; the audio track is merged after
/// download (see DownloadManager.mergeAudio). Needs a network route
/// that can reach YouTube (VPN) from mainland China.
enum YouTubeExtractor {
    /// Innertube clients tried in order. ANDROID_VR started returning
    /// LOGIN_REQUIRED (bot check) for some videos; IOS/ANDROID clients
    /// still return direct URLs for the same video.
    private static let clients: [(name: String, version: String, id: String, ua: String, extra: [String: Any])] = [
        ("IOS", "20.10.4", "5",
         "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)",
         ["deviceMake": "Apple", "deviceModel": "iPhone16,2",
          "osName": "iOS", "osVersion": "18.3.2.22D82"]),
        ("ANDROID", "20.10.38", "3",
         "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
         ["osName": "Android", "osVersion": "14", "androidSdkVersion": 34]),
        ("ANDROID_VR", "1.65.10", "28",
         "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
         ["deviceMake": "Oculus", "deviceModel": "Quest 3",
          "androidSdkVersion": 32, "osName": "Android", "osVersion": "12L"]),
    ]

    static func extract(url: URL) async throws -> VideoInfo {
        let text = url.absoluteString
        let videoID = BilibiliExtractor.firstMatch(#"[?&]v=([A-Za-z0-9_-]{11})"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"youtu\.be/([A-Za-z0-9_-]{11})"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"/(?:shorts|live|embed)/([A-Za-z0-9_-]{11})"#, in: text, group: 1)
        guard let id = videoID else {
            throw ExtractError.message("没认出 YouTube 链接，确认链接完整")
        }
        var json: [String: Any]? = nil
        var lastReason: String? = nil
        for client in clients {
            var clientDict: [String: Any] = [
                "clientName": client.name,
                "clientVersion": client.version,
                "hl": "zh-CN",
                "gl": "US"
            ]
            for (key, value) in client.extra { clientDict[key] = value }
            let body: [String: Any] = [
                "context": ["client": clientDict],
                "videoId": id,
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
                continue
            }
            let api = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!
            let requestHeaders = [
                "User-Agent": client.ua,
                "X-YouTube-Client-Name": client.id,
                "X-YouTube-Client-Version": client.version,
                "Content-Type": "application/json"
            ]
            guard let (data, _) = try? await HTTP.post(
                for: api, body: bodyData,
                contentType: "application/json",
                headers: requestHeaders, timeout: 30),
                  let parsed = HTTP.jsonObject(data) else {
                continue
            }
            let status = (parsed["playabilityStatus"] as? [String: Any])?["status"] as? String
            if status == "OK", parsed["streamingData"] != nil {
                json = parsed
                break
            }
            lastReason = (parsed["playabilityStatus"] as? [String: Any])?["reason"] as? String
                ?? status
        }
        guard let json else {
            throw ExtractError.message(
                "YouTube 解析失败（\(lastReason ?? "确认代理开着且能打开 YouTube")）。换个代理节点再试")
        }
        let headers = ["User-Agent": HTTP.desktopUA]
        guard let streaming = json["streamingData"] as? [String: Any] else {
            throw ExtractError.message("YouTube 没返回下载地址，稍后再试")
        }
        let details = json["videoDetails"] as? [String: Any]
        let title = (details?["title"] as? String) ?? "YouTube 视频"
        let author = details?["author"] as? String
        let duration = (details?["lengthSeconds"] as? String).flatMap { Int($0) }
        let thumbs = (details?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let cover = thumbs?.last?["url"] as? String

        let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] ?? []
        let bestAudio = adaptive
            .filter { ($0["mimeType"] as? String)?.hasPrefix("audio/mp4") == true
                && ($0["url"] as? String) != nil }
            .max { (($0["bitrate"] as? Int) ?? 0) < (($1["bitrate"] as? Int) ?? 0) }
        let audioURL = (bestAudio?["url"] as? String).flatMap { URL(string: $0) }
        let audioSize = (bestAudio?["contentLength"] as? String).flatMap { Int64($0) } ?? 0

        let headers = ["User-Agent": HTTP.desktopUA]
        var formats: [VideoFormat] = []
        var seenHeights = Set<Int>()
        let videoFormats = adaptive
            .filter { format in
                guard let mime = format["mimeType"] as? String,
                      mime.hasPrefix("video/mp4"), mime.contains("avc1"),
                      (format["url"] as? String) != nil else { return false }
                return true
            }
            .sorted { (($0["height"] as? Int) ?? 0) > (($1["height"] as? Int) ?? 0) }
        for format in videoFormats {
            guard let height = format["height"] as? Int,
                  !seenHeights.contains(height),
                  let raw = format["url"] as? String,
                  let u = URL(string: raw) else { continue }
            seenHeights.insert(height)
            let size = (format["contentLength"] as? String).flatMap { Int64($0) }
            var videoFormat = VideoFormat(
                qualityLabel: "\(height)P",
                url: u,
                sizeBytes: size.map { $0 + audioSize },
                headers: headers,
                isHLS: false,
                fileExtension: "mp4"
            )
            videoFormat.audioURL = audioURL
            formats.append(videoFormat)
        }
        // Muxed progressive format (usually 360p) as a no-merge fallback.
        if let muxed = streaming["formats"] as? [[String: Any]] {
            for format in muxed {
                guard let raw = format["url"] as? String,
                      let u = URL(string: raw) else { continue }
                let label = (format["qualityLabel"] as? String) ?? "360p"
                let size = (format["contentLength"] as? String).flatMap { Int64($0) }
                formats.append(VideoFormat(
                    qualityLabel: "\(label) · 直下",
                    url: u,
                    sizeBytes: size,
                    headers: headers,
                    isHLS: false,
                    fileExtension: "mp4"
                ))
            }
        }
        guard !formats.isEmpty else {
            throw ExtractError.message("YouTube 没返回可下载的格式")
        }
        var info = VideoInfo(
            title: title,
            coverURL: cover.flatMap { URL(string: $0) },
            durationSeconds: duration,
            author: author,
            sourceName: "YouTube",
            pageURL: url,
            formats: formats
        )
        info.note = "高清版下载完成后会自动合并声音，稍等几秒再看相册"
        return info
    }
}
