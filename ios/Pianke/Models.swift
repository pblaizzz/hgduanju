import Foundation

enum ContentKind: String, CaseIterable, Identifiable, Hashable {
    case all
    case human
    case comic
    case ai
    case film

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "推荐"
        case .human: return "真人剧"
        case .comic: return "漫剧"
        case .ai: return "AI 剧"
        case .film: return "电影"
        }
    }
}

struct Drama: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let cover: String
    let episodeCount: Int
    let tags: [String]
    let status: String
    let kind: String
    let heat: String?
    let source: String
}

struct Episode: Codable, Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let playable: Bool
    let vertical: Bool
}

struct CatalogResponse: Codable {
    let items: [Drama]
    let cursor: String?
    let hasMore: Bool
    let source: String
}

struct DramaDetailResponse: Codable {
    let drama: Drama
    let episodes: [Episode]
    let source: String
}

struct AppPlaybackResponse: Codable {
    let episodeId: String
    let playback: PlaybackModel
    let contentKey: ContentKey?
    let contentKeyError: ContentKeyError?
}

struct PlaybackModel: Codable {
    let protected: Bool
    let audioUrl: String?
    let expiresAt: Int?
    let streams: [PlaybackStream]
}

struct PlaybackStream: Codable, Hashable {
    let url: String?
    let backupUrl: String?
    let definition: String?
    let quality: String?
    let codec: String?
    let width: Int?
    let height: Int?
    let bitrate: Int?
    let size: Int?
    let protected: Bool
    let encryption: String?
    let hls: Bool?
    let dash: Bool?

    var label: String {
        definition ?? quality ?? "原画"
    }
}

struct ContentKey: Codable {
    let key: String
    let version: String?
}

struct ContentKeyError: Codable {
    let code: String
    let message: String
}

struct APIErrorResponse: Codable {
    let error: APIErrorBody
}

struct APIErrorBody: Codable {
    let code: String
    let message: String
}

struct APIError: LocalizedError {
    let message: String
    let code: String
    let statusCode: Int?

    init(message: String, code: String = "UNKNOWN", statusCode: Int? = nil) {
        self.message = message
        self.code = code
        self.statusCode = statusCode
    }

    var errorDescription: String? { message }
}
