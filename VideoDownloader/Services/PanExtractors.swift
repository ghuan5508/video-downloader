import Foundation

/// One file or folder inside a cloud-drive share.
struct PanFile: Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64
    let isFolder: Bool
    /// Opaque per-platform token needed to fetch the download URL.
    var token: String = ""
}

/// A parsed cloud-drive share.
struct PanShare {
    let sourceName: String
    let title: String
    let pageURL: URL
    let files: [PanFile]
    /// Session state for follow-up calls (folder listing / download).
    var session: [String: String] = [:]
}

enum PanPlatform: Identifiable {
    var id: String { displayName }
    case baidu, quark, ali, xunlei, unknown

    var displayName: String {
        switch self {
        case .baidu: return "百度网盘"
        case .quark: return "夸克网盘"
        case .ali: return "阿里云盘"
        case .xunlei: return "迅雷云盘"
        case .unknown: return "网盘"
        }
    }

    static func detect(url: URL) -> PanPlatform {
        let host = url.host?.lowercased() ?? ""
        if host.contains("baidu.com") { return .baidu }
        if host.contains("quark.cn") { return .quark }
        if host.contains("aliyundrive.com") || host.contains("alipan.com") { return .ali }
        if host.contains("xunlei.com") { return .xunlei }
        return .unknown
    }

    static func isPanLink(_ url: URL) -> Bool {
        detect(url: url) != .unknown
    }
}

/// Optional user-supplied login cookies (their own accounts, stored
/// only in this app's UserDefaults on their device). With a member
/// account cookie, pan downloads run at member speed.
enum PanCookies {
    static func cookie(for platform: PanPlatform) -> String? {
        let key: String
        switch platform {
        case .baidu: key = "baiduCookie"
        case .quark: key = "quarkCookie"
        case .ali: key = "aliCookie"
        default: return nil
        }
        let value = UserDefaults.standard.string(forKey: key)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    static func applying(_ headers: [String: String],
                         platform: PanPlatform) -> [String: String] {
        var result = headers
        if let cookie = cookie(for: platform) {
            result["Cookie"] = cookie
        }
        return result
    }
}

enum PanExtractor {
    static func parse(url: URL, passcode: String) async throws -> PanShare {
        switch PanPlatform.detect(url: url) {
        case .quark:
            return try await QuarkPan.parse(url: url, passcode: passcode)
        case .ali:
            return try await AliPan.parse(url: url, passcode: passcode)
        case .baidu:
            return try await BaiduPan.parse(url: url, passcode: passcode)
        case .xunlei:
            throw ExtractError.message("迅雷云盘分享必须登录账号才能解析，暂时不支持。可以先把文件转存到夸克/阿里再分享出来下")
        case .unknown:
            throw ExtractError.message("没认出这个网盘链接。目前支持百度、夸克、阿里云盘的分享链接")
        }
    }

    static func listFolder(share: PanShare, folder: PanFile) async throws -> [PanFile] {
        switch PanPlatform.detect(url: share.pageURL) {
        case .quark:
            return try await QuarkPan.list(share: share, parentID: folder.id)
        case .ali:
            return try await AliPan.list(share: share, parentID: folder.id)
        case .baidu:
            return try await BaiduPan.list(share: share, path: folder.token)
        default:
            return []
        }
    }

    /// Resolve a file to a direct download (URL + headers).
    static func downloadURL(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        switch PanPlatform.detect(url: share.pageURL) {
        case .quark:
            return try await QuarkPan.download(share: share, file: file)
        case .ali:
            return try await AliPan.download(share: share, file: file)
        case .baidu:
            return try await BaiduPan.download(share: share, file: file)
        default:
            throw ExtractError.message("不支持这个网盘")
        }
    }

    static func jsonPost(url: URL, body: [String: Any],
                         headers: [String: String]) async throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: body)
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/json"
        let (responseData, _) = try await HTTP.post(
            for: url, body: data, contentType: "application/json", headers: allHeaders)
        guard let json = HTTP.jsonObject(responseData) else {
            throw ExtractError.message("网盘接口没返回数据，稍后再试")
        }
        return json
    }
}

/// Quark drive share API.
enum QuarkPan {
    static let electronUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.12-a038f7b798 Safari/537.36 Channel/pckk_other_ch"

    static var headers: [String: String] {
        PanCookies.applying(
            ["Referer": "https://pan.quark.cn/", "User-Agent": electronUA],
            platform: .quark)
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard let pwdID = BilibiliExtractor.firstMatch(
            #"/s/([A-Za-z0-9]+)"#, in: url.absoluteString, group: 1) else {
            throw ExtractError.message("没认出夸克分享链接")
        }
        let tokenURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/share/sharepage/token?pr=ucpro&fr=pc")!
        let tokenJSON = try await PanExtractor.jsonPost(
            url: tokenURL,
            body: ["pwd_id": pwdID, "passcode": passcode],
            headers: headers)
        guard let data = tokenJSON["data"] as? [String: Any],
              let stoken = data["stoken"] as? String else {
            let message = tokenJSON["message"] as? String
            throw ExtractError.message("夸克解析失败：\(message ?? "提取码不对或链接已失效")")
        }
        let title = (data["title"] as? String) ?? "夸克分享"
        var share = PanShare(
            sourceName: "夸克网盘", title: title, pageURL: url, files: [],
            session: ["pwd_id": pwdID, "stoken": stoken])
        let files = try await list(share: share, parentID: "0")
        share = PanShare(
            sourceName: share.sourceName, title: title, pageURL: url,
            files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        let pwdID = share.session["pwd_id"] ?? ""
        let stoken = share.session["stoken"] ?? ""
        let encodedToken = stoken.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? stoken
        let listURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/share/sharepage/detail?pr=ucpro&fr=pc&pwd_id=\(pwdID)&stoken=\(encodedToken)&pdir_fid=\(parentID)&force=0&_page=1&_size=100&_fetch_banner=0&_fetch_share=0&_fetch_total=1&_sort=file_type:asc,file_name:asc")!
        let (data, _) = try await HTTP.data(for: listURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let payload = json["data"] as? [String: Any],
              let list = payload["list"] as? [[String: Any]] else {
            throw ExtractError.message("夸克文件列表获取失败，稍后再试")
        }
        return list.map { item in
            PanFile(
                id: (item["fid"] as? String) ?? UUID().uuidString,
                name: (item["file_name"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["dir"] as? Bool) ?? ((item["file_type"] as? Int) == 0),
                token: (item["share_fid_token"] as? String) ?? ""
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        // file/download with share credentials: guest route for small
        // files, account route when the user filled in their cookie.
        let apiURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/file/download?pr=ucpro&fr=pc&sys=win32&ve=3.23.2")!
        let body: [String: Any] = [
            "fids": [file.id],
            "fids_token": [file.token],
            "pwd_id": share.session["pwd_id"] ?? "",
            "stoken": share.session["stoken"] ?? "",
            "speedup_session": "",
            "token": ""
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        var requestHeaders = headers
        requestHeaders["Content-Type"] = "application/json"
        let (data, response) = try await HTTP.post(
            for: apiURL, body: bodyData,
            contentType: "application/json", headers: requestHeaders)
        guard let json = HTTP.jsonObject(data) else {
            throw ExtractError.message("夸克没返回数据，稍后再试")
        }
        let code = json["code"] as? Int ?? 0
        if code != 0 {
            switch code {
            case 23018:
                throw ExtractError.message("这个文件太大，游客下不了。去设置里填你夸克账号的 Cookie 再下，或者先转存到自己网盘")
            case 31001:
                throw ExtractError.message("夸克要求登录才能下载。去设置里填你夸克账号的 Cookie（免费账号就行）再试")
            default:
                let message = json["message"] as? String
                throw ExtractError.message("夸克没给下载地址：\(message ?? "错误码 \(code)")")
            }
        }
        guard let list = json["data"] as? [[String: Any]],
              let raw = list.first?["download_url"] as? String,
              let url = URL(string: raw) else {
            throw ExtractError.message("夸克没给下载地址，稍后再试")
        }
        // The CDN checks the cookie bound to this response (__pugs for
        // guests, account cookie otherwise).
        var downloadHeaders = headers
        if let httpResponse = response as? HTTPURLResponse,
           let setCookie = httpResponse.value(forHTTPHeaderField: "Set-Cookie"),
           let pugs = setCookie.split(separator: ";").first,
           pugs.hasPrefix("__pugs=") {
            downloadHeaders["Cookie"] = String(pugs)
        }
        return (url, downloadHeaders)
    }
}

/// Aliyun drive share API.
enum AliPan {
    static var headers: [String: String] {
        PanCookies.applying(
            ["Referer": "https://www.aliyundrive.com/", "User-Agent": HTTP.desktopUA],
            platform: .ali)
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard let shareID = BilibiliExtractor.firstMatch(
            #"/s/([A-Za-z0-9]+)"#, in: url.absoluteString, group: 1) else {
            throw ExtractError.message("没认出阿里云盘分享链接")
        }
        let tokenURL = URL(string: "https://auth.aliyundrive.com/v2/share_link/get_share_token")!
        let tokenJSON = try await PanExtractor.jsonPost(
            url: tokenURL,
            body: ["share_id": shareID, "share_pwd": passcode],
            headers: headers)
        guard let shareToken = tokenJSON["share_token"] as? String else {
            let message = tokenJSON["message"] as? String
            throw ExtractError.message("阿里云盘解析失败：\(message ?? "提取码不对或链接已失效")")
        }
        var share = PanShare(
            sourceName: "阿里云盘", title: "阿里云盘分享", pageURL: url, files: [],
            session: ["share_id": shareID, "share_token": shareToken])
        let files = try await list(share: share, parentID: "root")
        let title = files.first?.name ?? "阿里云盘分享"
        share = PanShare(
            sourceName: share.sourceName, title: title, pageURL: url,
            files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        var requestHeaders = headers
        requestHeaders["x-share-token"] = share.session["share_token"] ?? ""
        let listURL = URL(string: "https://api.aliyundrive.com/adrive/v3/file/list")!
        let json = try await PanExtractor.jsonPost(
            url: listURL,
            body: [
                "share_id": share.session["share_id"] ?? "",
                "parent_file_id": parentID,
                "limit": 100,
                "order_by": "name",
                "order_direction": "ASC"
            ],
            headers: requestHeaders)
        guard let items = json["items"] as? [[String: Any]] else {
            let message = json["message"] as? String
            throw ExtractError.message("阿里云盘文件列表获取失败：\(message ?? "稍后再试")")
        }
        return items.map { item in
            PanFile(
                id: (item["file_id"] as? String) ?? UUID().uuidString,
                name: (item["name"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["type"] as? String) == "folder"
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        var requestHeaders = headers
        requestHeaders["x-share-token"] = share.session["share_token"] ?? ""
        let apiURL = URL(string: "https://api.aliyundrive.com/v2/file/get_download_url")!
        let json = try await PanExtractor.jsonPost(
            url: apiURL,
            body: [
                "file_id": file.id,
                "share_id": share.session["share_id"] ?? ""
            ],
            headers: requestHeaders)
        guard let raw = json["url"] as? String, let url = URL(string: raw) else {
            let message = json["message"] as? String
            throw ExtractError.message("阿里云盘没给下载地址：\(message ?? "分享下载可能需要登录阿里账号")")
        }
        return (url, headers)
    }
}

/// Baidu netdisk share. Note: Baidu throttles non-member downloads
/// server-side; no client can bypass that without a member account.
enum BaiduPan {
    static var headers: [String: String] {
        PanCookies.applying(
            ["Referer": "https://pan.baidu.com/", "User-Agent": HTTP.desktopUA],
            platform: .baidu)
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        let text = url.absoluteString
        guard let surl = BilibiliExtractor.firstMatch(#"/s/1([A-Za-z0-9_-]+)"#, in: text, group: 1)
            ?? BilibiliExtractor.firstMatch(#"surl=([A-Za-z0-9_-]+)"#, in: text, group: 1) else {
            throw ExtractError.message("没认出百度网盘分享链接")
        }
        // Verify extraction code first so the BDCLND cookie is set.
        if !passcode.isEmpty {
            let verifyURL = URL(string: "https://pan.baidu.com/share/verify?surl=\(surl)&t=\(Int(Date().timeIntervalSince1970 * 1000))&channel=chunlei&web=1&app_id=250528")!
            let body = Data("pwd=\(passcode)&vcode=&vcode_str=".utf8)
            let (verifyData, _) = try await HTTP.post(
                for: verifyURL, body: body,
                contentType: "application/x-www-form-urlencoded",
                headers: headers)
            if let json = HTTP.jsonObject(verifyData),
               let errno = json["errno"] as? Int, errno != 0 {
                throw ExtractError.message("百度网盘提取码不对")
            }
        }
        let pageURL = URL(string: "https://pan.baidu.com/s/1\(surl)")!
        let (data, _) = try await HTTP.data(for: pageURL, headers: headers)
        guard let html = String(data: data, encoding: .utf8) else {
            throw ExtractError.message("百度网盘页面打不开")
        }
        guard let shareID = BilibiliExtractor.firstMatch(#""shareid":(\d+)"#, in: html, group: 1),
              let uk = BilibiliExtractor.firstMatch(#""share_uk":"?(\d+)"#, in: html, group: 1) else {
            throw ExtractError.message("百度网盘解析失败，链接可能失效或需要提取码")
        }
        let sign = BilibiliExtractor.firstMatch(#""sign":"([^"]+)""#, in: html, group: 1) ?? ""
        let timestamp = BilibiliExtractor.firstMatch(#""timestamp":(\d+)"#, in: html, group: 1) ?? ""
        var share = PanShare(
            sourceName: "百度网盘", title: "百度网盘分享", pageURL: url, files: [],
            session: [
                "shareid": shareID, "uk": uk,
                "sign": sign, "timestamp": timestamp
            ])
        let files = try await list(share: share, path: "/")
        let title = files.first?.name ?? "百度网盘分享"
        share = PanShare(
            sourceName: share.sourceName, title: title, pageURL: url,
            files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, path: String) async throws -> [PanFile] {
        let shareID = share.session["shareid"] ?? ""
        let uk = share.session["uk"] ?? ""
        let encodedPath = path.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? path
        let listURL = URL(string: "https://pan.baidu.com/share/list?shareid=\(shareID)&uk=\(uk)&order=other&desc=1&showempty=0&web=1&page=1&num=100&dir=\(encodedPath)")!
        let (data, _) = try await HTTP.data(for: listURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let list = json["list"] as? [[String: Any]] else {
            throw ExtractError.message("百度网盘文件列表获取失败，稍后再试")
        }
        return list.map { item in
            PanFile(
                id: "\((item["fs_id"] as? NSNumber)?.int64Value ?? 0)",
                name: (item["server_filename"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["isdir"] as? Int) == 1,
                token: (item["path"] as? String) ?? ""
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let sign = share.session["sign"] ?? ""
        let timestamp = share.session["timestamp"] ?? ""
        let uk = share.session["uk"] ?? ""
        let shareID = share.session["shareid"] ?? ""
        let apiURL = URL(string: "https://pan.baidu.com/api/sharedownload?sign=\(sign)&timestamp=\(timestamp)&channel=chunlei&web=1&app_id=250528")!
        let bodyText = "encrypt=0&product=share&uk=\(uk)&primaryid=\(shareID)&fid_list=[\(file.id)]"
        let (data, _) = try await HTTP.post(
            for: apiURL, body: Data(bodyText.utf8),
            contentType: "application/x-www-form-urlencoded",
            headers: headers)
        guard let json = HTTP.jsonObject(data),
              let list = json["list"] as? [[String: Any]],
              let dlink = list.first?["dlink"] as? String,
              let url = URL(string: dlink) else {
            throw ExtractError.message("百度网盘没给下载地址，可能需要登录百度账号")
        }
        return (url, headers)
    }
}
