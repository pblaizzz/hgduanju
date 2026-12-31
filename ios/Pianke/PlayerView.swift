import AVKit
import SwiftUI

struct PlayerView: View {
    @StateObject private var model: PlayerViewModel

    init(detail: DramaDetailResponse, startEpisodeId: String) {
        _model = StateObject(wrappedValue: PlayerViewModel(detail: detail, startEpisodeId: startEpisodeId))
    }

    var body: some View {
        VStack(spacing: 0) {
            playerArea
            ScrollView {
                controls
                    .padding(16)
            }
            .background(Color(.systemBackground))
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("第 \(model.currentEpisode.number) 集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task {
            model.startIfNeeded()
        }
        .onDisappear {
            model.stop()
        }
    }

    private var playerArea: some View {
        ZStack {
            Color.black
            if model.status == .ready, let player = model.player {
                VideoPlayer(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                statusOverlay
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: model.currentEpisode.vertical ? 430 : 240)
        .background(Color.black)
        .clipped()
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch model.status {
        case .fetching:
            VStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text("正在获取播放信息…")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            }
        case .downloading(let progress):
            VStack(spacing: 12) {
                ProgressView(value: progress)
                    .tint(.white)
                    .frame(width: 220)
                Text("正在下载到本地 \(Int(progress * 100))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
        case .decrypting:
            VStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text("正在本地解密视频…")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            }
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.8))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("重新尝试") {
                    model.retry()
                }
                .buttonStyle(.borderedProminent)
            }
        case .ready:
            if model.player != nil {
                ProgressView()
                    .tint(.white)
            } else {
                ProgressView()
                    .tint(.white)
            }
        case .idle:
            ProgressView()
                .tint(.white)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.detail.drama.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .firstTextBaseline) {
                Text("第 \(model.currentEpisode.number) 集")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(formatTime(model.currentTime)) / \(formatTime(model.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    model.playPrevious()
                } label: {
                    Label("上一集", systemImage: "backward.end.fill")
                }
                .buttonStyle(.bordered)
                .disabled(model.previousEpisode == nil || model.isBusy)

                Button {
                    model.playNext()
                } label: {
                    Label("下一集", systemImage: "forward.end.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.nextEpisode == nil || model.isBusy)

                Spacer()
            }

            Toggle("自动连播", isOn: $model.autoNext)

            if model.qualities.count > 1 {
                Picker(
                    "清晰度",
                    selection: Binding(
                        get: { model.selectedQuality },
                        set: { model.changeQuality($0) }
                    )
                ) {
                    ForEach(model.qualities, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
            }

            if model.isCached {
                Label("已在本地缓存", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Text("选集")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(model.detail.episodes) { episode in
                        episodeButton(episode)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func episodeButton(_ episode: Episode) -> some View {
        let isCurrent = episode.id == model.currentEpisode.id
        return Button {
            model.selectEpisode(episode)
        } label: {
            Text("\(episode.number)")
                .font(.footnote.weight(isCurrent ? .bold : .medium))
                .frame(width: 40, height: 40)
                .foregroundStyle(isCurrent ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isCurrent ? Color.piankeAccent : Color(.secondarySystemFill))
                )
                .opacity(episode.playable ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!episode.playable || model.isBusy)
    }

    private func formatTime(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "00:00" }
        let total = Int(value)
        let seconds = total % 60
        let minutes = total / 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
