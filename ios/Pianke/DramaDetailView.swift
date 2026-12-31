import SwiftUI

@MainActor
final class DetailViewModel: ObservableObject {
    private let dramaID: String
    @Published var detail: DramaDetailResponse?
    @Published var isLoading = true
    @Published var errorMessage: String?

    init(dramaID: String) {
        self.dramaID = dramaID
    }

    func load() async {
        if detail != nil { return }
        isLoading = true
        errorMessage = nil
        defer { if !Task.isCancelled { isLoading = false } }

        do {
            let value = try await APIClient.shared.fetchDetail(id: dramaID)
            try Task.checkCancellation()
            detail = value
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct EpisodeCell: View {
    let episode: Episode
    let isCurrent: Bool

    var body: some View {
        Text("\(episode.number)")
            .font(.subheadline.weight(isCurrent ? .bold : .medium))
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .foregroundStyle(isCurrent ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isCurrent ? Color.piankeAccent : Color(.secondarySystemFill))
            )
            .opacity(episode.playable ? 1 : 0.35)
    }
}

struct DramaDetailView: View {
    let drama: Drama
    let resumeEpisodeId: String?

    @StateObject private var model: DetailViewModel
    @ObservedObject private var history = HistoryStore.shared

    init(drama: Drama, resumeEpisodeId: String? = nil) {
        self.drama = drama
        self.resumeEpisodeId = resumeEpisodeId
        _model = StateObject(wrappedValue: DetailViewModel(dramaID: drama.id))
    }

    var body: some View {
        Group {
            if let detail = model.detail {
                content(detail)
            } else if model.isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载剧集详情…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(model.errorMessage ?? "剧集详情加载失败")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await model.load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
            }
        }
        .navigationTitle(drama.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.load()
        }
    }

    private func content(_ detail: DramaDetailResponse) -> some View {
        let continueInfo = continueEpisode(for: detail)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Color.clear
                        .frame(width: 118, height: 158)
                        .overlay { CoverImage(urlString: detail.drama.cover) }
                        .background(Color(.secondarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .clipped()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail.drama.title)
                            .font(.title3.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(detail.drama.status)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if !detail.drama.tags.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(detail.drama.tags, id: \.self) { tag in
                                    Text(tag)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color(.secondarySystemFill), in: Capsule())
                                }
                            }
                        }
                        if let heat = detail.drama.heat {
                            Text(heat)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if let continueInfo {
                    NavigationLink {
                        PlayerView(detail: detail, startEpisodeId: continueInfo.episode.id)
                    } label: {
                        Label(
                            continueInfo.isContinue ? "继续播放 第 \(continueInfo.episode.number) 集" : "播放第 \(continueInfo.episode.number) 集",
                            systemImage: "play.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                } else if let first = detail.episodes.first(where: { $0.playable }) {
                    NavigationLink {
                        PlayerView(detail: detail, startEpisodeId: first.id)
                    } label: {
                        Label("播放第 \(first.number) 集", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !detail.drama.description.isEmpty {
                    Text(detail.drama.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }

                Divider()

                HStack {
                    Text("选集")
                        .font(.headline)
                    Spacer()
                    Text("共 \(detail.episodes.count) 集")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(detail.episodes) { episode in
                        if episode.playable {
                            NavigationLink {
                                PlayerView(detail: detail, startEpisodeId: episode.id)
                            } label: {
                                EpisodeCell(episode: episode, isCurrent: episode.id == continueInfo?.episode.id)
                            }
                            .buttonStyle(.plain)
                        } else {
                            EpisodeCell(episode: episode, isCurrent: false)
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func continueEpisode(for detail: DramaDetailResponse) -> (episode: Episode, isContinue: Bool)? {
        if let record = history.record(for: detail.drama.id),
           let episode = detail.episodes.first(where: { $0.id == record.episodeId && $0.playable }) {
            return (episode, !record.completed)
        }
        if let resumeEpisodeId,
           let episode = detail.episodes.first(where: { $0.id == resumeEpisodeId && $0.playable }) {
            return (episode, true)
        }
        return nil
    }
}
