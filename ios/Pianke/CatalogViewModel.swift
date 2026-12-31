import Foundation

@MainActor
final class CatalogViewModel: ObservableObject {
    @Published var items: [Drama] = []
    @Published var hasMore = false
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?

    private var cursor: String?
    private var mode: CatalogMode = .home
    private var kind: ContentKind = .all

    func load(mode: CatalogMode, kind: ContentKind) async {
        self.mode = mode
        self.kind = kind
        items = []
        cursor = nil
        hasMore = false
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await APIClient.shared.fetchCatalog(mode: mode, kind: kind, cursor: nil)
            try Task.checkCancellation()
            items = page.items
            cursor = page.cursor
            hasMore = page.hasMore
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let page = try await APIClient.shared.fetchCatalog(mode: mode, kind: kind, cursor: cursor)
            try Task.checkCancellation()
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            cursor = page.cursor
            hasMore = page.hasMore
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    func clear() {
        items = []
        cursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
    }
}
