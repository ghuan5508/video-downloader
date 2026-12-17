import Foundation

/// One file or folder inside a cloud-drive share.
struct PanFile: Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64
    let isFolder: Bool
    /// Opaque per-platform token needed to fetch the download URL.
    var token: String = ""
    /// Parent folder id inside the share (Quark save-to-drive needs it).
    var parentID: String = "0"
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
    case baidu, quark, ali, xunlei, pan123, lanzou, uc, tianyi, ctfile, yidong, guangya, unknown

    var displayName: String {
        switch self {
        case .baidu: return "百度网盘"
        case .quark: return "夸克网盘"
        case .ali: return "阿里云盘"
        case .xunlei: return "迅雷云盘"
        case .pan123: return "123云盘"
        case .lanzou: return "蓝奏云"
        case .uc: return "UC网盘"
        case .tianyi: return "天翼云盘"
        case .ctfile: return "城通网盘"
        case .yidong: return "移动云盘"
        case .guangya: return "光鸭云盘"
        case .unknown: return "网盘"
        }
    }

    static func detect(url: URL) -> PanPlatform {
        let host = url.host?.lowercased() ?? ""
        if host.contains("baidu.com") { return .baidu }
        if host.contains("quark.cn") { return .quark }
        if host.contains("aliyundrive.com") || host.contains("alipan.com") { return .ali }
        if host.contains("xunlei.com") { return .xunlei }
        if host.contains("123pan.com") || host.contains("123684.com")
            || host.contains("123865.com") || host.contains("123592.com") { return .pan123 }
        if host.contains("lanzou") || host.contains("lanzoup.com") { return .lanzou }
        if host.contains("drive.uc.cn") { return .uc }
        if host.contains("189.cn") { return .tianyi }
        if host.contains("ctfile") { return .ctfile }
        if host.contains("139.com") { return .yidong }
        if host.contains("guangyapan.com") { return .guangya }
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
    static func hasCookie(for platform: PanPlatform) -> Bool {
        let key: String
        switch platform {
        case .baidu: key = "baiduCookie"
        case .quark: key = "quarkCookie"
        case .ali: key = "aliCookie"
        case .uc: key = "ucCookie"
        case .pan123: key = "pan123Cookie"
        case .xunlei, .lanzou, .tianyi, .ctfile, .yidong, .guangya, .unknown: return false
        }
        let value = UserDefaults.standard.string(forKey: key) ?? ""
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func cookie(for platform: PanPlatform) -> String? {
        let key: String
        switch platform {
        case .baidu: key = "baiduCookie"
        case .quark: key = "quarkCookie"
        case .ali: key = "aliCookie"
        case .uc: key = "ucCookie"
        case .pan123: key = "pan123Cookie"
        case .tianyi: key = "tianyiCookie"
        case .xunlei: key = "xunleiCookie"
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
            if platform == .pan123 {
                // 123 captured value is an Authorization token, not cookies.
                let token = cookie
                    .replacingOccurrences(of: "Authorization=", with: "")
                    .split(separator: ";").first.map(String.init) ?? cookie
                result["Authorization"] = token.hasPrefix("Bearer ") ? token : "Bearer \(token)"
            } else {
                result["Cookie"] = cookie
            }
        }
        return result
    }
}

extension String {
    var formEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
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
        case .pan123:
            return try await Pan123.parse(url: url, passcode: passcode)
        case .lanzou:
            return try await LanzouPan.parse(url: url, passcode: passcode)
        case .uc:
            return try await UCPan.parse(url: url, passcode: passcode)
        case .tianyi:
            return try await TianyiPan.parse(url: url, passcode: passcode)
        case .ctfile:
            return try await CtfilePan.parse(url: url, passcode: passcode)
        case .yidong, .guangya:
            throw ExtractError.message("移动云盘/光鸭云盘分享接口需要登录态签名，暂时没适配。可以先把文件转存到夸克/123再分享出来下")
        case .xunlei:
            return try await XunleiPan.parse(url: url, passcode: passcode)
        case .unknown:
            throw ExtractError.message("没认出这个网盘链接。目前支持百度、夸克、阿里、123、蓝奏、UC、天翼、城通网盘的分享链接")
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
        case .pan123:
            return try await Pan123.list(share: share, parentID: folder.id)
        case .uc:
            return try await UCPan.list(share: share, parentID: folder.id)
        case .tianyi:
            return try await TianyiPan.list(share: share, parentID: folder.id)
        case .xunlei:
            return try await XunleiPan.list(share: share, parentID: folder.id)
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
        case .pan123:
            return try await Pan123.download(share: share, file: file)
        case .lanzou:
            return try await LanzouPan.download(share: share, file: file)
        case .uc:
            return try await UCPan.download(share: share, file: file)
        case .tianyi:
            return try await TianyiPan.download(share: share, file: file)
        case .ctfile:
            return try await CtfilePan.download(share: share, file: file)
        case .xunlei:
            return try await XunleiPan.download(share: share, file: file)
        default:
            throw ExtractError.message("不支持这个网盘")
        }
    }

    /// All download routes for a file, for speed testing. Most pans
    /// have one route; Quark logged-in has save-to-drive + share link.
    static func downloadCandidates(share: PanShare, file: PanFile) async -> [(name: String, url: URL, headers: [String: String])] {
        var candidates: [(name: String, url: URL, headers: [String: String])] = []
        if PanPlatform.detect(url: share.pageURL) == .quark,
           PanCookies.hasCookie(for: .quark),
           let saved = try? await QuarkPan.downloadViaSave(share: share, file: file) {
            candidates.append((name: "转存直链", url: saved.0, headers: saved.1))
        }
        let direct: (URL, [String: String])?
        if PanPlatform.detect(url: share.pageURL) == .quark {
            direct = try? await QuarkPan.downloadShareRoute(share: share, file: file)
        } else {
            direct = try? await downloadURL(share: share, file: file)
        }
        if let direct {
            let name = candidates.isEmpty ? "直链" : "分享直链"
            if !candidates.contains(where: { $0.url == direct.0 }) {
                candidates.append((name: name, url: direct.0, headers: direct.1))
            }
        }
        return candidates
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
        let encodedToken = stoken.formEncoded
        var all: [[String: Any]] = []
        var page = 1
        while page <= 20 {
            let listURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/share/sharepage/detail?pr=ucpro&fr=pc&pwd_id=\(pwdID)&stoken=\(encodedToken)&pdir_fid=\(parentID)&force=0&_page=\(page)&_size=100&_fetch_banner=0&_fetch_share=0&_fetch_total=1&_sort=file_type:asc,file_name:asc")!
            let (data, _) = try await HTTP.data(for: listURL, headers: headers)
            guard let json = HTTP.jsonObject(data),
                  let payload = json["data"] as? [String: Any],
                  let list = payload["list"] as? [[String: Any]] else {
                if page == 1 {
                    throw ExtractError.message("夸克文件列表获取失败，稍后再试")
                }
                break
            }
            all.append(contentsOf: list)
            if list.count < 100 { break }
            page += 1
        }
        return all.map { item in
            PanFile(
                id: (item["fid"] as? String) ?? UUID().uuidString,
                name: (item["file_name"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["dir"] as? Bool) ?? ((item["file_type"] as? Int) == 0),
                token: (item["share_fid_token"] as? String) ?? "",
                parentID: parentID
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        if PanCookies.hasCookie(for: .quark) {
            if let result = try? await downloadViaSave(share: share, file: file) {
                return result
            }
        }
        return try await downloadShareRoute(share: share, file: file)
    }

    /// file/download with share credentials: guest route for small
    /// files, account route when the user filled in their cookie.
    static func downloadShareRoute(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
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

    /// Save the shared file into the user's own drive, then fetch the
    /// own-file direct link. The saved copy stays in the user's drive.
    static func downloadViaSave(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let saveURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/share/sharepage/save?pr=ucpro&fr=pc")!
        let saveJSON = try await PanExtractor.jsonPost(
            url: saveURL,
            body: [
                "pwd_id": share.session["pwd_id"] ?? "",
                "stoken": share.session["stoken"] ?? "",
                "pdir_fid": file.parentID,
                "to_pdir_fid": "0",
                "fid_list": [file.id],
                "fid_token_list": [file.token],
                "scene": "link"
            ],
            headers: headers)
        guard let saveData = saveJSON["data"] as? [String: Any] else {
            throw ExtractError.message("夸克转存失败")
        }
        var savedFID = ((saveData["save_as"] as? [String: Any])?["save_as_top_fids"] as? [String])?.first
        if savedFID == nil, let taskID = saveData["task_id"] as? String, !taskID.isEmpty {
            savedFID = try await pollSaveTask(taskID: taskID)
        }
        guard let fid = savedFID, !fid.isEmpty else {
            throw ExtractError.message("夸克转存没完成")
        }
        let apiURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/file/download?pr=ucpro&fr=pc&sys=win32&ve=3.23.2")!
        let json = try await PanExtractor.jsonPost(
            url: apiURL,
            body: ["fids": [fid]],
            headers: headers)
        guard let list = json["data"] as? [[String: Any]],
              let raw = list.first?["download_url"] as? String,
              let url = URL(string: raw) else {
            throw ExtractError.message("夸克直链获取失败")
        }
        return (url, headers)
    }

    private static func pollSaveTask(taskID: String) async throws -> String? {
        let encoded = taskID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? taskID
        let taskURL = URL(string: "https://drive-pc.quark.cn/1/clouddrive/task?pr=ucpro&fr=pc&task_id=\(encoded)&retry_index=0")!
        for _ in 0..<15 {
            let (data, _) = try await HTTP.data(for: taskURL, headers: headers)
            if let json = HTTP.jsonObject(data),
               let payload = json["data"] as? [String: Any] {
                let finished = ((payload["finished_at"] as? NSNumber)?.int64Value ?? 0) > 0
                    || (payload["status"] as? Int) == 2
                    || (payload["task_status"] as? Int) == 2
                if finished {
                    return ((payload["save_as"] as? [String: Any])?["save_as_top_fids"] as? [String])?.first
                }
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        return nil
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
            let body = Data("pwd=\(passcode.formEncoded)&vcode=&vcode_str=".utf8)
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
        let listURL = URL(string: "https://pan.baidu.com/share/list?shareid=\(shareID)&uk=\(uk)&order=other&desc=1&showempty=0&web=1&page=1&num=1000&dir=\(encodedPath)")!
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
        var downloadHeaders = headers
        downloadHeaders["User-Agent"] = "netdisk;P2SP;3.0.0.8;netdisk;11.12.3;ANG-AN00;android-android;10.0;JSbridge4.4.0;jointBridge;1.1.0;"
        return (url, downloadHeaders)
    }
}

/// 123云盘 share API.
enum Pan123 {
    static var headers: [String: String] {
        PanCookies.applying([
            "Referer": "https://www.123pan.com/",
            "User-Agent": HTTP.desktopUA,
            "App-Version": "3",
            "platform": "web"
        ], platform: .pan123)
    }

    static func shareKey(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "s"), index + 1 < parts.count {
            return parts[index + 1]
        }
        return parts.last
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard let key = shareKey(from: url) else {
            throw ExtractError.message("123云盘链接不对")
        }
        var share = PanShare(
            sourceName: "123云盘", title: "123云盘分享", pageURL: url,
            files: [], session: ["share_key": key, "pwd": passcode])
        let files = try await list(share: share, parentID: "0")
        share = PanShare(
            sourceName: share.sourceName, title: files.first?.name ?? "123云盘分享",
            pageURL: url, files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        let key = share.session["share_key"] ?? ""
        let pwd = share.session["pwd"] ?? ""
        let apiURL = URL(string: "https://www.123pan.com/api/share/get?limit=1000&next=0&orderBy=share_id&orderDirection=desc&shareKey=\(key)&SharePwd=\(pwd.formEncoded)&ParentFileId=\(parentID)&Page=1")!
        let json = try await PanExtractor.jsonPost(url: apiURL, body: [:], headers: headers)
        guard let data = json["data"] as? [String: Any],
              let list = data["InfoList"] as? [[String: Any]] else {
            let message = json["message"] as? String
            throw ExtractError.message("123云盘解析失败：\(message ?? "提取码不对或链接已失效")")
        }
        return list.map { item in
            PanFile(
                id: "\((item["FileId"] as? NSNumber)?.int64Value ?? 0)",
                name: (item["FileName"] as? String) ?? "未命名",
                sizeBytes: (item["Size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: ((item["Type"] as? NSNumber)?.intValue ?? 0) == 1,
                token: "\((item["Etag"] as? String) ?? "")|\((item["S3KeyFlag"] as? String) ?? "")",
                parentID: parentID
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let parts = file.token.split(separator: "|", maxSplits: 1).map(String.init)
        let apiURL = URL(string: "https://www.123pan.com/api/share/download/info")!
        let json = try await PanExtractor.jsonPost(
            url: apiURL,
            body: [
                "Etag": parts.first ?? "",
                "FileID": Int64(file.id) ?? 0,
                "S3keyFlag": parts.count > 1 ? parts[1] : "",
                "ShareKey": share.session["share_key"] ?? "",
                "Size": file.sizeBytes
            ],
            headers: headers)
        guard let data = json["data"] as? [String: Any],
              let raw = data["DownloadURL"] as? String,
              let url = URL(string: raw) else {
            let message = json["message"] as? String
            throw ExtractError.message("123云盘没给下载地址：\(message ?? "大文件可能需要登录123账号")")
        }
        return (url, headers)
    }
}

/// 蓝奏云 share page scraping (single file / password file).
enum LanzouPan {
    static func firstMatch(_ pattern: String, in text: String, group: Int = 1) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              group < match.numberOfRanges,
              let range = Range(match.range(at: group), in: text) else {
            return nil
        }
        return String(text[range])
    }

    static var headers: [String: String] {
        ["Referer": "https://www.lanzou.com/", "User-Agent": HTTP.desktopUA]
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        let (data, _) = try await HTTP.data(for: url, headers: headers)
        let html = String(decoding: data, as: UTF8.self)
        var name = "蓝奏云文件"
        if let title = firstMatch("<title>([^<]+)</title>", in: html, group: 1) {
            name = title.replacingOccurrences(of: " - 蓝奏云", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        var size: Int64 = 0
        if let sizeText = firstMatch("文件大小：</span>([^<]+)", in: html, group: 1) {
            size = parseSize(sizeText)
        }
        let file = PanFile(id: url.absoluteString, name: name, sizeBytes: size, isFolder: false)
        return PanShare(
            sourceName: "蓝奏云", title: name, pageURL: url,
            files: [file], session: ["pwd": passcode])
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let pageURL = share.pageURL
        let host = pageURL.host ?? "www.lanzou.com"
        let (data, _) = try await HTTP.data(for: pageURL, headers: headers)
        var html = String(decoding: data, as: UTF8.self)
        // Non-password files hide the real page in an iframe.
        if let iframe = firstMatch("src=\"(/[^\"]+)\"[^>]*name=\"n_down\"", in: html, group: 1)
            ?? firstMatch("<iframe[^>]+src=\"([^\"]+)\"", in: html, group: 1) {
            let iframeURL = iframe.hasPrefix("http")
                ? URL(string: iframe)!
                : URL(string: "https://\(host)\(iframe)")!
            let (iframeData, _) = try await HTTP.data(for: iframeURL, headers: headers)
            html = String(decoding: iframeData, as: UTF8.self)
        }
        guard let sign = firstMatch("'sign':'([^']+)'", in: html, group: 1)
            ?? firstMatch("var sign = '([^']+)'", in: html, group: 1)
            ?? firstMatch("sign = '([^']+)'", in: html, group: 1) else {
            throw ExtractError.message("蓝奏云解析失败，链接可能已失效")
        }
        var bodyText = "action=downprocess&sign=\(sign)&ves=1"
        let pwd = share.session["pwd"] ?? ""
        if !pwd.isEmpty {
            bodyText += "&p=\(pwd)"
        }
        let apiURL = URL(string: "https://\(host)/ajaxm.php")!
        var requestHeaders = headers
        requestHeaders["Referer"] = pageURL.absoluteString
        let (responseData, _) = try await HTTP.post(
            for: apiURL, body: Data(bodyText.utf8),
            contentType: "application/x-www-form-urlencoded",
            headers: requestHeaders)
        guard let json = HTTP.jsonObject(responseData),
              let dom = json["dom"] as? String,
              let path = json["url"] as? String,
              let url = URL(string: "\(dom)/file/\(path)") else {
            let message = HTTP.jsonObject(responseData)?["inf"] as? String
            throw ExtractError.message("蓝奏云没给下载地址：\(message ?? "提取码不对或链接已失效")")
        }
        return (url, requestHeaders)
    }

    private static func parseSize(_ text: String) -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let number = Double(trimmed.filter { $0.isNumber || $0 == "." }) ?? 0
        if trimmed.contains("G") { return Int64(number * 1024 * 1024 * 1024) }
        if trimmed.contains("M") { return Int64(number * 1024 * 1024) }
        if trimmed.contains("K") { return Int64(number * 1024) }
        return Int64(number)
    }
}

/// UC网盘 share API (same family as Quark).
enum UCPan {
    static var headers: [String: String] {
        PanCookies.applying(
            ["Referer": "https://drive.uc.cn/", "User-Agent": QuarkPan.electronUA],
            platform: .uc)
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        let parts = url.path.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "s"), index + 1 < parts.count else {
            throw ExtractError.message("UC网盘链接不对")
        }
        let pwdID = parts[index + 1]
        let tokenURL = URL(string: "https://drive.uc.cn/1/clouddrive/share/sharepage/token?pr=UCBrowser&fr=pc")!
        let tokenJSON = try await PanExtractor.jsonPost(
            url: tokenURL,
            body: ["pwd_id": pwdID, "passcode": passcode],
            headers: headers)
        guard let data = tokenJSON["data"] as? [String: Any],
              let stoken = data["stoken"] as? String else {
            let message = tokenJSON["message"] as? String
            throw ExtractError.message("UC网盘解析失败：\(message ?? "提取码不对或链接已失效")")
        }
        var share = PanShare(
            sourceName: "UC网盘", title: (data["title"] as? String) ?? "UC分享",
            pageURL: url, files: [],
            session: ["pwd_id": pwdID, "stoken": stoken])
        let files = try await list(share: share, parentID: "0")
        share = PanShare(
            sourceName: share.sourceName, title: share.title,
            pageURL: url, files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        let pwdID = share.session["pwd_id"] ?? ""
        let stoken = share.session["stoken"] ?? ""
        let encodedToken = stoken.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? stoken
        let listURL = URL(string: "https://drive.uc.cn/1/clouddrive/share/sharepage/detail?pr=UCBrowser&fr=pc&pwd_id=\(pwdID)&stoken=\(encodedToken)&pdir_fid=\(parentID)&force=0&_page=1&_size=1000&_fetch_banner=0&_fetch_share=0&_fetch_total=1&_sort=file_type:asc,file_name:asc")!
        let (data, _) = try await HTTP.data(for: listURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let payload = json["data"] as? [String: Any],
              let list = payload["list"] as? [[String: Any]] else {
            throw ExtractError.message("UC网盘文件列表获取失败，稍后再试")
        }
        return list.map { item in
            PanFile(
                id: (item["fid"] as? String) ?? UUID().uuidString,
                name: (item["file_name"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["dir"] as? Bool) ?? ((item["file_type"] as? Int) == 0),
                token: (item["share_fid_token"] as? String) ?? "",
                parentID: parentID
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let apiURL = URL(string: "https://drive.uc.cn/1/clouddrive/file/download?pr=UCBrowser&fr=pc")!
        let json = try await PanExtractor.jsonPost(
            url: apiURL,
            body: [
                "fids": [file.id],
                "fids_token": [file.token],
                "pwd_id": share.session["pwd_id"] ?? "",
                "stoken": share.session["stoken"] ?? "",
                "speedup_session": "",
                "token": ""
            ],
            headers: headers)
        guard let list = json["data"] as? [[String: Any]],
              let raw = list.first?["download_url"] as? String,
              let url = URL(string: raw) else {
            let message = json["message"] as? String
            throw ExtractError.message("UC网盘没给下载地址：\(message ?? "可能需要登录UC账号")")
        }
        return (url, headers)
    }
}


/// Measures a download route's speed by pulling the first chunk.
enum SpeedProbe {
    /// Bytes per second for the first ~1MB, nil when unreachable.
    static func measure(url: URL, headers: [String: String]) async -> Double? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.setValue("bytes=0-1048575", forHTTPHeaderField: "Range")
        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode), !data.isEmpty else {
                return nil
            }
            let elapsed = Date().timeIntervalSince(start)
            guard elapsed > 0.05 else { return nil }
            return Double(min(data.count, 1_048_576)) / elapsed
        } catch {
            return nil
        }
    }
}

/// 天翼云盘 share API.
enum TianyiPan {
    static var headers: [String: String] {
        PanCookies.applying(
            ["Referer": "https://cloud.189.cn/",
             "User-Agent": HTTP.desktopUA,
             "Accept": "application/json;charset=UTF-8"],
            platform: .tianyi)
    }

    static func shareCode(from url: URL) -> String? {
        if let query = url.query,
           let range = query.range(of: "code=") {
            let rest = query[range.upperBound...]
            return String(rest.split(separator: "&").first ?? "")
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "t"), index + 1 < parts.count {
            return parts[index + 1]
        }
        return parts.last
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard let code = shareCode(from: url) else {
            throw ExtractError.message("天翼云盘链接不对")
        }
        let infoURL = URL(string: "https://cloud.189.cn/api/open/share/getShareInfoByCodeV2.action?shareCode=\(code)&accessCode=\(passcode.formEncoded)")!
        let (data, _) = try await HTTP.data(for: infoURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              (json["res_code"] as? Int) == 0,
              let shareID = json["shareId"] as? NSNumber else {
            let message = HTTP.jsonObject(data)?["res_message"] as? String
            throw ExtractError.message("天翼云盘解析失败：\(message ?? "提取码不对或链接已失效")")
        }
        var share = PanShare(
            sourceName: "天翼云盘",
            title: (json["fileName"] as? String) ?? "天翼分享",
            pageURL: url, files: [],
            session: ["share_id": "\(shareID.int64Value)", "pwd": passcode,
                      "root_id": "\((json["fileId"] as? NSNumber)?.int64Value ?? 0)",
                      "root_name": (json["fileName"] as? String) ?? "天翼分享",
                      "root_size": "\((json["fileSize"] as? NSNumber)?.int64Value ?? 0)",
                      "root_folder": ((json["isFolder"] as? Bool) ?? false) ? "1" : "0"])
        let files: [PanFile]
        if share.session["root_folder"] == "1" {
            files = try await list(share: share, parentID: share.session["root_id"] ?? "0")
        } else {
            files = [PanFile(
                id: share.session["root_id"] ?? "0",
                name: share.session["root_name"] ?? "天翼文件",
                sizeBytes: Int64(share.session["root_size"] ?? "0") ?? 0,
                isFolder: false)]
        }
        share = PanShare(
            sourceName: share.sourceName, title: share.title,
            pageURL: url, files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        let shareID = share.session["share_id"] ?? ""
        let pwd = share.session["pwd"] ?? ""
        let listURL = URL(string: "https://cloud.189.cn/api/open/share/listShareDir.action?shareId=\(shareID)&fileId=\(parentID)&accessCode=\(pwd.formEncoded)&isFolder=true&orderBy=lastOpTime&order=DESC&pageNum=1&pageSize=1000")!
        let (data, _) = try await HTTP.data(for: listURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let fileListAO = json["fileListAO"] as? [String: Any],
              let list = fileListAO["fileList"] as? [[String: Any]] else {
            throw ExtractError.message("天翼云盘文件列表获取失败，稍后再试")
        }
        return list.map { item in
            PanFile(
                id: "\((item["id"] as? NSNumber)?.int64Value ?? 0)",
                name: (item["name"] as? String) ?? "未命名",
                sizeBytes: (item["size"] as? NSNumber)?.int64Value ?? 0,
                isFolder: (item["isFolder"] as? Bool) ?? false,
                parentID: parentID
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let shareID = share.session["share_id"] ?? ""
        let pwd = share.session["pwd"] ?? ""
        let apiURL = URL(string: "https://cloud.189.cn/api/open/share/getShareDownloadUrl.action?fileId=\(file.id)&shareId=\(shareID)&accessCode=\(pwd.formEncoded)")!
        let (data, _) = try await HTTP.data(for: apiURL, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let raw = json["fileDownloadUrl"] as? String,
              let url = URL(string: raw) else {
            let message = HTTP.jsonObject(data)?["res_message"] as? String
            throw ExtractError.message("天翼云盘没给下载地址：\(message ?? "稍后再试")")
        }
        return (url, headers)
    }
}

/// 城通网盘 share page + webapi.
enum CtfilePan {
    static var headers: [String: String] {
        ["Referer": "https://www.ctfile.com/", "User-Agent": HTTP.desktopUA]
    }

    /// ctfile links look like /f/{uid}-{fid}-{chk} or /file/{uid}-{fid}-{chk}
    static func parts(from url: URL) -> (uid: String, fid: String, chk: String)? {
        let segments = url.path.split(separator: "/").map(String.init)
        guard let last = segments.last else { return nil }
        let pieces = last.split(separator: "-").map(String.init)
        guard pieces.count >= 3 else { return nil }
        return (pieces[0], pieces[1], pieces[2])
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard let parts = parts(from: url) else {
            throw ExtractError.message("城通网盘链接不对")
        }
        let (data, _) = try await HTTP.data(for: url, headers: headers)
        let html = String(decoding: data, as: UTF8.self)
        var name = "城通文件"
        if let title = LanzouPan.firstMatch("<title>([^<]+)</title>", in: html) {
            name = title.replacingOccurrences(of: " - 城通网盘", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        let file = PanFile(
            id: parts.fid, name: name, sizeBytes: 0, isFolder: false,
            token: "\(parts.uid)|\(parts.chk)")
        return PanShare(
            sourceName: "城通网盘", title: name, pageURL: url,
            files: [file], session: ["pwd": passcode])
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let pieces = file.token.split(separator: "|").map(String.init)
        let uid = pieces.first ?? ""
        let chk = pieces.count > 1 ? pieces[1] : ""
        let pwd = share.session["pwd"] ?? ""
        var apiText = "https://webapi.ctfile.com/get_file_url.php?uid=\(uid)&fid=\(file.id)&file_chk=\(chk)&app=0&acheck=1&rd=\(Int(Date().timeIntervalSince1970))"
        if !pwd.isEmpty {
            apiText += "&passcode=\(pwd)"
        }
        let (data, _) = try await HTTP.data(for: URL(string: apiText)!, headers: headers)
        guard let json = HTTP.jsonObject(data),
              (json["code"] as? Int) == 200,
              let raw = json["downurl"] as? String,
              let url = URL(string: raw) else {
            let message = HTTP.jsonObject(data)?["message"] as? String
            throw ExtractError.message("城通网盘没给下载地址：\(message ?? "提取码不对或链接已失效")")
        }
        return (url, headers)
    }
}

/// 迅雷云盘 share API. Needs the captcha/access tokens captured during
/// in-app web login (stored in UserDefaults by PanLoginView).
enum XunleiPan {
    static var headers: [String: String] {
        var result = [
            "Referer": "https://pan.xunlei.com/",
            "User-Agent": HTTP.desktopUA,
            "x-client-id": "Xqp0kJBXWhwaTpB6",
            "x-device-id": "0123456789abcdef0123456789abcdef",
        ]
        if let captcha = UserDefaults.standard.string(forKey: "xunleiCaptchaToken"),
           !captcha.isEmpty {
            // Stored value may be JSON like {"token":"..."} or a raw token.
            if let data = captcha.data(using: .utf8),
               let json = HTTP.jsonObject(data),
               let token = json["token"] as? String {
                result["x-captcha-token"] = token
            } else {
                result["x-captcha-token"] = captcha
            }
        }
        if let access = UserDefaults.standard.string(forKey: "xunleiAccessToken"),
           !access.isEmpty {
            result["Authorization"] = "Bearer \(access)"
        }
        if let cookie = UserDefaults.standard.string(forKey: "xunleiCookie"),
           !cookie.isEmpty {
            result["Cookie"] = cookie
        }
        return result
    }

    static func shareID(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "s"), index + 1 < parts.count {
            return parts[index + 1]
        }
        return parts.last
    }

    static func parse(url: URL, passcode: String) async throws -> PanShare {
        guard UserDefaults.standard.string(forKey: "xunleiCaptchaToken") != nil else {
            throw ExtractError.message("迅雷要先登录：去设置 → 网盘账号登录 → 迅雷云盘 → 网页登录，登录后再回来解析")
        }
        guard let id = shareID(from: url) else {
            throw ExtractError.message("迅雷链接不对")
        }
        var share = PanShare(
            sourceName: "迅雷云盘", title: "迅雷分享", pageURL: url,
            files: [], session: ["share_id": id, "pwd": passcode])
        let files = try await list(share: share, parentID: "")
        share = PanShare(
            sourceName: share.sourceName,
            title: files.first?.name ?? "迅雷分享",
            pageURL: url, files: files, session: share.session)
        return share
    }

    static func list(share: PanShare, parentID: String) async throws -> [PanFile] {
        let id = share.session["share_id"] ?? ""
        let pwd = share.session["pwd"] ?? ""
        var apiText = "https://api-pan.xunlei.com/drive/v1/share?share_id=\(id)&pass_code=\(pwd.formEncoded)&limit=1000&pass_code_token=&page_token=&thumbnail_size=SIZE_SMALL"
        if !parentID.isEmpty {
            apiText += "&parent_id=\(parentID)"
        }
        let (data, _) = try await HTTP.data(for: URL(string: apiText)!, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let files = json["files"] as? [[String: Any]] else {
            let message = HTTP.jsonObject(data)?["error_description"] as? String
                ?? HTTP.jsonObject(data)?["error"] as? String
            throw ExtractError.message("迅雷解析失败：\(message ?? "登录可能过期，去设置重新网页登录")")
        }
        return files.map { item in
            PanFile(
                id: (item["id"] as? String) ?? "",
                name: (item["name"] as? String) ?? "未命名",
                sizeBytes: Int64((item["size"] as? String) ?? "0") ?? 0,
                isFolder: ((item["kind"] as? String) ?? "").contains("folder"),
                parentID: parentID
            )
        }
    }

    static func download(share: PanShare, file: PanFile) async throws -> (URL, [String: String]) {
        let id = share.session["share_id"] ?? ""
        let pwd = share.session["pwd"] ?? ""
        let apiText = "https://api-pan.xunlei.com/drive/v1/share/detail?share_id=\(id)&pass_code=\(pwd.formEncoded)&file_id=\(file.id)"
        let (data, _) = try await HTTP.data(for: URL(string: apiText)!, headers: headers)
        guard let json = HTTP.jsonObject(data),
              let raw = (json["web_content_link"] as? String)
                ?? ((json["medias"] as? [[String: Any]])?.first?["link"] as? [String: Any])?["url"] as? String,
              let url = URL(string: raw) else {
            let message = HTTP.jsonObject(data)?["error_description"] as? String
            throw ExtractError.message("迅雷没给下载地址：\(message ?? "登录可能过期，去设置重新网页登录")")
        }
        return (url, headers)
    }
}
