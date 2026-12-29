import Foundation
import Testing
@testable import Flick

struct PlayQueueTests {
    let first = URL(fileURLWithPath: "/tmp/1.mp4")
    let second = URL(fileURLWithPath: "/tmp/2.mp4")
    let third = URL(fileURLWithPath: "/tmp/3.mp4")

    @Test func playsEachItemInOrderThenStops() {
        var queue = PlayQueue([first, second, third])
        #expect(queue.moveToNext() == second)
        #expect(queue.moveToNext() == third)
        #expect(queue.place == "3 of 3")
        #expect(queue.moveToNext() == nil)
        #expect(queue.place == "3 of 3")
    }

    @Test func goesBackToThePreviousItem() {
        var queue = PlayQueue([first, second])
        #expect(queue.moveToPrevious() == nil)
        _ = queue.moveToNext()
        #expect(queue.moveToPrevious() == first)
    }

    @Test func repeatAllWrapsAroundBothEnds() {
        var queue = PlayQueue([first, second], repeatMode: .all)
        #expect(queue.moveToPrevious() == second)
        #expect(queue.moveToNext() == first)
    }

    @Test func aSingleItemHasNoNeighboursAndLoopsWhenRepeating() {
        #expect(PlayQueue([first]).next == nil)
        #expect(!PlayQueue([first]).loopsCurrentItem)
        #expect(PlayQueue([first], repeatMode: .all).next == nil)
        #expect(PlayQueue([first], repeatMode: .all).loopsCurrentItem)
        #expect(PlayQueue([first, second], repeatMode: .one).loopsCurrentItem)
        #expect(!PlayQueue([first, second], repeatMode: .all).loopsCurrentItem)
    }
}

@MainActor
struct ControlBarTests {
    @Test(arguments: [328, 720])
    func fitsEveryControlIntoTheBar(width: CGFloat) throws {
        let controls = ControlsView(frame: .zero)
        controls.show(PlayQueue([URL(fileURLWithPath: "/tmp/1.mp4"), URL(fileURLWithPath: "/tmp/2.mp4")]))
        controls.update(with: PlaybackState(position: 60, duration: 600, volume: 40))

        let image = try OffscreenRender.png(of: controls, size: NSSize(width: width, height: 44))

        #expect(controls.frame.width == width)
        if let directory = ProcessInfo.processInfo.environment["FLICK_SNAPSHOT_DIR"] {
            try image.write(to: URL(fileURLWithPath: directory).appending(path: "controls-\(Int(width)).png"))
        }
    }

    @Test func showsHowLoudItIs() {
        #expect(VolumeControl.symbolName(volume: 80, isMuted: true) == "speaker.slash.fill")
        #expect(VolumeControl.symbolName(volume: 0, isMuted: false) == "speaker.fill")
        #expect(VolumeControl.symbolName(volume: 30, isMuted: false) == "speaker.wave.1.fill")
        #expect(VolumeControl.symbolName(volume: 80, isMuted: false) == "speaker.wave.2.fill")
    }
}

struct NowPlayingTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func isNothingWhileAVideoLoads() {
        #expect(NowPlaying(PlaybackState()) == nil)
        #expect(NowPlaying(PlaybackState().startingNewFile(URL(fileURLWithPath: "/tmp/1.mp4"))) == nil)
    }

    @Test func onlyAJumpOrAChangeNeedsAnUpdate() throws {
        let shown = try #require(NowPlaying(playing(at: 10), now: start))

        #expect(try #require(NowPlaying(playing(at: 15), now: start + 5)).isPredicted(by: shown))
        #expect(!(try #require(NowPlaying(playing(at: 60), now: start + 5)).isPredicted(by: shown)))

        var paused = playing(at: 15)
        paused.isPaused = true
        #expect(!(try #require(NowPlaying(paused, now: start + 5)).isPredicted(by: shown)))
    }

    private func playing(at position: Double) -> PlaybackState {
        PlaybackState(url: URL(fileURLWithPath: "/tmp/1.mp4"), hasStartedPlaying: true, position: position, duration: 600)
    }
}

struct PlaybackToolsTests {
    @Test(arguments: [
        ("90", 90), ("12:30", 750), ("1:02:30", 3750), (" 0:05 ", 5), ("1:30.5", 90.5),
    ] as [(String, Double)])
    func readsATimeTheWayItIsWritten(text: String, seconds: Double) {
        #expect(TimeInterval(clockText: text) == seconds)
    }

    @Test(arguments: ["", "abc", "1:", "-5", "1:2:3:4", "nan"])
    func turnsAwayTextThatIsNotATime(text: String) {
        #expect(TimeInterval(clockText: text) == nil)
    }

    @Test func namesASnapshotAfterTheVideoAndItsPosition() {
        let file = PlaybackState(url: URL(fileURLWithPath: "/tmp/Trip.mkv"), title: "ignored", position: 75.25)
        let link = PlaybackState(url: URL(string: "https://youtu.be/x")!, title: "A/B: test", position: 3)
        #expect(PlayerWindowController.snapshotName(for: file) == "Trip 1.15.250.png")
        #expect(PlayerWindowController.snapshotName(for: link) == "A-B. test 0.03.000.png")
    }

    @Test func sizesTheWindowToTheVideoWithinTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 944)
        let minimum = CGSize(width: 360, height: 220)
        func size(_ size: VideoSize, of video: CGSize) -> CGSize {
            NSRect(video: video, at: size, minimum: minimum, centeredAt: CGPoint(x: 756, y: 472), within: screen).size
        }
        #expect(size(.normal, of: CGSize(width: 1280, height: 720)) == CGSize(width: 1280, height: 720))
        #expect(size(.half, of: CGSize(width: 1280, height: 720)) == CGSize(width: 640, height: 360))
        #expect(size(.double, of: CGSize(width: 1280, height: 720)).width == 1512)
        #expect(size(.fitScreen, of: CGSize(width: 640, height: 360)).width == 1512)
        #expect(size(.half, of: CGSize(width: 640, height: 360)) == CGSize(width: 391, height: 220))
    }
}
