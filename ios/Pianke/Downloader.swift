import Foundation

enum DownloadError: LocalizedError {
    case badStatus(Int)
    case missingDestination

    var errorDescription: String? {
        switch self {
        case .badStatus(let status): return "下载失败（\(status)）"
        case .missingDestination: return "下载目录无效"
        }
    }
}

final class Downloader: NSObject, URLSessionDownloadDelegate {
    private var session: URLSession!
    private var continuation: CheckedContinuation<URL, Error>?
    private var destination: URL?
    private var progress: ((Double) -> Void)?
    private var finished = false

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 900
        configuration.waitsForConnectivity = true
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    deinit {
        session?.invalidateAndCancel()
    }

    func download(from url: URL, to destination: URL, progress: @escaping (Double) -> Void) async throws -> URL {
        try? FileManager.default.removeItem(at: destination)
        self.destination = destination
        self.progress = progress
        finished = false
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let task = self.session.downloadTask(with: url)
            task.resume()
        }
    }

    func cancel() {
        session?.invalidateAndCancel()
        finish(.failure(CancellationError()))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let value: Double
        if totalBytesExpectedToWrite > 0 {
            value = min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        } else {
            value = min(0.99, Double(totalBytesWritten) / 14_000_000.0)
        }
        progress?(value)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let response = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(response.statusCode) {
            finish(.failure(DownloadError.badStatus(response.statusCode)))
            return
        }
        guard let destination else {
            finish(.failure(DownloadError.missingDestination))
            return
        }
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished, let continuation else { return }
        finished = true
        self.continuation = nil
        continuation.resume(with: result)
    }
}
