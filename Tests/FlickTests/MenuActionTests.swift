import AppKit
import Testing
@testable import Flick

@MainActor
@Suite(.serialized)
struct MenuActionTests {
    @Test func picksAnAudioTrackAndAChapter() async throws {
        let app = try await MenuDriver.playing(MultiTrackFixture.shared())
        try await app.waitUntil { $0.audioTracks.count == 2 && $0.chapters.count == 2 }

        try app.choose("Audio", "Audio Track", "French")
        try await app.waitUntil { $0.audioTracks.last?.isSelected == true }

        try app.choose("Playback", "Chapters", "Middle  (0:04)")
        try await app.waitUntil { $0.currentChapter == 1 }
    }

    @Test func theMediaPlayAndPauseKeysOnlyChangeWhatTheyName() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        app.controller.setPlaying(false)
        try await app.waitUntil(\.isPaused)
        app.controller.setPlaying(false)
        #expect(app.controller.player.mpv.string("pause") == "yes")

        app.controller.setPlaying(true)
        try await app.waitUntil { !$0.isPaused }
        app.controller.setPlaying(true)
        #expect(app.controller.player.mpv.string("pause") == "no")
    }

    @Test func changesTheAspectRatioAndTicksIt() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        try app.choose("Video", "Aspect Ratio", "16:9")

        try await app.waitUntil { $0.shape.size?.hasSameShape(as: CGSize(width: 16, height: 9)) == true }
        #expect(try app.item("Video", "Aspect Ratio", "16:9").state == .on)
        #expect(try app.item("Video", "Aspect Ratio", "Original").state == .off)
    }

    @Test func resizesTheWindowToTheVideo() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        try app.choose("Video", "Double Size")

        #expect(app.window.frame.size == CGSize(width: 640, height: 480))
    }

    @Test func theWindowShrinksToItsSmallestSizeWithEveryControlShowing() async throws {
        let app = try await MenuDriver.playing(MultiTrackFixture.shared())
        app.controller.queue = PlayQueue([URL(fileURLWithPath: "/tmp/1.mp4"), URL(fileURLWithPath: "/tmp/2.mp4")])

        app.window.setContentSize(app.window.minSize)
        app.window.layoutIfNeeded()

        #expect(app.window.frame.width == app.window.minSize.width)
    }

    @Test func floatsAndStopsFloating() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        try app.choose("Video", "Float on Top")
        #expect(app.window.level == .floating)
        #expect(try app.item("Video", "Float on Top").state == .on)

        try app.choose("Video", "Float on Top")
        #expect(app.window.level == .normal)
    }

    @Test func savesASnapshotNamedAfterTheVideo() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())
        app.controller.player.mpv.set("pause", true)

        try app.choose("Video", "Snapshot")

        try await app.waitUntil { _ in !app.snapshots.isEmpty }
        #expect(app.snapshots.first?.hasPrefix(try VideoFixture.shared().deletingPathExtension().lastPathComponent) == true)
    }

    @Test func turnsOneRepeatModeOnAtATime() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        try app.choose("Playback", "Repeat One")
        try app.choose("Playback", "Repeat All")
        #expect(try app.item("Playback", "Repeat One").state == .off)
        #expect(try app.item("Playback", "Repeat All").state == .on)

        try app.choose("Playback", "Repeat All")
        #expect(app.controller.queue.repeatMode == .off)
    }

    @Test func offersOnlyWhatTheVideoHas() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())

        #expect(!app.isEnabled(try app.item("Playback", "Next")))
        #expect(!app.isEnabled(try app.item("Playback", "Next Chapter")))
        #expect(!app.isEnabled(try app.item("Subtitles", "Subtitles 50 ms Later")))
        #expect(try app.item("Audio", "Audio Track", "None").action == nil)
    }

    @Test func listsWhatWasPlayedRecentlyButNotWhatWasOnlySaved() async throws {
        let app = try await MenuDriver.playing(VideoFixture.shared())
        app.controller.library.notePlayed(URL(fileURLWithPath: "/tmp/Seen.mp4"))
        app.controller.library.save(URL(fileURLWithPath: "/tmp/Saved for later.mp4"))

        #expect(try app.titles("File", "Open Recent") == ["Seen"])
    }
}

@MainActor
final class MenuDriver {
    let controller: PlayerWindowController
    private let menu: NSMenu
    private let snapshotsDirectory: URL

    static func playing(_ url: URL) async throws -> MenuDriver {
        let driver = try MenuDriver()
        driver.controller.player.open(url)
        try await driver.waitUntil { $0.url == url && $0.shape.size != nil && !$0.isLoading }
        return driver
    }

    private init() throws {
        let directory = try temporaryDirectory()
        snapshotsDirectory = directory.appending(path: "snapshots")
        try FileManager.default.createDirectory(at: snapshotsDirectory, withIntermediateDirectories: true)
        let options = Player.options(watchLaterDirectory: directory, volume: 0) + [("ao", "null")]
        let mpv = try Mpv(options: options)
        let controller = PlayerWindowController(
            player: Player(mpv: mpv),
            library: Library(file: directory.appending(path: "library.json")),
            videoLayer: try VideoLayer(mpv: mpv),
            snapshotsDirectory: snapshotsDirectory,
            mediaKeys: nil
        )
        self.controller = controller
        _ = NSApplication.shared
        menu = MainMenu.make { [weak controller] in controller }
        controller.libraryView.isHidden = true
    }

    var window: NSWindow { controller.window! }

    var snapshots: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: snapshotsDirectory.path)) ?? []
    }

    func item(_ path: String...) throws -> NSMenuItem {
        try item(path)
    }

    func choose(_ path: String...) throws {
        let item = try item(path)
        #expect(isEnabled(item))
        #expect(NSApplication.shared.sendAction(try #require(item.action), to: controller, from: item))
    }

    func titles(_ path: String...) throws -> [String] {
        try submenu(of: path).items.map(\.title)
    }

    func isEnabled(_ item: NSMenuItem) -> Bool {
        controller.validateMenuItem(item)
    }

    func waitUntil(_ condition: (PlaybackState) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(controller.player.state) {
            guard ContinuousClock.now < deadline else { throw HeadlessSessionTimeout(lastState: controller.player.state) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func item(_ path: [String]) throws -> NSMenuItem {
        let item = try #require(try submenu(of: path.dropLast()).items.first { $0.title == path.last })
        _ = controller.validateMenuItem(item)
        return item
    }

    private func submenu(of path: [String]) throws -> NSMenu {
        var current = try #require(menu.items.compactMap(\.submenu).first { $0.title == path.first })
        for title in path.dropFirst() {
            current = try #require(current.items.first { $0.title == title }?.submenu)
        }
        current.delegate?.menuNeedsUpdate?(current)
        return current
    }
}
