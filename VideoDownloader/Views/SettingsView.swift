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
    @AppStorage("xunleiCookie") private var xunleiCookie = ""
    @AppStorage("tianyiCookie") private var tianyiCookie = ""
    @State private var panAccountExpanded = false
    @State private var downloadsSize: Int64 = 0
    @State private var showClearDownloads = false
    @State private var showClearHistory = false
    @State private var showExtensionGuide = false
    @State private var loginPlatform: PanPlatform?

    var body: some View {
        NavigationStack {
            Form {
                Section("视频") {
                    Toggle("下载完成保存到相册", isOn: $saveToPhotos)
                    Button {
                        showExtensionGuide = true
                    } label: {
                        Label("安装 Safari 浏览器扩展", systemImage: "puzzlepiece.extension.fill")
                    }
                    Text("关掉保存到相册后文件只保留在 App 里，可在下载列表点分享导出。Safari 扩展装好后，在 Safari 打开视频或网盘页面点扩展图标，就能把链接发回万能下载解析。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("网盘") {
                    Picker("下载线程数", selection: $maxThreads) {
                        ForEach([16, 32, 64, 128, 256, 512, 1000], id: \.self) { count in
                            Text("\(count) 线程").tag(count)
                        }
                    }
                    Toggle("下载完成弹窗提醒路径", isOn: pathNoticeBinding)
                    DisclosureGroup("网盘账号登录", isExpanded: $panAccountExpanded) {
                        accountGroup(.quark, cookie: $quarkCookie)
                        accountGroup(.baidu, cookie: $baiduCookie)
                        accountGroup(.ali, cookie: $aliCookie)
                        accountGroup(.uc, cookie: $ucCookie)
                        accountGroup(.pan123, cookie: $pan123Cookie)
                        accountGroup(.xunlei, cookie: $xunleiCookie)
                        accountGroup(.tianyi, cookie: $tianyiCookie)
                    }
                    Text("线程越多峰值可能越高，但网盘可能掐连接导致波动、失败和发热。点每个网盘展开就能网页登录，登录信息只存在这台手机的 App 里，不会上传；不登录也能用，只是按游客权限下载。")
                        .font(.caption)
                        .foregroundColor(.secondary)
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
                    case .xunlei: xunleiCookie = cookie
                    case .tianyi: tianyiCookie = cookie
                    case .lanzou, .ctfile, .yidong, .guangya, .unknown: break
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

    private var pathNoticeBinding: Binding<Bool> {
        Binding(
            get: { !UserDefaults.standard.bool(forKey: "hidePanPathNotice") },
            set: { UserDefaults.standard.set(!$0, forKey: "hidePanPathNotice") }
        )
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

    /// One platform: web-login button and manual cookie in the same place.
    private func accountGroup(_ platform: PanPlatform, cookie: Binding<String>) -> some View {
        DisclosureGroup {
            Button {
                loginPlatform = platform
            } label: {
                Label(cookie.wrappedValue.isEmpty ? "网页登录" : "重新网页登录",
                      systemImage: "safari")
            }
            cookieField("Cookie（网页登录后自动填，也可手动粘贴）", text: cookie)
        } label: {
            HStack {
                Text(platform.displayName)
                Spacer()
                Text(cookie.wrappedValue.isEmpty ? "未登录" : "已登录")
                    .font(.caption)
                    .foregroundColor(cookie.wrappedValue.isEmpty ? .secondary : .green)
            }
        }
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
