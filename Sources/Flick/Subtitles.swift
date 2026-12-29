import Foundation

struct SubtitleState: Equatable {
    var tracks: [MediaTrack] = []
    var isVisible = true

    var hasSubtitles: Bool { !tracks.isEmpty }

    var isShowing: Bool {
        isVisible && tracks.contains(where: \.isSelected)
    }

    func forNextFile() -> SubtitleState {
        SubtitleState(isVisible: isVisible)
    }
}

enum SubtitleFile {
    static let openableExtensions = ["srt", "vtt", "ass", "ssa", "sub", "sup", "idx"]
    private static let knownExtensions = Set(openableExtensions + ["ttml", "srv3", "json3"])

    static func isFileName(_ title: String) -> Bool {
        knownExtensions.contains((title as NSString).pathExtension.lowercased()) || knownExtensions.contains(title.lowercased())
    }
}

extension URL {
    var isSubtitleFile: Bool {
        isFileURL && SubtitleFile.openableExtensions.contains(pathExtension.lowercased())
    }
}

struct WebSubtitle: Equatable {
    private static let codecs = ["vtt": "webvtt", "srt": "subrip", "ass": "ass", "ssa": "ass"]

    var language: String
    var title: String
    var codec: String
    var url: String

    var mpvTarget: String {
        "edl://!no_clip;!delay_open,media_type=sub,codec=\(codec);%\(url.utf8.count)%\(url)"
    }

    static func leftOut(subtitles: [String: [[String: Any]]], requested: Set<String>) -> [WebSubtitle] {
        subtitles.keys.sorted().filter { $0 != "live_chat" && !requested.contains($0) }.compactMap { language in
            subtitles[language]?.reversed().lazy.compactMap { WebSubtitle(language: language, format: $0) }.first
        }
    }

    init(language: String, title: String, codec: String, url: String) {
        self.language = language
        self.title = title
        self.codec = codec
        self.url = url
    }

    private init?(language: String, format: [String: Any]) {
        guard let ext = format["ext"] as? String, let codec = Self.codecs[ext],
              let url = format["url"] as? String, url.hasPrefix("https://") || url.hasPrefix("http://") else { return nil }
        let isSupportedProtocol = (format["protocol"] as? String).map { ["http", "https"].contains($0) || $0.hasPrefix("m3u8") } ?? true
        guard isSupportedProtocol else { return nil }
        self.init(language: language, title: format["name"] as? String ?? ext, codec: codec, url: url)
    }
}

enum WebSubtitles {
    static func ytdlRawOptions(languages: [String]) -> String {
        var codes: [String] = []
        for code in languages.compactMap(MediaTrack.baseLanguage) + ["en"] where !codes.contains(code) {
            codes.append(code)
        }
        return "sub-langs=[\((codes + [".*-orig"]).joined(separator: ","))],write-auto-subs="
    }
}
