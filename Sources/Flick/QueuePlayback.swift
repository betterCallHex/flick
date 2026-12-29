import AppKit

extension PlayerWindowController {
    func open(_ urls: [URL]) {
        let subtitles = urls.filter(\.isSubtitleFile)
        let videos = urls.filter { !$0.isSubtitleFile }
        guard let first = videos.first else { return addSubtitles(subtitles) }
        queue = PlayQueue(videos, repeatMode: queue.repeatMode)
        playQueued(first)
    }

    func playNextAfterEnd() {
        guard !chrome.controls.isScrubbing, let next = queue.moveToNext() else { return }
        playQueued(next)
    }

    @objc func playNext(_ sender: Any?) {
        skip(to: queue.moveToNext())
    }

    @objc func playPrevious(_ sender: Any?) {
        skip(to: queue.moveToPrevious())
    }

    private func skip(to url: URL?) {
        guard let url else { return }
        playQueued(url)
        chrome.showHud(queue.place)
    }

    @objc func toggleRepeatOne(_ sender: Any?) {
        toggleRepeat(.one, named: "Repeat One")
    }

    @objc func toggleRepeatAll(_ sender: Any?) {
        toggleRepeat(.all, named: "Repeat All")
    }

    private func toggleRepeat(_ mode: PlayQueue.RepeatMode, named name: String) {
        let turnsOff = queue.repeatMode == mode
        queue.repeatMode = turnsOff ? .off : mode
        chrome.showHud(turnsOff ? "Repeat Off" : name)
    }
}
