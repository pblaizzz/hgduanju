import Foundation

struct WatchRecord: Codable, Identifiable, Hashable {
    var id: String { drama.id }

    let drama: Drama
    var episodeId: String
    var episodeNumber: Int
    var position: Double
    var duration: Double
    var completed: Bool
    var updatedAt: TimeInterval
}

final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var records: [WatchRecord] = []

    private let storageKey = "pianke.history.v1"
    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    func record(for dramaID: String) -> WatchRecord? {
        records.first { $0.drama.id == dramaID }
    }

    func resumePosition(for dramaID: String, episodeID: String) -> Double {
        guard let record = record(for: dramaID),
              record.episodeId == episodeID,
              !record.completed,
              record.position > 3 else {
            return 0
        }
        return max(0, record.position - 3)
    }

    func save(drama: Drama, episode: Episode, position: Double, duration: Double, completed: Bool) {
        let record = WatchRecord(
            drama: drama,
            episodeId: episode.id,
            episodeNumber: episode.number,
            position: max(0, position),
            duration: max(0, duration),
            completed: completed,
            updatedAt: Date().timeIntervalSince1970
        )
        records.removeAll { $0.drama.id == drama.id }
        records.insert(record, at: 0)
        if records.count > 100 {
            records = Array(records.prefix(100))
        }
        persist()
    }

    func remove(at offsets: IndexSet) {
        records.remove(atOffsets: offsets)
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        guard let decoded = try? JSONDecoder().decode([WatchRecord].self, from: data) else { return }
        records = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
