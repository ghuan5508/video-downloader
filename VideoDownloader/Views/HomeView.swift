import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted by History when the user taps an entry to parse it again.
    static let vdParseLink = Notification.Name("vdParseLink")
}

struct SniffRequest: Identifiable {
    let id = UUID()
    let url: URL
}

struct HomeView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Environment(\.scenePhase) private var scenePhase
    @Binding var selectedTab: Int

    @State private var input: String = ""
    @State private var isParsing = false
    @State private var parseTask: Task<Void, Never>? = nil
    @State private var result: VideoInfo? = nil
    @State private var sniffRequest: SniffRequest? = nil
    @State private var alertMessage: String? = nil
    @State private var clipboardHasLink = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    if clipboardHasLink && input.isEmpty {
                        clipboardBanner
                    }
                    inputCard
                    supportCard
                    tipsCard
                    if !manager.history.isEmpty {
                        recentCard
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("万能下载")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $result) { info in
            ParseResultView(info: info, selectedTab: $selectedTab)
        }
        .sheet(item: $sniffRequest) { request in
            SnifferView(initialURL: request.url, selectedTab: $selectedTab)
        }
        .alert("提示", isPresented: alertBinding) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onAppear { checkClipboard() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { checkClipboard() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vdParseLink)) { note in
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

    // MARK: - Cards

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 44))
                .foregroundColor(.white)
            VStack(alignment: .leading, spacing: 4) {
                Text("粘贴链接，选清晰度，直接下载")
                    .font(.headline)
                    .foregroundColor(.white)
                Text("B站 · 抖音 · 小红书 · 快手 · 微博 · X · TikTok")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [.indigo, .purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(18)
    }

    private var clipboardBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard")
                .foregroundColor(.purple)
            Text("剪贴板里好像有链接")
                .font(.subheadline)
            Spacer()
            PasteButton(payloadType: String.self) { strings in
                if let text = strings.first {
                    input = text
                }
            }
            .labelStyle(.titleOnly)
            .buttonBorderShape(.capsule)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private var inputCard: some View {
        VStack(spacing: 12) {
            TextField("粘贴视频链接，分享文案也可以", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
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
                    } label: {
                        Label("清空", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }

                Spacer()

                if isParsing {
                    Button(role: .destructive) {
                        parseTask?.cancel()
                        isParsing = false
                    } label: {
                        Text("取消")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }

                Button {
                    parse()
                } label: {
                    if isParsing {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(.white)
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

    private var supportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("支持范围")
                .font(.headline)
            HStack(spacing: 8) {
                chip("B站")
                chip("抖音")
                chip("小红书")
                chip("快手")
                chip("微博")
            }
            HStack(spacing: 8) {
                chip("X")
                chip("YouTube")
                chip("TikTok")
                chip("视频直链")
                chip("任意网站嗅探")
            }
            Text("其他网站会打开内置浏览器，播放视频后自动检测资源。TikTok / YouTube 需要开代理。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.purple.opacity(0.12))
            .foregroundColor(.purple)
            .cornerRadius(999)
    }

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("使用提示")
                .font(.headline)
            tipRow(icon: "1.circle.fill", text: "在各平台点分享，复制链接，回来粘贴解析")
            tipRow(icon: "2.circle.fill", text: "选好清晰度点下载，完成后自动存到相册")
            tipRow(icon: "3.circle.fill", text: "下载时请保持 App 打开，切后台太久会暂停")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    private func tipRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(.purple)
            Text(text)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
        }
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近解析")
                .font(.headline)
            ForEach(manager.history.filter { $0.kind != "pan" }.prefix(3)) { entry in
                Button {
                    input = entry.pageURLString
                    parse()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.rectangle.fill")
                            .foregroundColor(.purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.subheadline)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(entry.sourceName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                if entry.id != manager.history.filter { $0.kind != "pan" }.prefix(3).last?.id {
                    Divider()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(18)
    }

    // MARK: - Actions

    private func checkClipboard() {
        UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { result in
            DispatchQueue.main.async {
                if case .success(let patterns) = result {
                    clipboardHasLink = patterns.contains(.probableWebURL)
                }
            }
        }
    }

    @MainActor
    private func parse() {
        let url: URL
        do {
            url = try LinkParser.validate(input)
        } catch {
            alertMessage = error.localizedDescription
            return
        }
        if LinkParser.platform(for: url) == .web {
            sniffRequest = SniffRequest(url: url)
            return
        }
        isParsing = true
        parseTask = Task { @MainActor in
            do {
                let info = try await Extractor.extract(url: url)
                if Task.isCancelled { return }
                isParsing = false
                manager.recordHistory(info: info)
                result = info
            } catch let error as ExtractError {
                if Task.isCancelled { return }
                isParsing = false
                if case .needsWebSniff(let sniffURL) = error {
                    sniffRequest = SniffRequest(url: sniffURL)
                } else {
                    alertMessage = error.errorDescription
                }
            } catch {
                if Task.isCancelled { return }
                isParsing = false
                alertMessage = "解析失败：\(error.localizedDescription)"
            }
        }
    }
}
