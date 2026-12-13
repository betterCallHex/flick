import CMpv
import Foundation

struct SubtitleState: Equatable {
    static let observedProperties = [
        MpvProperty("track-list", MPV_FORMAT_STRING),
        MpvProperty("sub-visibility", MPV_FORMAT_FLAG),
    ]

    var tracks: [SubtitleTrack] = []
    var isVisible = true

    var hasSubtitles: Bool { !tracks.isEmpty }

    var isShowing: Bool {
        isVisible && tracks.contains(where: \.isSelected)
    }

    func forNextFile() -> SubtitleState {
        SubtitleState(isVisible: isVisible)
    }

    mutating func apply(_ value: MpvPropertyValue, to name: String) {
        switch (name, value) {
        case let ("track-list", .string(json)): tracks = SubtitleTrack.tracks(inTrackList: json)
        case let ("sub-visibility", .flag(newIsVisible)): isVisible = newIsVisible
        default: break
        }
    }
}

struct SubtitleTrack: Equatable {
    private static let fileExtensions: Set<String> = ["srt", "vtt", "ass", "ssa", "sub", "sup", "idx", "ttml", "srv3", "json3"]

    var id: Int
    var language: String?
    var title: String?
    var isSelected: Bool

    init(id: Int, language: String?, title: String? = nil, isSelected: Bool) {
        self.id = id
        self.language = language
        self.title = title
        self.isSelected = isSelected
    }

    static func tracks(inTrackList json: String) -> [SubtitleTrack] {
        struct Entry: Decodable {
            var id: Int
            var type: String
            var lang: String?
            var title: String?
            var selected: Bool?
        }
        guard let data = json.data(using: .utf8), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.filter { $0.type == "sub" }.map {
            SubtitleTrack(id: $0.id, language: $0.lang, title: $0.title, isSelected: $0.selected ?? false)
        }
    }

    func name(in locale: Locale = .current) -> String {
        let languageName = language.flatMap { language in
            language == "und" ? nil : locale.localizedString(forIdentifier: language) ?? locale.localizedString(forLanguageCode: language)
        }
        let title = title.flatMap { title in
            title.isEmpty || Self.fileExtensions.contains((title as NSString).pathExtension.lowercased()) || Self.fileExtensions.contains(title.lowercased()) ? nil : title
        }
        switch (languageName, title) {
        case let (languageName?, title?): return title.localizedCaseInsensitiveContains(languageName) ? title : "\(languageName) (\(title))"
        case let (languageName?, nil): return languageName
        case let (nil, title?): return title
        case (nil, nil): return "Track \(id)"
        }
    }

    var shortName: String {
        guard let code = language.flatMap(Self.baseLanguage), code != "und" else { return "CC" }
        return code.uppercased()
    }

    static func preferred(among tracks: [SubtitleTrack], languages: [String]) -> SubtitleTrack? {
        let wanted = languages.compactMap(baseLanguage)
        return tracks.min { rank($0, in: wanted) < rank($1, in: wanted) }
    }

    private static func rank(_ track: SubtitleTrack, in languages: [String]) -> Int {
        track.language.flatMap(baseLanguage).flatMap(languages.firstIndex(of:)) ?? languages.count
    }

    static func baseLanguage(_ identifier: String) -> String? {
        let language = Locale.Language(identifier: identifier).languageCode
        return language?.identifier(.alpha2) ?? language?.identifier
    }
}

enum WebSubtitles {
    static func ytdlRawOptions(languages: [String]) -> String {
        var codes: [String] = []
        for code in languages.compactMap(SubtitleTrack.baseLanguage) + ["en"] where !codes.contains(code) {
            codes.append(code)
        }
        return "sub-langs=[\((codes + [".*-orig"]).joined(separator: ","))],write-auto-subs="
    }
}
