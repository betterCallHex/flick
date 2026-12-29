import AppKit
import UniformTypeIdentifiers

extension PlayerWindowController {
    @objc func jumpToTime(_ sender: Any?) {
        guard let seconds = TimePrompt.ask(current: player.state.position) else { return }
        player.seek(to: seconds, precise: true)
        revealChrome()
    }

    @objc func skipToNextChapter(_ sender: Any?) {
        player.skipChapter(forward: true)
        revealChrome()
    }

    @objc func skipToPreviousChapter(_ sender: Any?) {
        player.skipChapter(forward: false)
        revealChrome()
    }

    @objc func pickChapter(_ sender: NSMenuItem) {
        let chapter = player.state.chapters[sender.tag]
        player.seek(to: chapter.start, precise: true)
        chrome.showHud(chapter.title)
        revealChrome()
    }

    @objc func pickAudioTrack(_ sender: NSMenuItem) {
        player.selectAudioTrack(sender.tag)
        chrome.showHud(sender.title)
    }

    @objc func shiftAudio(_ sender: NSMenuItem) {
        showDelay(player.delay(.audio, byMilliseconds: sender.tag), of: "Audio")
    }

    @objc func shiftSubtitles(_ sender: NSMenuItem) {
        showDelay(player.delay(.subtitles, byMilliseconds: sender.tag), of: "Subtitles")
    }

    private func showDelay(_ milliseconds: Int, of stream: String) {
        guard milliseconds != 0 else { return chrome.showHud("\(stream) in Sync") }
        chrome.showHud("\(stream) \(abs(milliseconds)) ms \(milliseconds > 0 ? "Later" : "Earlier")")
    }

    @objc func chooseSubtitleFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = SubtitleFile.openableExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.directoryURL = player.state.url.flatMap { $0.isFileURL ? $0.deletingLastPathComponent() : nil }
        guard panel.runModal() == .OK, let file = panel.url else { return }
        addSubtitles([file])
    }

    func addSubtitles(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard hasFile, !isLibraryShowing else {
            chrome.showHud("Play a video first, then add its subtitles", seconds: Self.messageSeconds)
            return
        }
        for file in files {
            let isAdded = player.addSubtitles(from: file)
            chrome.showHud(isAdded ? file.lastPathComponent : "Can’t read “\(file.lastPathComponent)”", seconds: Self.messageSeconds)
        }
    }

    @objc func pickAspectRatio(_ sender: NSMenuItem) {
        guard let aspectRatio = AspectRatio(rawValue: sender.title) else { return }
        player.setAspectRatio(aspectRatio)
        chrome.showHud(aspectRatio.rawValue)
    }

    @objc func resizeVideo(_ sender: NSMenuItem) {
        guard let videoSize = player.state.shape.size, let size = VideoSize(rawValue: sender.tag) else { return }
        windowFit.resize(videoSize, to: size)
    }

    @objc func toggleFloating(_ sender: Any?) {
        guard let window else { return }
        window.level = isFloating ? .normal : .floating
        chrome.showHud(isFloating ? "Floating on Top" : "Not Floating")
    }

    var isFloating: Bool { window?.level == .floating }

    @objc func takeSnapshot(_ sender: Any?) {
        let file = snapshotsDirectory.appending(component: Self.snapshotName(for: player.state))
        Task { @MainActor [player, chrome, snapshotsDirectory] in
            let isSaved = await player.saveSnapshot(to: file)
            chrome.showHud(isSaved ? "Snapshot saved in \(snapshotsDirectory.lastPathComponent)" : "Can’t save a snapshot", seconds: Self.messageSeconds)
        }
    }

    static func snapshotName(for state: PlaybackState) -> String {
        let videoName = state.url?.isFileURL == true ? state.url?.deletingPathExtension().lastPathComponent : state.title
        let milliseconds = Int((state.position * 1000).rounded()) % 1000
        let time = "\(state.position.clockText).\(String(format: "%03d", milliseconds))"
        return "\(videoName ?? "Video") \(time).png"
            .replacing("/", with: "-")
            .replacing(":", with: ".")
    }
}

enum TimePrompt {
    static func ask(current: TimeInterval) -> TimeInterval? {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        field.stringValue = current.clockText
        let alert = NSAlert()
        alert.messageText = "Jump to time"
        alert.informativeText = "For example 12:30 or 1:02:30."
        alert.accessoryView = field
        alert.addButton(withTitle: "Jump")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        guard let seconds = TimeInterval(clockText: field.stringValue) else {
            NSSound.beep()
            return nil
        }
        return seconds
    }
}

extension TimeInterval {
    init?(clockText: String) {
        let parts = clockText.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Double($0) }.filter { $0.isFinite && $0 >= 0 }
        guard numbers.count == parts.count, numbers.count <= 3 else { return nil }
        self = numbers.reduce(0) { $0 * 60 + $1 }
    }
}
