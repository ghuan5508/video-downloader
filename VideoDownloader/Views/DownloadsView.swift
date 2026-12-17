import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var manager: DownloadManager
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            Group {
                if manager.items.isEmpty {
                    emptyState
                } else {
                    List {
                        if manager.activeCount > 0 {
                            Section {
                                Label("下载中请保持 App 打开，切后台太久会暂停",
                                      systemImage: "info.circle")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Section {
                            ForEach(manager.items) { item in
                                DownloadRowView(item: item)
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            manager.delete(id: item.id)
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }
            }
            .navigationTitle("下载")
            .toolbar {
                if manager.items.contains(where: { $0.state == .finished || $0.state == .cancelled }) {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("清除已完成") { showClearConfirm = true }
                    }
                }
            }
            .confirmationDialog("清除已完成任务？",
                                isPresented: $showClearConfirm,
                                titleVisibility: .visible) {
                Button("清除记录和文件", role: .destructive) {
                    manager.clearFinished()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已存到相册的视频不受影响。")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 52))
                .foregroundColor(.secondary)
            Text("还没有下载任务")
                .font(.headline)
            Text("去「解析」页粘贴一个视频链接吧")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

struct DownloadRowView: View {
    @EnvironmentObject private var manager: DownloadManager
    let item: DownloadItem
    @State private var alertMessage: String? = nil
    @State private var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: stateIcon)
                    .foregroundColor(stateColor)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                    Text("\(item.sourceName) · \(item.qualityLabel) · \(item.state.label)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if item.savedToPhotos {
                    Label("已存相册", systemImage: "photo.fill")
                        .font(.caption2)
                        .foregroundColor(.green)
                }
            }

            if item.state == .downloading || item.state == .paused || item.state == .waiting {
                ProgressView(value: item.progress)
                    .tint(.purple)
                Text(progressText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if let message = item.errorMessage, !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundColor(item.state == .failed ? .red : .orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            actionButtons
        }
        .padding(.vertical, 4)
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

    private var stateIcon: String {
        switch item.state {
        case .downloading, .waiting: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .finished: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        case .cancelled: return "xmark.circle.fill"
        }
    }

    private var stateColor: Color {
        switch item.state {
        case .downloading, .waiting: return .purple
        case .paused: return .orange
        case .finished: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }

    private var progressText: String {
        let percent = Int(item.progress * 100)
        var parts: [String] = ["\(percent)%"]
        if item.isHLS && item.hlsSegmentCount > 0 {
            parts.append("分片 \(item.hlsSegmentIndex)/\(item.hlsSegmentCount)")
        }
        if item.totalBytes > 0 {
            parts.append("\(Helpers.formatBytes(item.downloadedBytes)) / \(Helpers.formatBytes(item.totalBytes))")
        } else if item.downloadedBytes > 0 {
            parts.append(Helpers.formatBytes(item.downloadedBytes))
        }
        if item.state == .downloading && item.speedBytesPerSecond > 0 {
            parts.append(Helpers.formatSpeed(item.speedBytesPerSecond))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var actionButtons: some View {
        HStack(spacing: 10) {
            if item.state == .downloading || item.state == .waiting {
                smallButton("暂停", icon: "pause.fill") { manager.pause(id: item.id) }
                smallButton("取消", icon: "xmark") { manager.cancel(id: item.id) }
            } else if item.state == .paused {
                smallButton("继续", icon: "play.fill") { manager.resume(id: item.id) }
                smallButton("删除", icon: "trash") { manager.delete(id: item.id) }
            } else if item.state == .failed {
                smallButton("重试", icon: "arrow.clockwise") { manager.retry(id: item.id) }
                smallButton("删除", icon: "trash") { manager.delete(id: item.id) }
            } else if item.state == .cancelled {
                smallButton("重新下载", icon: "arrow.down") { manager.retry(id: item.id) }
                smallButton("删除", icon: "trash") { manager.delete(id: item.id) }
            } else if item.state == .finished {
                if let fileURL = manager.fileURL(for: item) {
                    ShareLink(item: fileURL) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }
                if !item.savedToPhotos {
                    smallButton(isSaving ? "保存中" : "存相册", icon: "photo") {
                        saveToPhotos()
                    }
                    .disabled(isSaving)
                }
                smallButton("删除", icon: "trash") { manager.delete(id: item.id) }
            }
            Spacer()
        }
    }

    private func smallButton(_ title: String, icon: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }

    private func saveToPhotos() {
        isSaving = true
        Task { @MainActor in
            let message = await manager.saveToPhotos(id: item.id)
            isSaving = false
            alertMessage = message ?? "已保存到相册"
        }
    }
}
