import SwiftUI

struct CoverImage: View {
    let urlString: String

    var body: some View {
        AsyncImage(url: URL(string: urlString), transaction: Transaction(animation: .easeInOut(duration: 0.2))) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                Image(systemName: "photo")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            @unknown default:
                ProgressView()
            }
        }
    }
}

struct DramaCard: View {
    let drama: Drama

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay { CoverImage(urlString: drama.cover) }
                .background(Color(.secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipped()
            Text(drama.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(drama.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DramaGrid: View {
    let items: [Drama]

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(items) { drama in
                NavigationLink(value: drama) {
                    DramaCard(drama: drama)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct KindChips: View {
    @Binding var selection: ContentKind

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ContentKind.allCases) { kind in
                    Button {
                        selection = kind
                    } label: {
                        Text(kind.title)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(selection == kind ? Color.white : Color.primary)
                            .background(
                                Capsule().fill(selection == kind ? Color.piankeAccent : Color(.secondarySystemFill))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

struct CatalogResults: View {
    @ObservedObject var model: CatalogViewModel
    let emptyMessage: String
    let retry: () -> Void

    var body: some View {
        if model.items.isEmpty && model.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在加载片单…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 80)
        } else if model.items.isEmpty, let message = model.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试", action: retry)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 70)
        } else if model.items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "play.rectangle.on.rectangle")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 80)
        } else {
            VStack(spacing: 16) {
                DramaGrid(items: model.items)

                if let message = model.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if model.isLoadingMore {
                    ProgressView()
                        .padding(.vertical, 8)
                } else if model.hasMore {
                    Button("加载更多") {
                        Task { await model.loadMore() }
                    }
                    .buttonStyle(.bordered)
                    .padding(.vertical, 4)
                } else {
                    Text("已加载全部")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 6)
                }
            }
        }
    }
}

struct HomeView: View {
    @StateObject private var model = CatalogViewModel()
    @State private var kind: ContentKind = .all

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KindChips(selection: $kind)
                CatalogResults(model: model, emptyMessage: "暂时没有可播放的短剧") {
                    Task { await model.load(mode: .home, kind: kind) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("片刻剧场")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: Drama.self) { drama in
            DramaDetailView(drama: drama)
        }
        .task(id: kind) {
            await model.load(mode: .home, kind: kind)
        }
        .refreshable {
            await model.load(mode: .home, kind: kind)
        }
    }
}

struct SearchView: View {
    @StateObject private var model = CatalogViewModel()
    @State private var query = ""
    @State private var submittedQuery = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if submittedQuery.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("搜索你想看的短剧")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 100)
                } else {
                    CatalogResults(model: model, emptyMessage: "没有找到相关短剧") {
                        Task { await model.load(mode: .search(submittedQuery), kind: .all) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "输入短剧名称")
        .onSubmit(of: .search) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                submittedQuery = ""
                model.clear()
                return
            }
            submittedQuery = trimmed
        }
        .onChange(of: query) { newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submittedQuery = ""
                model.clear()
            }
        }
        .navigationDestination(for: Drama.self) { drama in
            DramaDetailView(drama: drama)
        }
        .task(id: submittedQuery) {
            if !submittedQuery.isEmpty {
                await model.load(mode: .search(submittedQuery), kind: .all)
            }
        }
    }
}

struct HistoryRow: View {
    let record: WatchRecord

    private var fraction: Double {
        guard record.duration > 1 else { return record.completed ? 1 : 0 }
        return record.completed ? 1 : min(1, max(0, record.position / record.duration))
    }

    var body: some View {
        HStack(spacing: 12) {
            Color.clear
                .frame(width: 54, height: 72)
                .overlay { CoverImage(urlString: record.drama.cover) }
                .background(Color(.secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .clipped()

            VStack(alignment: .leading, spacing: 6) {
                Text(record.drama.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(record.completed ? "第 \(record.episodeNumber) 集 · 已看完" : "看到第 \(record.episodeNumber) 集")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: fraction)
                    .tint(.piankeAccent)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

struct LibraryView: View {
    @ObservedObject private var history = HistoryStore.shared

    var body: some View {
        Group {
            if history.records.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("还没有观看记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
            } else {
                List {
                    ForEach(history.records) { record in
                        NavigationLink {
                            DramaDetailView(drama: record.drama, resumeEpisodeId: record.episodeId)
                        } label: {
                            HistoryRow(record: record)
                        }
                    }
                    .onDelete { offsets in
                        history.remove(at: offsets)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.large)
    }
}
