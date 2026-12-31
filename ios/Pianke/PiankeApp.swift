import SwiftUI

@main
struct PiankeApp: App {
    init() {
        EpisodeCache.shared.prune()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Color.piankeAccent)
        }
    }
}

struct RootView: View {
    @State private var debugRoute: DebugPlayerRoute?

    var body: some View {
        Group {
            if let debugRoute {
                DebugPlayerLoader(route: debugRoute)
            } else {
                TabView {
                    NavigationStack {
                        HomeView()
                    }
                    .tabItem {
                        Label("剧场", systemImage: "play.rectangle.fill")
                    }

                    NavigationStack {
                        SearchView()
                    }
                    .tabItem {
                        Label("搜索", systemImage: "magnifyingglass")
                    }

                    NavigationStack {
                        LibraryView()
                    }
                    .tabItem {
                        Label("我的", systemImage: "clock.arrow.circlepath")
                    }
                }
            }
        }
        .task {
            openDebugRouteIfNeeded()
        }
    }

    private func openDebugRouteIfNeeded() {
        #if DEBUG
        guard debugRoute == nil else { return }
        let environment = ProcessInfo.processInfo.environment
        guard let dramaId = environment["PIANKE_DEBUG_DRAMA_ID"],
              let episodeId = environment["PIANKE_DEBUG_EPISODE_ID"] else {
            return
        }
        debugRoute = DebugPlayerRoute(dramaId: dramaId, episodeId: episodeId)
        #endif
    }
}

private struct DebugPlayerRoute: Identifiable {
    let id = UUID()
    let dramaId: String
    let episodeId: String
}

private struct DebugPlayerLoader: View {
    let route: DebugPlayerRoute
    @State private var detail: DramaDetailResponse?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let detail {
                    let environment = ProcessInfo.processInfo.environment
                    if environment["PIANKE_DEBUG_SCREEN"] == "detail" {
                        DramaDetailView(drama: detail.drama, resumeEpisodeId: route.episodeId)
                    } else if environment["PIANKE_DEBUG_PUSHED"] == "1" {
                        AutoPushPlayer(detail: detail, episodeId: route.episodeId)
                    } else {
                        PlayerView(detail: detail, startEpisodeId: route.episodeId)
                    }
                } else if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                        .padding(24)
                } else {
                    ProgressView("准备调试播放…")
                }
            }
        }
        .task {
            guard detail == nil else { return }
            do {
                detail = try await APIClient.shared.fetchDetail(id: route.dramaId)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}


private struct AutoPushPlayer: View {
    let detail: DramaDetailResponse
    let episodeId: String
    @State private var pushed = false

    var body: some View {
        Color(.systemBackground)
            .ignoresSafeArea()
            .navigationTitle("详情")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $pushed) {
                PlayerView(detail: detail, startEpisodeId: episodeId)
            }
            .task {
                pushed = true
            }
    }
}
