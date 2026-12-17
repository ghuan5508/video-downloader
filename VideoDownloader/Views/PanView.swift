import SwiftUI

extension Notification.Name {
    /// Posted by History / Safari extension to parse a pan link.
    static let vdParsePan = Notification.Name("vdParsePan")
}

struct PanView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Binding var selectedTab: Int

    @State private var input: String = ""
    @State private var passcode: String = ""
    @State private var isParsing = false
    @State private var share: PanShare? = nil
    @State private var folderStack: [(title: String, files: [PanFile])] = []
    @State private var downloadingID: String? = nil
    @State private var alertMessage: String? = nil

    private var currentFiles: [PanFile] {
        folderStack.last?.files ?? share?.files ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    inputCard
                    if let share {
                        filesCard(share)
                    }
                    tipsCard
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("网盘下载")
            .navigationBarTitleDisplayMode(.inline)
        }
        .alert("提示", isPresented: alertBinding) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .vdParsePan)) { note in
            if let link = note.object as? String {
                input = link
                parse()
            }
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "externaldrive.fill.badge.icloud")
                .font(.system(size: 40))
                .foregroundColor(.white)
            VStack(alignment: .leading, spacing: 4) {
                Text("粘贴网盘分享链接，选文件下载")
                    .font(.headline)
                    .foregroundColor(.white)
                Text("百度 · 夸克 · 阿里 · 123 · 蓝奏 · UC · 天翼 · 城通")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [.blue, .indigo],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(18)
    }

    private var inputCard: some View {
        VStack(spacing: 12) {
            TextField("粘贴网盘分享链接，分享文案也可以", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(12)

            TextField("提取码（没有就不填）", text: $passcode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(12)

            HStack(spacing: 10) {
                PasteButton(payloadType: String.self) { strings in
                    if let text = strings.first {
                        input = text
                    }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)

                if !input.isEmpty {
                    Button {
                        input = ""
                        passcode = ""
                    } label: {
                        Label("清空", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }

                Spacer()

                Button {
                    parse()
                } label: {
                    if isParsing {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("解析中")
                        }
                        .frame(minWidth: 86)
                    } else {
                        Label("解析", systemImage: "magnifyingglass")
                            .frame(minWidth: 86)
                    }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(isParsing || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    private func filesCard(_ share: PanShare) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(share.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(folderStack.isEmpty
                         ? "\(share.sourceName) · 共 \(currentFiles.count) 项"
                         : folderStack.map { $0.title }.joined(separator: " / "))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if !folderStack.isEmpty {
                    Button("返回上级") {
                        folderStack.removeLast()
                    }
                    .font(.subheadline)
                }
            }

            if currentFiles.isEmpty {
                Text("这个分享里没有文件")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                ForEach(currentFiles) { file in
                    fileRow(share: share, file: file)
                    if file.id != currentFiles.last?.id {
                        Divider()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    private func fileRow(share: PanShare, file: PanFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: file.isFolder ? "folder.fill" : iconName(for: file.name))
                .font(.title3)
                .foregroundColor(file.isFolder ? .orange : .purple)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.subheadline)
                    .lineLimit(2)
                if !file.isFolder {
                    Text(Helpers.formatBytes(file.sizeBytes))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if file.isFolder {
                Button("打开") {
                    openFolder(share: share, folder: file)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            } else {
                Button {
                    download(share: share, file: file)
                } label: {
                    if downloadingID == file.id {
                        ProgressView()
                    } else {
                        Label("下载", systemImage: "arrow.down")
                    }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(downloadingID != nil)
            }
        }
        .padding(.vertical, 2)
    }

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("说明")
                .font(.headline)
            Text("下载速度由网盘服务器决定：百度非会员会被限速，这是百度在服务器端卡的，任何软件都绕不过去，会员账号才跑得满。夸克、阿里一般不限速，但个别分享下载需要登录对应账号。")
                .font(.footnote)
                .foregroundColor(.secondary)
            Text("下载时请保持 App 打开，切后台太久会暂停；暂停后点继续可以断点续传。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    private func iconName(for name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "mov", "mkv", "avi", "webm", "flv", "ts", "m4v":
            return "film.fill"
        case "mp3", "flac", "wav", "m4a", "aac":
            return "music.note"
        case "jpg", "jpeg", "png", "gif", "heic", "webp":
            return "photo.fill"
        case "zip", "rar", "7z", "tar", "gz":
            return "archivebox.fill"
        case "pdf":
            return "doc.richtext.fill"
        default:
            return "doc.fill"
        }
    }

    private func parse() {
        guard let url = LinkParser.extractURL(from: input) else {
            alertMessage = "没找到链接，确认粘贴的是网盘分享链接"
            return
        }
        if passcode.isEmpty {
            passcode = extractPasscode(from: input) ?? ""
        }
        isParsing = true
        share = nil
        folderStack = []
        let code = passcode
        Task {
            do {
                let parsed = try await PanExtractor.parse(url: url, passcode: code)
                await MainActor.run {
                    share = parsed
                    isParsing = false
                    manager.recordPanHistory(
                        title: parsed.title,
                        sourceName: parsed.sourceName,
                        pageURL: parsed.pageURL)
                }
            } catch {
                await MainActor.run {
                    isParsing = false
                    alertMessage = (error as? ExtractError)?.errorDescription
                        ?? "解析失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func extractPasscode(from text: String) -> String? {
        let patterns = [
            #"(?:提取码|访问码|密码)[:：]?\s*([A-Za-z0-9]{4,8})"#,
            #"[?&]pwd=([A-Za-z0-9]{4,8})"#
        ]
        for pattern in patterns {
            if let code = BilibiliExtractor.firstMatch(pattern, in: text, group: 1) {
                return code
            }
        }
        return nil
    }

    private func openFolder(share: PanShare, folder: PanFile) {
        Task {
            do {
                let files = try await PanExtractor.listFolder(share: share, folder: folder)
                await MainActor.run {
                    folderStack.append((title: folder.name, files: files))
                }
            } catch {
                await MainActor.run {
                    alertMessage = (error as? ExtractError)?.errorDescription
                        ?? "打开文件夹失败"
                }
            }
        }
    }

    private func download(share: PanShare, file: PanFile) {
        downloadingID = file.id
        Task {
            do {
                // Collect every route, speed-test each, download via
                // the fastest one.
                let candidates = await PanExtractor.downloadCandidates(
                    share: share, file: file)
                guard !candidates.isEmpty else {
                    throw ExtractError.message("没拿到下载地址，稍后再试或先在设置里登录网盘账号")
                }
                var best = candidates[0]
                var bestSpeed: Double = -1
                if candidates.count > 1 {
                    for candidate in candidates {
                        let speed = await SpeedProbe.measure(
                            url: candidate.url, headers: candidate.headers) ?? 0
                        if speed > bestSpeed {
                            bestSpeed = speed
                            best = candidate
                        }
                    }
                }
                let (url, headers) = (best.url, best.headers)
                let routeLabel = bestSpeed > 0
                    ? "\(share.sourceName) · \(best.name) \(Helpers.formatBytes(Int64(bestSpeed)))/s"
                    : share.sourceName
                let ext = (file.name as NSString).pathExtension.lowercased()
                let format = VideoFormat(
                    qualityLabel: routeLabel,
                    url: url,
                    sizeBytes: file.sizeBytes > 0 ? file.sizeBytes : nil,
                    headers: headers,
                    isHLS: false,
                    fileExtension: ext.isEmpty ? "bin" : ext
                )
                let info = VideoInfo(
                    title: (file.name as NSString).deletingPathExtension,
                    coverURL: nil,
                    durationSeconds: nil,
                    author: nil,
                    sourceName: share.sourceName,
                    pageURL: share.pageURL,
                    formats: [format]
                )
                await MainActor.run {
                    downloadingID = nil
                    let subfolder = Helpers.panSubfolderName(sourceName: share.sourceName)
                    if let message = manager.add(info: info, format: format, subfolder: subfolder) {
                        alertMessage = message
                    } else {
                        selectedTab = 2
                    }
                }
            } catch {
                await MainActor.run {
                    downloadingID = nil
                    alertMessage = (error as? ExtractError)?.errorDescription
                        ?? "下载失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
