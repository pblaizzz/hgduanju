import Foundation

enum CatalogMode {
    case home
    case search(String)

    var view: String {
        switch self {
        case .home: return "home"
        case .search: return "search"
        }
    }

    var query: String? {
        switch self {
        case .home: return nil
        case .search(let query): return query
        }
    }
}

struct APIClient {
    static let shared = APIClient()

    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.urlCache = URLCache.shared
        session = URLSession(configuration: configuration)
    }

    func fetchCatalog(mode: CatalogMode, kind: ContentKind, cursor: String?) async throws -> CatalogResponse {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "source", value: "live"),
            URLQueryItem(name: "view", value: mode.view),
            URLQueryItem(name: "kind", value: kind.rawValue),
        ]
        if let query = mode.query, !query.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: query))
        }
        if let cursor = cursor, !cursor.isEmpty {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let url = try makeURL(path: "/api/catalog", queryItems: queryItems)
        return try await perform(URLRequest(url: url))
    }

    func fetchDetail(id: String) async throws -> DramaDetailResponse {
        let url = try makeURL(path: "/api/catalog", queryItems: [
            URLQueryItem(name: "source", value: "live"),
            URLQueryItem(name: "view", value: "detail"),
            URLQueryItem(name: "id", value: id),
        ])
        return try await perform(URLRequest(url: url))
    }

    func fetchPlayback(episodeId: String) async throws -> AppPlaybackResponse {
        let url = try makeURL(path: "/api/app/playback/\(episodeId)")
        var request = URLRequest(url: url)
        request.setValue("ios", forHTTPHeaderField: "X-Pianke-Client")
        if let token = AppConfig.appToken {
            request.setValue(token, forHTTPHeaderField: "X-Pianke-Token")
        }
        return try await perform(request)
    }

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: AppConfig.baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError(message: "服务地址配置错误。", code: "CONFIG")
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw APIError(message: "请求地址无效。", code: "CONFIG")
        }
        return url
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError(message: "片源服务响应异常。")
            }
            guard (200..<300).contains(http.statusCode) else {
                if let body = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                    throw APIError(message: body.error.message, code: body.error.code, statusCode: http.statusCode)
                }
                throw APIError(message: "请求失败（\(http.statusCode)）", code: "HTTP_\(http.statusCode)", statusCode: http.statusCode)
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw APIError(message: "片源返回的数据格式异常。", code: "DECODE", statusCode: http.statusCode)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as APIError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                throw APIError(message: "网络不可用，请检查网络连接。", code: "NETWORK")
            case .timedOut:
                throw APIError(message: "请求超时，请稍后重试。", code: "TIMEOUT")
            default:
                throw APIError(message: "网络请求失败，请稍后重试。", code: "NETWORK")
            }
        } catch {
            throw APIError(message: "请求失败，请稍后重试。")
        }
    }
}
