import SwiftUI

/// Built-in browser for arbitrary sites: play the video in the page,
/// detected media resources appear in the bottom panel for download.
struct SnifferView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Environment(\.dismiss) private var dismiss
    let initialURL: URL
    @Binding var selectedTab: Int

    @StateObject private var store = SnifferStore()
    @State private var reloadToken = 0
    @State private var goBackToken = 0
    @State private var goForwardToken = 0
    @State private var alertMessage: String? = nil
    @State private var addedResourceID: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                addressBar
                Divider()
                SnifferWebView(
                    initialURL: initialURL,
                    store: store,
                    reloadToken: reloadToken,
                    goBackToken: goBackToken,
                    goForwardToken: goForwardToken
                )
                Divider()
                resourcePanel
            }
            .navigationTitle("网页嗅探")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .alert("提示", isPresented: alertBinding) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private var addressBar: some View {
        HStack(spacing: 14) {
            Button {
                goBackToken += 1
            } label: {
                Image(systemName: "chevron.left")
            }
            Button {
                goForwardToken += 1
            } label: {
                Image(systemName: "chevron.right")
            }
            Button {
                reloadToken += 1
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            Text(store.currentURLString.isEmpty ? initialURL.absoluteString : store.currentURLString)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var resourcePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("检测到的视频资源（\(store.resources.count)）")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if addedResourceID != nil {
                    Button("查看下载") {
                        dismiss()
                        selectedTab = 2
                    }
                    .font(.subheadline)
                }
            }
            if store.resources.isEmpty {
                Text("在页面里播放视频，检测到资源会自动出现在这里。需要登录的网站可以先在页面里登录。加密流（DRM）检测不到，属于正常现象。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.resources) { resource in
                            resourceRow(resource)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(14)
        .background(Color(.systemGroupedBackground))
    }

    private func resourceRow(_ resource: SniffedResource) -> some View {
        HStack(spacing: 10) {
            Text(resource.typeLabel)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.purple.opacity(0.12))
                .foregroundColor(.purple)
                .cornerRadius(6)
            VStack(alignment: .leading, spacing: 2) {
                Text(resource.url.host ?? "")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Text(resource.url.path)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if addedResourceID == resource.id {
                Label("已加入", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundColor(.green)
            } else {
                Button {
                    download(resource)
                } label: {
                    Label("下载", systemImage: "arrow.down")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }

    private func download(_ resource: SniffedResource) {
        let pageURL = URL(string: store.currentURLString) ?? initialURL
        let title = store.pageTitle.isEmpty
            ? (pageURL.host ?? "网页视频")
            : store.pageTitle
        let format = VideoFormat(
            qualityLabel: resource.isHLS ? "HLS 流" : "原画 \(resource.typeLabel)",
            url: resource.url,
            sizeBytes: nil,
            headers: [
                "Referer": pageURL.absoluteString,
                "User-Agent": HTTP.mobileUA
            ],
            isHLS: resource.isHLS,
            fileExtension: resource.isHLS ? "ts" : resource.url.pathExtension.lowercased()
        )
        let info = VideoInfo(
            title: title,
            coverURL: nil,
            durationSeconds: nil,
            author: pageURL.host,
            sourceName: "网页嗅探",
            pageURL: pageURL,
            formats: [format]
        )
        if let message = manager.add(info: info, format: format) {
            alertMessage = message
        } else {
            addedResourceID = resource.id
        }
    }
}
