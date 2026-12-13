import Foundation
import Testing
@testable import Flick

struct SubtitleTrackTests {
    @Test func readsOnlySubtitleTracksFromMpvsTrackList() {
        let json = #"[{"id":1,"type":"video","selected":true},{"id":1,"type":"sub","lang":"de","selected":false},{"id":2,"type":"sub","lang":"en","selected":true}]"#
        #expect(SubtitleTrack.tracks(inTrackList: json) == [
            SubtitleTrack(id: 1, language: "de", isSelected: false),
            SubtitleTrack(id: 2, language: "en", isSelected: true),
        ])
    }

    @Test(arguments: [
        ("fr", nil, "French"),
        ("eng", "SDH", "English (SDH)"),
        ("en", "English", "English"),
        ("en-orig", "English (Original)", "English (Original)"),
        ("ar", "ar.srt", "Arabic"),
        ("und", nil, "Track 3"),
        (nil, "Commentary", "Commentary"),
    ] as [(String?, String?, String)])
    func namesATrackByItsLanguageAndTitle(language: String?, title: String?, name: String) {
        let track = SubtitleTrack(id: 3, language: language, title: title, isSelected: false)
        #expect(track.name(in: Locale(identifier: "en_US")) == name)
    }

    @Test func shortNameIsTheLanguageCode() {
        #expect(SubtitleTrack(id: 1, language: "pt-BR", isSelected: false).shortName == "PT")
        #expect(SubtitleTrack(id: 1, language: nil, isSelected: false).shortName == "CC")
    }

    @Test func picksTheTrackInTheReadersLanguage() {
        let tracks = [SubtitleTrack(id: 1, language: "de", isSelected: false), SubtitleTrack(id: 2, language: "eng", isSelected: false)]
        #expect(SubtitleTrack.preferred(among: tracks, languages: ["en-GB", "de"])?.id == 2)
    }

    @Test func fallsBackToTheFirstTrackWhenNoLanguageMatches() {
        let tracks = [SubtitleTrack(id: 1, language: "ar", isSelected: false), SubtitleTrack(id: 2, language: nil, isSelected: false)]
        #expect(SubtitleTrack.preferred(among: tracks, languages: ["fr"])?.id == 1)
    }

    @Test func addsTheSitesOwnSubtitlesThatYtdlLeftOut() throws {
        let json = #"""
        {"requested_subtitles": {"en": {"ext": "vtt", "url": "https://s/en.vtt"}},
         "subtitles": {
           "en": [{"ext": "vtt", "url": "https://s/en.vtt"}],
           "ar": [{"ext": "json3", "url": "https://s/ar.json3"}, {"ext": "vtt", "url": "https://s/ar.vtt", "name": "Arabic"}, {"ext": "srv3", "url": "https://s/ar.srv3"}],
           "fr": [{"ext": "srt", "url": "https://s/fr.srt"}],
           "es": [{"ext": "vtt", "url": "https://s/es.m3u8", "protocol": "m3u8_native"}],
           "de": [{"ext": "json3", "url": "https://s/de.json3"}],
           "ja": [{"ext": "vtt", "url": "file:///etc/passwd"}],
           "live_chat": [{"ext": "json", "url": "https://s/chat"}]
         }}
        """#
        let subtitles = try #require(YtdlInfo(json: json)).subtitlesLeftOut
        #expect(subtitles == [
            WebSubtitle(language: "ar", title: "Arabic", codec: "webvtt", url: "https://s/ar.vtt"),
            WebSubtitle(language: "es", title: "vtt", codec: "webvtt", url: "https://s/es.m3u8"),
            WebSubtitle(language: "fr", title: "srt", codec: "subrip", url: "https://s/fr.srt"),
        ])
        #expect(subtitles[0].mpvTarget == "edl://!no_clip;!delay_open,media_type=sub,codec=webvtt;%16%https://s/ar.vtt")
    }

    @Test func asksYtdlForCaptionsInTheReadersLanguagesAndTheSpokenOne() {
        #expect(WebSubtitles.ytdlRawOptions(languages: ["fr-CA", "fr-FR", "en-US"]) == "sub-langs=[fr,en,.*-orig],write-auto-subs=")
    }
}

@Suite(.serialized)
struct SubtitleToggleTests {
    @Test func hidesAndShowsSubtitlesNextToALocalFile() async throws {
        let session = try HeadlessSession(watchLater: try temporaryDirectory())
        let opened = try await session.open(try SubtitledVideoFixture.make())
        #expect(opened.subtitles.isShowing)

        session.perform { $0.toggleSubtitles() }
        try await session.waitUntil { !$0.subtitles.isShowing }

        session.perform { $0.toggleSubtitles() }
        try await session.waitUntil(\.subtitles.isShowing)
    }

    @Test func turningSubtitlesOnPicksATrackWhenNoneIsSelected() async throws {
        let session = try HeadlessSession(watchLater: try temporaryDirectory())
        try await session.open(try SubtitledVideoFixture.make())
        session.perform { $0.mpv.set("sid", "no") }
        try await session.waitUntil { $0.subtitles.hasSubtitles && !$0.subtitles.isShowing }

        session.perform { $0.toggleSubtitles() }
        try await session.waitUntil(\.subtitles.isShowing)
    }

    @Test func switchesToAnotherLanguage() async throws {
        let session = try HeadlessSession(watchLater: try temporaryDirectory())
        try await session.open(try SubtitledVideoFixture.make(languages: ["en", "ar"]))
        session.perform { $0.mpv.set("sub-visibility", false) }
        let hidden = try await session.waitUntil { $0.subtitles.tracks.count == 2 && !$0.subtitles.isVisible }
        let arabic = try #require(hidden.subtitles.tracks.first { $0.language == "ar" })

        session.perform { $0.selectSubtitle(arabic.id) }
        let showing = try await session.waitUntil(\.subtitles.isShowing)
        #expect(showing.subtitles.tracks.first(where: \.isSelected)?.language == "ar")
    }

    @Test func startsHiddenWhenTheReaderTurnedSubtitlesOff() async throws {
        let options = Player.options(watchLaterDirectory: try temporaryDirectory(), volume: 0, showsSubtitles: false)
        let session = try HeadlessSession(options: options)
        let opened = try await session.open(try SubtitledVideoFixture.make())
        #expect(opened.subtitles.hasSubtitles && !opened.subtitles.isShowing)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FLICK_NETWORK_TESTS"] != nil))
    func showsYouTubeCaptions() async throws {
        let showing = try await retryingWhenYouTubeRefusesAStream {
            let session = try HeadlessSession(watchLater: try temporaryDirectory())
            let playing = try await session.open(URL(string: "https://www.youtube.com/watch?v=jNQXAC9IVRw")!, timeout: .seconds(45))
            #expect(playing.subtitles.hasSubtitles)

            session.perform { $0.toggleSubtitles(preferredLanguages: ["en"]) }
            return try await session.waitUntil(\.subtitles.isShowing)
        }
        #expect(showing.subtitles.tracks.first(where: \.isSelected)?.language?.hasPrefix("en") == true)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FLICK_NETWORK_TESTS"] != nil))
    func showsEveryLanguageAYouTubeVideoWasSubtitledIn() async throws {
        let showing = try await retryingWhenYouTubeRefusesAStream {
            let session = try HeadlessSession(watchLater: try temporaryDirectory())
            let playing = try await session.open(URL(string: "https://www.youtube.com/watch?v=iG9CE55wbtY")!, timeout: .seconds(45))
            let arabic = try #require(playing.subtitles.tracks.first { $0.language == "ar" })

            session.perform { $0.selectSubtitle(arabic.id) }
            return try await session.waitUntil(\.subtitles.isShowing)
        }
        #expect(showing.subtitles.tracks.count > 50)
        #expect(showing.subtitles.tracks.first(where: \.isSelected)?.language == "ar")
    }
}

enum SubtitledVideoFixture {
    static func make(languages: [String] = []) throws -> URL {
        let directory = try temporaryDirectory()
        let video = directory.appendingPathComponent("clip.mp4")
        try FileManager.default.copyItem(at: try VideoFixture.shared(), to: video)
        for name in languages.isEmpty ? ["clip.srt"] : languages.map { "clip.\($0).srt" } {
            try "1\n00:00:00,000 --> 00:00:19,000\nHello\n".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return video
    }
}
