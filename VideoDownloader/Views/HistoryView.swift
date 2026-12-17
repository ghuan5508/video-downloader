import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Binding var selectedTab: Int
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            Group {
                if manager.history.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(manager.history) { entry in
                            Button {
                                selectedTab = 0
                                NotificationCenter.default.post(
                                    name: .vdParseLink,
                                    object: entry.pageURLString
                                )
                            } label: {
                                row(entry)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    manager.removeHistory(entry)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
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

    private func row(_ entry: HistoryEntry) -> some View {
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
                            placeholder
                        }
                    }
                } else {
                    placeholder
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

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [.indigo, .purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "play.fill")
                .foregroundColor(.white.opacity(0.9))
        }
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}
