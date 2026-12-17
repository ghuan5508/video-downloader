import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Binding var selectedTab: Int
    @State private var showClearConfirm = false
    @State private var videoExpanded = true
    @State private var panExpanded = true

    private var videoEntries: [HistoryEntry] {
        manager.history.filter { $0.kind != "pan" }
    }

    private var panEntries: [HistoryEntry] {
        manager.history.filter { $0.kind == "pan" }
    }

    var body: some View {
        NavigationStack {
            Group {
                if manager.history.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            DisclosureGroup(isExpanded: $videoExpanded) {
                                if videoEntries.isEmpty {
                                    Text("还没有解析过的视频")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                ForEach(videoEntries) { entry in
                                    entryButton(entry, isPan: false)
                                }
                            } label: {
                                Label("视频（\(videoEntries.count)）", systemImage: "play.rectangle.fill")
                                    .font(.headline)
                            }
                        }
                        Section {
                            DisclosureGroup(isExpanded: $panExpanded) {
                                if panEntries.isEmpty {
                                    Text("还没有解析过的网盘")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                ForEach(panEntries) { entry in
                                    entryButton(entry, isPan: true)
                                }
                            } label: {
                                Label("网盘（\(panEntries.count)）", systemImage: "externaldrive.fill.badge.icloud")
                                    .font(.headline)
                            }
                        }
                    }
                }
            }
            .navigationTitle("历史")
            .toolbar {
                if !manager.history.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("清空") { showClearConfirm = true }
                    }
                }
            }
            .confirmationDialog("清空解析历史？",
                                isPresented: $showClearConfirm,
                                titleVisibility: .visible) {
                Button("清空", role: .destructive) { manager.clearHistory() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("下载任务和已下载文件不受影响。")
            }
        }
    }

    private func entryButton(_ entry: HistoryEntry, isPan: Bool) -> some View {
        Button {
            if isPan {
                selectedTab = 1
                NotificationCenter.default.post(
                    name: .vdParsePan,
                    object: entry.pageURLString
                )
            } else {
                selectedTab = 0
                NotificationCenter.default.post(
                    name: .vdParseLink,
                    object: entry.pageURLString
                )
            }
        } label: {
            row(entry, isPan: isPan)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                manager.removeHistory(entry)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 52))
                .foregroundColor(.secondary)
            Text("还没有解析记录")
                .font(.headline)
            Text("解析过的视频会出现在这里，点一下就能重新解析")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private func row(_ entry: HistoryEntry, isPan: Bool = false) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover = entry.coverURLString, let url = URL(string: cover) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        default:
                            placeholder(isPan: isPan)
                        }
                    }
                } else {
                    placeholder(isPan: isPan)
                }
            }
            .frame(width: 72, height: 44)
            .background(Color(.tertiarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                Text("\(entry.sourceName) · \(dateText(entry.date))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Image(systemName: "arrow.clockwise")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func placeholder(isPan: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [.indigo, .purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: isPan ? "externaldrive.fill" : "play.fill")
                .foregroundColor(.white.opacity(0.9))
        }
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}
