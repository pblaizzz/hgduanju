import Foundation

enum AppConfig {
    static var baseURL: URL {
        if let raw = ProcessInfo.processInfo.environment["PIANKE_BASE_URL"],
           let url = URL(string: raw) {
            return url
        }
        return URL(string: "https://drama.pblai.cloud")!
    }

    static var appToken: String? {
        if let raw = ProcessInfo.processInfo.environment["PIANKE_APP_TOKEN"], !raw.isEmpty {
            return raw
        }
        if let raw = Bundle.main.object(forInfoDictionaryKey: "PiankeAppToken") as? String, !raw.isEmpty {
            return raw
        }
        return nil
    }
}
