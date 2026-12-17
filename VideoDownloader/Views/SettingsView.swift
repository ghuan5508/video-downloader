import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var manager: DownloadManager
    @AppStorage("saveToPhotos") private var saveToPhotos = true
    @AppStorage("maxThreads") private var maxThreads = 128
    @AppStorage("baiduCookie") private var baiduCookie = ""
    @AppStorage("quarkCookie") private var quarkCookie = ""
    @AppStorage("aliCookie") private var aliCookie = ""
    @AppStorage("ucCookie") private var ucCookie = ""
    @AppStorage("pan123Cookie") private var pan123Cookie = ""
    @State private var panAccountExpanded = false
    @State private var downloadsSize: Int64 = 0
    @State private var showClearDownloads = false
    @State private var showClearHistory = false
    @State private var showExtensionGuide = false
    @State private var loginPlatform: PanPlatform?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("下载完成保存到相册", isOn: $saveToPhotos)
                    Picker("下载线程数", selection: $maxThreads) {
                        ForEach([16, 32, 64, 128, 256, 512, 1000], id: \.self) { count in
                            Text("\(count) 线程").tag(count)
                        }
                    }
                    Text("线程越多峰值可能越高，但网盘可能掐连接导致波动、失败和发热。文件较小时实际线程数会按文件大小自动减少。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    Text("下载")
                } footer: {
                    Text("关掉后文件只保留在 App 里，可在下载列表点分享导出。ts 等相册不支持的格式也会保留在 App 里。")
                }

                Section {
                    Button {
                        showExtensionGuide = true
                    } label: {
                        Label("安装 Safari 浏览器扩展", systemImage: "puzzlepiece.extension.fill")
                    }
                } header: {
                    Text("浏览器扩展")
                } footer: {
                    Text("装好后在 Safari 打开视频或网盘页面，点地址栏的扩展图标，就能把链接发回万能下载解析。")
                }

                Section("存储") {
                    HStack {
                        Text("已下载文件占用")
                        Spacer()
                        Text(Helpers.formatBytes(downloadsSize))
                            .foregroundColor(.secondary)
                    }
                    Button("清除已完成任务与文件", role: .destructive) {
                        showClearDownloads = true
                    }
                    Button("清除解析历史", role: .destructive) {
                        showClearHistory = true
                    }
                }

                Section {
                    DisclosureGroup("网盘账号登录", isExpanded: $panAccountExpanded) {
                        loginRow(.quark, cookie: quarkCookie)
                        loginRow(.baidu, cookie: baiduCookie)
                        loginRow(.uc, cookie: ucCookie)
                        loginRow(.pan123, cookie: pan123Cookie)
                        DisclosureGroup("手动填写 Cookie（一般不用）") {
                            cookieField("夸克 Cookie", text: $quarkCookie)
                            cookieField("百度 Cookie", text: $baiduCookie)
                            cookieField("阿里云盘 Cookie", text: $aliCookie)
                            cookieField("UC Cookie", text: $ucCookie)
                            cookieField("123 Cookie", text: $pan123Cookie)
                        }
                        .font(.subheadline)
                    }
                } footer: {
                    Text("不用电脑：点上面的登录，在官方页面用手机号或扫码登录一次，App 会自动记住登录状态，之后网盘下载按你的账号权限跑。百度 SVIP 满速，非会员依然限速；夸克免费账号也能下。登录信息只存在这台手机的 App 里，不会上传。不登录也能用，只是按游客权限下载，大文件可能被拦。")
                }

                Section("支持范围") {
                    supportRow("B站", detail: "清晰度可选，未登录最高约 1080P", ok: true)
                    supportRow("抖音", detail: "分享链接，无水印 1080P / 720P", ok: true)
                    supportRow("小红书", detail: "分享链接，链接过期需重新分享", ok: true)
                    supportRow("快手", detail: "分享链接，原画无水印", ok: true)
                    supportRow("微博", detail: "视频微博，高清 / 标清", ok: true)
                    supportRow("X", detail: "公开帖子视频，清晰度可选", ok: true)
                    supportRow("TikTok", detail: "需要能打开 TikTok 的网络", ok: true)
                    supportRow("YouTube", detail: "需要代理，最高 1080P，自动合并声音", ok: true)
                    supportRow("百度网盘", detail: "分享链接解析，非会员限速是百度卡的", ok: true)
                    supportRow("夸克网盘", detail: "分享链接解析下载", ok: true)
                    supportRow("阿里云盘", detail: "分享链接解析下载", ok: true)
                    supportRow("123云盘", detail: "分享链接解析下载", ok: true)
                    supportRow("蓝奏云", detail: "分享链接解析下载", ok: true)
                    supportRow("UC网盘", detail: "分享链接解析下载", ok: true)
                    supportRow("天翼云盘", detail: "分享链接解析下载", ok: true)
                    supportRow("城通网盘", detail: "分享链接解析下载", ok: true)
                    supportRow("迅雷/移动/光鸭", detail: "分享需登录签名，暂未适配", ok: false)
                    supportRow("视频直链", detail: "mp4 / mov / m3u8 等", ok: true)
                    supportRow("任意网站", detail: "内置浏览器嗅探，加密流除外", ok: true)
                }

                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("1.0")
                            .foregroundColor(.secondary)
                    }
                    Text("仅供个人学习与自用，请尊重版权与各平台服务条款，不要下载无权保存的内容。平台接口改版时某个站可能暂时解析不了，更新 App 即可。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .onAppear { refreshSize() }
            .sheet(isPresented: $showExtensionGuide) {
                extensionGuide
            }
            .sheet(item: $loginPlatform) { platform in
                PanLoginView(platform: platform) { cookie in
                    switch platform {
                    case .quark: quarkCookie = cookie
                    case .baidu: baiduCookie = cookie
                    case .ali: aliCookie = cookie
                    case .uc: ucCookie = cookie
                    case .pan123: pan123Cookie = cookie
                    case .xunlei, .lanzou, .tianyi, .ctfile, .yidong, .guangya, .unknown: break
                    }
                }
            }
            .confirmationDialog("清除已完成任务与文件？",
                                isPresented: $showClearDownloads,
                                titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    manager.clearFinished()
                    refreshSize()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已存到相册的视频不受影响。")
            }
            .confirmationDialog("清除解析历史？",
                                isPresented: $showClearHistory,
                                titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    manager.clearHistory()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private var extensionGuide: some View {
        NavigationStack {
            List {
                Section("开启步骤") {
                    guideRow(step: "1", text: "点下面「去系统设置」，打开 iPhone 的设置")
                    guideRow(step: "2", text: "往下找到「Safari 浏览器」→「扩展」")
                    guideRow(step: "3", text: "点「万能下载」，把开关打开")
                    guideRow(step: "4", text: "允许它在所有网站上运行（选「始终允许」）")
                }
                Section("使用方法") {
                    guideRow(step: "1", text: "在 Safari 打开视频或网盘分享页面")
                    guideRow(step: "2", text: "点地址栏左边的拼图图标，选「万能下载」")
                    guideRow(step: "3", text: "点「获取链接并下载」，自动跳回本 App 解析")
                }
                Section {
                    Button("去系统设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                } footer: {
                    Text("iOS 不允许 App 直接替你装扩展，必须在系统设置里手动打开一次，之后一直能用。如果设置里找不到「万能下载」，说明签名时扩展被去掉了，用巨魔安装的版本不会有这个问题。")
                }
            }
            .navigationTitle("Safari 扩展")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExtensionGuide = false }
                }
            }
        }
    }

    private func guideRow(step: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(step)
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Color.purple)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    private func loginRow(_ platform: PanPlatform, cookie: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(platform.displayName)
                Text(cookie.isEmpty ? "未登录，按游客权限下载" : "已登录，按账号权限下载")
                    .font(.caption)
                    .foregroundColor(cookie.isEmpty ? .secondary : .green)
            }
            Spacer()
            Button(cookie.isEmpty ? "登录" : "重新登录") {
                loginPlatform = platform
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 2)
    }

    private func cookieField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
            TextField("未填写", text: text, axis: .vertical)
                .lineLimit(1...3)
                .font(.caption.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
        }
        .padding(.vertical, 2)
    }

    private func supportRow(_ name: String, detail: String, ok: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(ok ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
    }

    private func refreshSize() {
        let dir = Helpers.downloadsDirectory
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in enumerator {
                if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    total += Int64(size)
                }
            }
        }
        downloadsSize = total
    }
}
