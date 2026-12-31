import Foundation

final class EpisodeCache {
    static let shared = EpisodeCache()

    let directory: URL

    private let fileManager = FileManager.default

    private init() {
        let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        directory = base.appendingPathComponent("PiankeEpisodes", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func localURL(episodeId: String, quality: String) -> URL {
        directory.appendingPathComponent("\(episodeId)-\(safeQuality(quality)).mp4")
    }

    func temporaryURL(episodeId: String, quality: String) -> URL {
        directory.appendingPathComponent("\(episodeId)-\(safeQuality(quality)).part")
    }

    func prune() {
        let files = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func safeQuality(_ quality: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        return quality.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
    }
}
