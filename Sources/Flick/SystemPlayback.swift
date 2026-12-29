import Foundation
import MediaPlayer

final class DisplaySleepBlocker {
    private var activity: NSObjectProtocol?

    func update(isPlaying: Bool) {
        guard isPlaying != (activity != nil) else { return }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
            return
        }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing a video")
    }
}

struct NowPlaying: Equatable {
    static let driftToleranceSeconds = 2.0

    var title: String
    var duration: Double
    var position: Double
    var rate: Double
    var measuredAt: Date

    init?(_ state: PlaybackState, now: Date = Date()) {
        guard let url = state.url, !state.isLoading, state.loadFailure == nil else { return nil }
        title = url.isFileURL ? url.deletingPathExtension().lastPathComponent : state.title ?? url.displayHost
        duration = state.duration
        position = state.position
        rate = state.isPlaying ? state.speed : 0
        measuredAt = now
    }

    func isPredicted(by earlier: NowPlaying) -> Bool {
        guard title == earlier.title, duration == earlier.duration, rate == earlier.rate else { return false }
        let expected = earlier.position + measuredAt.timeIntervalSince(earlier.measuredAt) * rate
        return abs(position - expected) < Self.driftToleranceSeconds
    }
}

final class MediaKeys {
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    private var isPlaying = false
    private var shown: NowPlaying?
    private var shownQueue: PlayQueue?

    init() {
        let center = MPRemoteCommandCenter.shared()
        handle(center.playCommand) { keys, _ in keys.onPlay?() }
        handle(center.pauseCommand) { keys, _ in keys.onPause?() }
        handle(center.togglePlayPauseCommand) { keys, _ in keys.isPlaying ? keys.onPause?() : keys.onPlay?() }
        handle(center.nextTrackCommand) { keys, _ in keys.onNext?() }
        handle(center.previousTrackCommand) { keys, _ in keys.onPrevious?() }
        handle(center.changePlaybackPositionCommand) { keys, event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return }
            keys.onSeek?(event.positionTime)
        }
    }

    func update(_ playing: NowPlaying?, queue: PlayQueue) {
        if queue != shownQueue {
            shownQueue = queue
            MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = queue.next != nil
            MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = queue.previous != nil
        }
        isPlaying = (playing?.rate ?? 0) > 0
        if let playing, let shown, playing.isPredicted(by: shown) { return }
        guard playing != nil || shown != nil else { return }
        shown = playing
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = playing?.info
        center.playbackState = playing == nil ? .stopped : isPlaying ? .playing : .paused
    }

    private func handle(_ command: MPRemoteCommand, _ action: @escaping (MediaKeys, MPRemoteCommandEvent) -> Void) {
        command.addTarget { [weak self] event in
            guard let self else { return .commandFailed }
            action(self, event)
            return .success
        }
    }
}

extension NowPlaying {
    var info: [String: Any] {
        [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
    }
}
