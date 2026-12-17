import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: DownloadManager
    @State private var selectedTab = 0
    @State private var dontRemindAgain = false

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem { Label("视频", systemImage: "play.rectangle.fill") }
                .tag(0)
            PanView(selectedTab: $selectedTab)
                .tabItem { Label("网盘", systemImage: "externaldrive.fill.badge.icloud") }
                .tag(1)
            DownloadsView()
                .tabItem { Label("下载", systemImage: "arrow.down.circle") }
                .badge(manager.activeCount)
                .tag(2)
            HistoryView(selectedTab: $selectedTab)
                .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
                .tag(3)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(4)
        }
        .tint(.purple)
        .sheet(item: completionBinding) { notice in
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.green)
                Text("下载完成")
                    .font(.headline)
                Text(notice.text)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Toggle("不再提醒", isOn: $dontRemindAgain)
                    .padding(.horizontal, 8)
                Button("知道了") {
                    if dontRemindAgain {
                        UserDefaults.standard.set(true, forKey: "hidePanPathNotice")
                    }
                    manager.completionNotice = nil
                    dontRemindAgain = false
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            }
            .padding(24)
            .presentationDetents([.medium])
        }
        .onOpenURL { url in
            handleIncoming(url)
        }
    }

    private var completionBinding: Binding<CompletionNotice?> {
        Binding(
            get: { manager.completionNotice.map { CompletionNotice(text: $0) } },
            set: { if $0 == nil { manager.completionNotice = nil } }
        )
    }

    /// videodownloader://parse?url=<encoded page link> from the
    /// Safari extension. Routes pan links to the pan tab.
    private func handleIncoming(_ url: URL) {
        guard url.scheme == "videodownloader",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let target = URL(string: raw) else {
            return
        }
        if PanPlatform.isPanLink(target) {
            selectedTab = 1
            NotificationCenter.default.post(name: .vdParsePan, object: raw)
        } else {
            selectedTab = 0
            NotificationCenter.default.post(name: .vdParseLink, object: raw)
        }
    }
}


private struct CompletionNotice: Identifiable {
    let text: String
    var id: String { text }
}
