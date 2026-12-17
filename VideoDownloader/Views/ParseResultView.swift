import SwiftUI

struct ParseResultView: View {
    @EnvironmentObject private var manager: DownloadManager
    @Environment(\.dismiss) private var dismiss
    let info: VideoInfo
    @Binding var selectedTab: Int

    @State private var alertMessage: String? = nil
    @State private var addedQuality: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    cover
                    titleBlock
                    if let note = info.note {
                        Label(note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                    Text("选择清晰度")
                        .font(.headline)
                    ForEach(info.formats) { format in
                        formatRow(format)
                    }
                    if addedQuality != nil {
                        successBlock
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("解析结果")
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

    private var cover: some View {
        Group {
            if let coverURL = info.coverURL {
                AsyncImage(url: coverURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    default:
                        coverPlaceholder
                    }
                }
            } else {
                coverPlaceholder
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var coverPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [.indigo, .purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 44))
                .foregroundColor(.white.opacity(0.9))
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(info.title)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(info.sourceName)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.purple.opacity(0.12))
                    .foregroundColor(.purple)
                    .cornerRadius(999)
                if let author = info.author, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                if let duration = info.durationSeconds, duration > 0 {
                    Label(Helpers.formatDuration(duration), systemImage: "clock")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
        }
    }

    private func formatRow(_ format: VideoFormat) -> some View {
        HStack(spacing: 12) {
            Image(systemName: format.isHLS ? "antenna.radiowaves.left.and.right" : "film")
                .foregroundColor(.purple)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(format.qualityLabel)
                    .font(.subheadline.weight(.semibold))
                Text(formatDetail(format))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if addedQuality == format.qualityLabel {
                Label("已加入", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundColor(.green)
            } else {
                Button {
                    download(format)
                } label: {
                    Label("下载", systemImage: "arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private func formatDetail(_ format: VideoFormat) -> String {
        var parts: [String] = []
        if let size = format.sizeBytes {
            parts.append(Helpers.formatBytes(size))
        } else {
            parts.append("大小未知")
        }
        parts.append(format.fileExtension.uppercased())
        if format.segmentURLs.count > 1 {
            parts.append("分 \(format.segmentURLs.count) 段")
        }
        if format.isHLS {
            parts.append("分片合并")
        }
        return parts.joined(separator: " · ")
    }

    private var successBlock: some View {
        VStack(spacing: 12) {
            Label("已加入下载列表", systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)
                .font(.headline)
            HStack(spacing: 12) {
                Button("继续解析") { dismiss() }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                Button("查看下载") {
                    dismiss()
                    selectedTab = 1
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private func download(_ format: VideoFormat) {
        if let message = manager.add(info: info, format: format) {
            alertMessage = message
        } else {
            addedQuality = format.qualityLabel
        }
    }
}
