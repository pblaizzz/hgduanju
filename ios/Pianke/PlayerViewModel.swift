import AVFoundation
import Combine
import Foundation

enum PlaybackStatus: Equatable {
    case idle
    case fetching
    case downloading(Double)
    case decrypting
    case ready
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .fetching, .downloading, .decrypting: return true
        default: return false
        }
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    let detail: DramaDetailResponse
    private let history = HistoryStore.shared

    @Published var currentIndex: Int
    @Published var status: PlaybackStatus = .idle
    @Published var qualities: [String] = []
    @Published var selectedQuality: String = ""
    @Published var player: AVPlayer?
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var autoNext = true
    @Published var isCached = false

    private var loadTask: Task<Void, Never>?
    private var loadID = UUID()
    private var activeDownloader: Downloader?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lastSaved: TimeInterval = 0
    private var didHandleEnd = false
    private var didStart = false

    var currentEpisode: Episode {
        detail.episodes[currentIndex]
    }

    var previousEpisode: Episode? {
        guard currentIndex > 0 else { return nil }
        return detail.episodes[..<currentIndex].last(where: { $0.playable })
    }

    var nextEpisode: Episode? {
        guard currentIndex + 1 < detail.episodes.count else { return nil }
        return detail.episodes[(currentIndex + 1)...].first(where: { $0.playable })
    }

    var isBusy: Bool {
        status.isBusy
    }

    init(detail: DramaDetailResponse, startEpisodeId: String) {
        self.detail = detail
        if let index = detail.episodes.firstIndex(where: { $0.id == startEpisodeId && $0.playable }) {
            currentIndex = index
        } else if let index = detail.episodes.firstIndex(where: { $0.playable }) {
            currentIndex = index
        } else {
            currentIndex = 0
        }
    }

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        startLoad()
    }

    func retry() {
        startLoad()
    }

    func selectEpisode(_ episode: Episode) {
        guard episode.playable,
              let index = detail.episodes.firstIndex(where: { $0.id == episode.id }) else {
            return
        }
        if index == currentIndex && status == .ready { return }
        pauseAndSave()
        currentIndex = index
        startLoad()
    }

    func playPrevious() {
        guard let episode = previousEpisode else { return }
        selectEpisode(episode)
    }

    func playNext() {
        guard let episode = nextEpisode else { return }
        selectEpisode(episode)
    }

    func changeQuality(_ quality: String) {
        guard quality != selectedQuality, qualities.contains(quality) else { return }
        pauseAndSave()
        selectedQuality = quality
        startLoad()
    }

    func pauseAndSave() {
        player?.pause()
        guard status == .ready, player != nil else { return }
        saveProgress(force: true)
    }

    func stop() {
        pauseAndSave()
        loadTask?.cancel()
        activeDownloader?.cancel()
        activeDownloader = nil
        removeObservers()
        player?.pause()
        player = nil
        didStart = false
        didHandleEnd = false
        status = .idle
        currentTime = 0
        duration = 0
    }

    private func startLoad() {
        loadTask?.cancel()
        activeDownloader?.cancel()
        activeDownloader = nil
        let newID = UUID()
        loadID = newID
        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.loadCurrent(loadID: newID)
        }
    }

    private func loadCurrent(loadID: UUID) async {
        guard self.loadID == loadID else { return }
        cleanupPlayer()
        didHandleEnd = false
        isCached = false
        status = .fetching

        let episode = currentEpisode
        do {
            let response = try await APIClient.shared.fetchPlayback(episodeId: episode.id)
            try check(loadID)

            let streams = response.playback.streams.filter { $0.url != nil && !($0.dash ?? false) }
            guard !streams.isEmpty else {
                throw APIError(message: "这一集没有可用的播放地址。", code: "NO_STREAM")
            }
            let labels = uniqueLabels(from: streams)
            qualities = labels
            if selectedQuality.isEmpty || !labels.contains(selectedQuality) {
                selectedQuality = labels.contains("720p") ? "720p" : (labels.first ?? "")
            }
            guard let stream = chooseStream(from: streams, quality: selectedQuality),
                  let urlString = stream.url,
                  let remoteURL = URL(string: urlString) else {
                throw APIError(message: "这一集没有可用的播放地址。", code: "NO_STREAM")
            }

            if response.playback.audioUrl != nil {
                throw APIError(message: "这一集音视频分离，当前播放器暂不支持。", code: "SEPARATE_AUDIO")
            }

            if stream.hls == true {
                try await startPlayer(url: remoteURL, episode: episode, loadID: loadID)
                return
            }

            let needsDecrypt = stream.protected || stream.encryption != nil || response.playback.protected
            if needsDecrypt {
                guard (stream.encryption ?? "cenc-aes-ctr") == "cenc-aes-ctr" else {
                    throw APIError(message: "暂不支持该视频加密方案。", code: "UNSUPPORTED_ENCRYPTION")
                }
                guard response.contentKey?.key != nil else {
                    throw APIError(
                        message: response.contentKeyError?.message ?? "缺少播放密钥，暂时无法播放该集。",
                        code: response.contentKeyError?.code ?? "NO_KEY"
                    )
                }
            }

            let quality = stream.label
            let finalURL = EpisodeCache.shared.localURL(episodeId: episode.id, quality: quality)
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try check(loadID)
                isCached = true
                try await startPlayer(url: finalURL, episode: episode, loadID: loadID)
                return
            }

            let temporaryURL = EpisodeCache.shared.temporaryURL(episodeId: episode.id, quality: quality)
            status = .downloading(0)
            let downloaded = try await downloadWithFallback(
                primary: remoteURL,
                backup: stream.backupUrl.flatMap(URL.init(string:)),
                destination: temporaryURL,
                loadID: loadID
            )
            try check(loadID)

            if needsDecrypt {
                guard let key = response.contentKey?.key else {
                    throw APIError(message: "缺少播放密钥，暂时无法播放该集。", code: "NO_KEY")
                }
                status = .decrypting
                try await Task.detached(priority: .userInitiated) {
                    try CENCDecryptor.decrypt(input: downloaded, output: finalURL, keyHex: key)
                }.value
                try? FileManager.default.removeItem(at: downloaded)
            } else {
                try? FileManager.default.removeItem(at: finalURL)
                try FileManager.default.moveItem(at: downloaded, to: finalURL)
            }

            try check(loadID)
            isCached = true
            try await startPlayer(url: finalURL, episode: episode, loadID: loadID)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, self.loadID == loadID else { return }
            status = .failed(error.localizedDescription)
        }
    }

    private func startPlayer(url: URL, episode: Episode, loadID: UUID) async throws {
        try check(loadID)
        let asset = AVURLAsset(url: url)
        let playable = try await asset.load(.isPlayable)
        try check(loadID)
        guard playable else {
            throw APIError(message: "当前设备无法播放这个视频格式。", code: "UNPLAYABLE")
        }

        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()
        self.player = player
        status = .ready
        observe(player: player, item: item)

        let resume = history.resumePosition(for: detail.drama.id, episodeID: episode.id)
        if resume > 0 {
            currentTime = resume
            await player.seek(
                to: CMTime(seconds: resume, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
        }
        try check(loadID)
        player.play()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private func observe(player: AVPlayer, item: AVPlayerItem) {
        removeObservers()
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600),
            queue: .main
        ) { [weak self, weak player] time in
            Task { @MainActor [weak self, weak player] in
                guard let self, let player else { return }
                let seconds = time.seconds
                if seconds.isFinite {
                    self.currentTime = seconds
                }
                if let total = player.currentItem?.duration.seconds, total.isFinite, total > 0 {
                    self.duration = total
                }
                let now = Date().timeIntervalSince1970
                if now - self.lastSaved > 5 {
                    self.saveProgress(force: true)
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleEnded()
            }
        }
    }

    private func handleEnded() {
        guard !didHandleEnd else { return }
        didHandleEnd = true
        saveProgress(completed: true, force: true)
        guard autoNext, let next = nextEpisode,
              let index = detail.episodes.firstIndex(where: { $0.id == next.id }) else {
            player?.pause()
            return
        }
        currentIndex = index
        startLoad()
    }

    private func saveProgress(completed: Bool = false, force: Bool = false) {
        guard force || status == .ready || completed else { return }
        let episode = currentEpisode
        let total = duration > 0 ? duration : (player?.currentItem?.duration.seconds ?? 0)
        let totalSeconds = total.isFinite ? max(0, total) : 0
        let position = currentTime.isFinite ? max(0, currentTime) : 0
        let isCompleted = completed || (totalSeconds > 2 && position >= totalSeconds - 0.5)
        history.save(
            drama: detail.drama,
            episode: episode,
            position: position,
            duration: totalSeconds,
            completed: isCompleted
        )
        lastSaved = Date().timeIntervalSince1970
    }

    private func cleanupPlayer() {
        removeObservers()
        player?.pause()
        player = nil
        currentTime = 0
        duration = 0
    }

    private func removeObservers() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    private func downloadWithFallback(
        primary: URL,
        backup: URL?,
        destination: URL,
        loadID: UUID
    ) async throws -> URL {
        do {
            return try await download(url: primary, to: destination, loadID: loadID)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled || self.loadID != loadID { throw CancellationError() }
            if let backup {
                return try await download(url: backup, to: destination, loadID: loadID)
            }
            throw error
        }
    }

    private func download(url: URL, to destination: URL, loadID: UUID) async throws -> URL {
        let downloader = Downloader()
        activeDownloader?.cancel()
        activeDownloader = downloader
        defer {
            if activeDownloader === downloader { activeDownloader = nil }
        }
        return try await downloader.download(from: url, to: destination) { [weak self] progress in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadID == loadID else { return }
                if case .downloading = self.status {
                    self.status = .downloading(progress)
                }
            }
        }
    }

    private func chooseStream(from streams: [PlaybackStream], quality: String) -> PlaybackStream? {
        let matching = streams.filter { $0.label == quality }
        let pool = matching.isEmpty ? streams : matching
        return pool.sorted { streamScore($0) > streamScore($1) }.first
    }

    private func streamScore(_ stream: PlaybackStream) -> Int {
        var score = 0
        let codec = (stream.codec ?? "").lowercased()
        if ["h264", "avc", "avc1"].contains(codec) { score += 100 }
        if ["hevc", "h265", "hvc1"].contains(codec) { score += 50 }
        if stream.hls == true { score += 5 }
        score += (stream.height ?? 0) / 100
        return score
    }

    private func uniqueLabels(from streams: [PlaybackStream]) -> [String] {
        var seen: Set<String> = []
        var labels: [String] = []
        for stream in streams {
            let label = stream.label
            if seen.insert(label).inserted {
                labels.append(label)
            }
        }
        return labels
    }

    private func check(_ loadID: UUID) throws {
        if Task.isCancelled || self.loadID != loadID {
            throw CancellationError()
        }
    }
}
