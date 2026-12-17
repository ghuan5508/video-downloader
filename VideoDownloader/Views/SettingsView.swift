import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var manager: DownloadManager
    @AppStorage("saveToPhotos") private var saveToPhotos = true
    @State private var downloadsSize: Int64 = 0
    @State private var showClearDownloads = false
    @State private var showClearHistory = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("下载完成保存到相册", isOn: $saveToPhotos)
                } header: {
                    Text("下载")
                } footer: {
                    Text("关掉后文件只保留在 App 里，可在下载列表点分享导出。ts 等相册不支持的格式也会保留在 App 里。")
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

                Section("支持范围") {
                    supportRow("B站", detail: "清晰度可选，未登录最高约 1080P", ok: true)
                    supportRow("抖音", detail: "分享链接，无水印 1080P / 720P", ok: true)
                    supportRow("小红书", detail: "分享链接，链接过期需重新分享", ok: true)
                    supportRow("快手", detail: "分享链接，原画无水印", ok: true)
                    supportRow("微博", detail: "视频微博，高清 / 标清", ok: true)
                    supportRow("X", detail: "公开帖子视频，清晰度可选", ok: true)
                    supportRow("TikTok", detail: "需要能打开 TikTok 的网络", ok: true)
                    supportRow("YouTube", detail: "需要代理，最高 1080P，自动合并声音", ok: true)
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
        if let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for file in files {
                if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    total += Int64(size)
                }
            }
        }
        downloadsSize = total
    }
}
