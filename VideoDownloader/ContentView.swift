import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: DownloadManager
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem { Label("解析", systemImage: "link") }
                .tag(0)
            DownloadsView()
                .tabItem { Label("下载", systemImage: "arrow.down.circle") }
                .badge(manager.activeCount)
                .tag(1)
            HistoryView(selectedTab: $selectedTab)
                .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
                .tag(2)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(3)
        }
        .tint(.purple)
    }
}
