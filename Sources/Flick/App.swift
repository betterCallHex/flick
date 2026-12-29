import AppKit
import Sparkle
import UniformTypeIdentifiers

@main
enum FlickApp {
    static func main() {
        let delegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let volumeKey = "volume"
    static let subtitlesKey = "showsSubtitles"
    static let firstFrameProbeVariable = "FLICK_FIRST_FRAME_FILE"
    static let playableContentTypes: [UTType] = [.movie, .video, .audiovisualContent, .audio]

    private let launch = LaunchEnvironment(environment: ProcessInfo.processInfo.environment)
    private var controller: PlayerWindowController?
    private var player: Player?
    private var firstFrameProbe: FirstFrameProbe?
    private var uploadStreams: PhoneUploadStreams?
    private var phoneWindow: PhoneWindowController?
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.make { [weak self] in self?.controller }
        try? FileManager.default.removeItem(at: launch.phoneVideosDirectory)
        HomebrewTools.exposeToChildProcesses()
        UserDefaults.standard.register(defaults: [Self.volumeKey: 100.0, Self.subtitlesKey: true])
        do {
            try startPlayer()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        controller?.open(urls)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let controller, !controller.hasFile else { return }
        controller.showLibrary()
        guard !launch.isDriven else { return }
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.discardPhoneUpload()
        try? FileManager.default.removeItem(at: launch.phoneVideosDirectory)
        guard let player else { return }
        controller?.recordProgress()
        player.saveResumePoint()
        UserDefaults.standard.set(player.state.volume, forKey: Self.volumeKey)
        UserDefaults.standard.set(player.state.subtitles.isVisible, forKey: Self.subtitlesKey)
    }

    @objc func checkForUpdates(_ sender: Any?) {
        updater.checkForUpdates(sender)
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.playableContentTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        controller?.open(panel.urls)
    }

    @objc func openLocation(_ sender: Any?) {
        guard let url = LinkPrompt.ask(title: "Open a video link", button: "Play") else { return }
        controller?.open([url])
    }

    @objc func playFromPhone(_ sender: Any?) {
        let phoneWindow = phoneWindow ?? makePhoneWindow()
        self.phoneWindow = phoneWindow
        phoneWindow.present()
    }

    private func makePhoneWindow() -> PhoneWindowController {
        let phoneWindow = PhoneWindowController(destination: launch.phoneVideosDirectory)
        phoneWindow.onLink = { [weak self] url in self?.controller?.open([url]) }
        phoneWindow.onUploadStarted = { [weak self] upload in
            self?.uploadStreams?.add(upload)
            self?.controller?.play(upload)
        }
        return phoneWindow
    }

    private func startPlayer() throws {
        let defaults = UserDefaults.standard
        let options = Player.options(
            watchLaterDirectory: launch.watchLaterDirectory,
            volume: defaults.double(forKey: Self.volumeKey),
            showsSubtitles: defaults.bool(forKey: Self.subtitlesKey),
            isMuted: launch.isDriven
        )
        let mpv = try Mpv(options: options)
        uploadStreams = PhoneUploadStreams(mpv: mpv)
        let player = Player(mpv: mpv)
        let videoLayer = try VideoLayer(mpv: mpv)
        self.player = player
        let library = Library(file: launch.libraryFile)
        let controller = PlayerWindowController(
            player: player,
            library: library,
            videoLayer: videoLayer,
            snapshotsDirectory: launch.snapshotsDirectory,
            mediaKeys: launch.isDriven ? nil : MediaKeys()
        )
        self.controller = controller
        firstFrameProbe = FirstFrameProbe(environment: ProcessInfo.processInfo.environment)
        firstFrameProbe?.attach(to: videoLayer, controller: controller)
    }
}

struct LaunchEnvironment {
    static let driveDirectoryVariable = "FLICK_DRIVE_DIR"

    let dataDirectory: URL
    let isDriven: Bool

    init(environment: [String: String]) {
        guard let path = environment[Self.driveDirectoryVariable] else {
            dataDirectory = URL.applicationSupportDirectory.appending(component: "Flick")
            isDriven = false
            return
        }
        dataDirectory = URL(fileURLWithPath: path, isDirectory: true)
        isDriven = true
    }

    var watchLaterDirectory: URL { dataDirectory.appending(component: "watch_later") }
    var libraryFile: URL { dataDirectory.appending(component: "library.json") }
    var snapshotsDirectory: URL { isDriven ? dataDirectory : .picturesDirectory }
    var phoneVideosDirectory: URL { (isDriven ? dataDirectory : .temporaryDirectory).appending(component: "From Phone") }
}

enum LinkPrompt {
    static func ask(title: String, button: String) -> URL? {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
        field.placeholderString = "https://www.youtube.com/watch?v=…"
        field.stringValue = NSPasteboard.general.string(forType: .string).flatMap(URL.init(webVideoString:))?.absoluteString ?? ""
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "YouTube, Loom, Vimeo, public Drive or Dropbox links, or a direct video URL."
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        guard let url = URL(webVideoString: field.stringValue) else {
            NSSound.beep()
            return nil
        }
        return url
    }
}

final class FirstFrameProbe {
    private let path: String
    private var frameDrawnAt: Date?
    private var windowShownAt: Date?

    init?(environment: [String: String]) {
        guard let path = environment[AppDelegate.firstFrameProbeVariable] else { return nil }
        self.path = path
    }

    func attach(to videoLayer: VideoLayer, controller: PlayerWindowController) {
        videoLayer.onFirstFrame = { [self] in
            let drawnAt = Date()
            DispatchQueue.main.async { [self] in
                frameDrawnAt = drawnAt
                reportOnceVisible()
            }
        }
        controller.onReveal = { [self] in
            windowShownAt = Date()
            reportOnceVisible()
        }
    }

    private func reportOnceVisible() {
        guard let frameDrawnAt, let windowShownAt else { return }
        let visibleAt = max(frameDrawnAt, windowShownAt)
        let milliseconds = Int((visibleAt.timeIntervalSince1970 * 1000).rounded())
        try? String(milliseconds).write(toFile: path, atomically: true, encoding: .utf8)
        _exit(0)
    }
}
