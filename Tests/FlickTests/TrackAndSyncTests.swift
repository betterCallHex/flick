import AppKit
import Testing
@testable import Flick

@Suite(.serialized)
struct TrackAndSyncTests {
    @Test func switchesBetweenAudioTracks() async throws {
        let session = try await openedSession()
        let opened = try await session.waitUntil { $0.audioTracks.count == 2 }
        #expect(opened.audioTracks.map(\.language) == ["eng", "fre"])

        session.perform { $0.selectAudioTrack(2) }

        let switched = try await session.waitUntil { $0.audioTracks.last?.isSelected == true }
        #expect(switched.audioTracks.first?.isSelected == false)
    }

    @Test func listsChaptersAndSkipsBetweenThem() async throws {
        let session = try await openedSession()
        let opened = try await session.waitUntil { !$0.chapters.isEmpty }
        #expect(opened.chapters == [Chapter(title: "Intro", start: 0), Chapter(title: "Middle", start: 4)])
        session.perform { $0.mpv.set("pause", true) }

        session.perform { $0.skipChapter(forward: true) }

        let skipped = try await session.waitUntil { $0.position >= 3.9 }
        #expect(skipped.currentChapter == 1)
    }

    @Test func addsASubtitleFileAndShowsIt() async throws {
        let session = try await openedSession()
        let subtitles = try temporaryDirectory().appending(path: "words.srt")
        try "1\n00:00:00,000 --> 00:00:08,000\nHello\n".write(to: subtitles, atomically: true, encoding: .utf8)
        var isAdded = false

        session.perform { isAdded = $0.addSubtitles(from: subtitles) }

        #expect(isAdded)
        try await session.waitUntil(\.subtitles.isShowing)
    }

    @Test func saysWhenASubtitleFileCantBeRead() async throws {
        let session = try await openedSession()
        var isAdded = true
        session.perform { isAdded = $0.addSubtitles(from: URL(fileURLWithPath: "/tmp/missing-\(UUID()).srt")) }
        #expect(!isAdded)
    }

    @Test func syncAndShapeChangesEndWithTheirFile() async throws {
        let session = try await openedSession()
        var delays: [Int] = []
        session.perform { player in
            delays.append(player.delay(.subtitles, byMilliseconds: 50))
            delays.append(player.delay(.subtitles, byMilliseconds: 50))
            delays.append(player.delay(.audio, byMilliseconds: -50))
            player.setAspectRatio(.square)
        }
        #expect(delays == [50, 100, -50])
        let square = try await session.waitUntil { $0.shape.size.map { $0.width == $0.height } ?? false }
        #expect(square.aspectRatio == .square)

        let next = try await session.open(try VideoFixture.shared())
        #expect(next.aspectRatio == .original)
        try await session.waitUntil { $0.shape.size?.hasSameShape(as: CGSize(width: 4, height: 3)) == true }
        session.perform { player in
            #expect(player.delay(.subtitles, byMilliseconds: 0) == 0)
            #expect(player.delay(.audio, byMilliseconds: 0) == 0)
        }
    }

    @Test func remembersSyncForAFileThatIsResumed() async throws {
        let session = try await openedSession()
        session.perform { player in
            _ = player.delay(.subtitles, byMilliseconds: 250)
            player.seek(to: 6, precise: true)
        }
        try await session.waitUntil { abs($0.position - 6) < 0.4 && $0.duration > 12 }
        try await session.open(try VideoFixture.shared())

        try await session.open(try MultiTrackFixture.shared())

        session.perform { #expect($0.delay(.subtitles, byMilliseconds: 0) == 250) }
    }

    @Test func keepsTheSpeedForTheNextFile() async throws {
        let session = try await openedSession()
        session.perform { $0.changeSpeed(by: 1) }
        try await session.waitUntil { $0.speed == 2 }

        let next = try await session.open(try VideoFixture.shared())

        #expect(next.speed == 2)
    }

    @Test func repeatsAFileThatLoops() async throws {
        let session = try await openedSession()
        session.perform { player in
            player.setLoopsFile(true)
            player.seek(to: player.state.duration - 0.5, precise: true)
        }
        try await session.waitUntil { $0.position > 10 }

        let restarted = try await session.waitUntil { $0.position < 3 }

        #expect(!restarted.isAtEnd && !restarted.isPaused)
    }

    @Test func draggingTheVolumeWhileMutedUnmutes() async throws {
        let session = try await openedSession()
        session.perform { $0.toggleMute() }
        try await session.waitUntil(\.isMuted)

        session.perform { $0.setVolume(30) }

        let state = try await session.waitUntil { !$0.isMuted && $0.volume == 30 }
        #expect(state.volume == 30)
    }

    @Test func savesTheFrameOnScreenAsAnImage() async throws {
        let session = try await openedSession()
        try await session.waitUntil(\.hasStartedPlaying)
        let file = try temporaryDirectory().appending(path: "frame.png")

        #expect(await session.saveSnapshot(to: file))

        let image = try #require(NSBitmapImageRep(data: try Data(contentsOf: file)))
        #expect(image.pixelsWide == 320 && image.pixelsHigh == 240)
    }

    private func openedSession() async throws -> HeadlessSession {
        let session = try HeadlessSession(watchLater: try temporaryDirectory())
        try await session.open(try MultiTrackFixture.shared())
        return session
    }
}

enum MultiTrackFixture {
    private static let generated = Result { try generate() }

    static func shared() throws -> URL {
        try generated.get()
    }

    private static func generate() throws -> URL {
        let directory = try temporaryDirectory()
        let metadata = directory.appending(path: "chapters.txt")
        try """
        ;FFMETADATA1
        [CHAPTER]
        TIMEBASE=1/1
        START=0
        END=4
        title=Intro
        [CHAPTER]
        TIMEBASE=1/1
        START=4
        END=16
        title=Middle
        """.write(to: metadata, atomically: true, encoding: .utf8)
        let video = directory.appending(path: "tracks.mkv")
        try VideoFixture.runFFmpeg([
            "-f", "lavfi", "-i", "testsrc2=size=320x240:rate=30:duration=16",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=16",
            "-f", "lavfi", "-i", "sine=frequency=880:duration=16",
            "-i", metadata.path, "-map_metadata", "3", "-map", "0:v", "-map", "1:a", "-map", "2:a",
            "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=fre",
            "-c:v", "libx264", "-g", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", video.path,
        ])
        return video
    }
}
