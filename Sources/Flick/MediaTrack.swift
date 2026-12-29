import Foundation

struct MediaTrack: Equatable {
    enum Kind: String {
        case audio
        case subtitle = "sub"
    }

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

    static func tracks(_ kind: Kind, inTrackList json: String) -> [MediaTrack] {
        struct Entry: Decodable {
            var id: Int
            var type: String
            var lang: String?
            var title: String?
            var selected: Bool?
        }
        guard let data = json.data(using: .utf8), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.filter { $0.type == kind.rawValue }.map {
            MediaTrack(id: $0.id, language: $0.lang, title: $0.title, isSelected: $0.selected ?? false)
        }
    }

    func name(in locale: Locale = .current) -> String {
        let languageName = language.flatMap { language in
            language == "und" ? nil : locale.localizedString(forIdentifier: language) ?? locale.localizedString(forLanguageCode: language)
        }
        let title = title.flatMap { $0.isEmpty || SubtitleFile.isFileName($0) ? nil : $0 }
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

    static func preferred(among tracks: [MediaTrack], languages: [String]) -> MediaTrack? {
        let wanted = languages.compactMap(baseLanguage)
        return tracks.min { rank($0, in: wanted) < rank($1, in: wanted) }
    }

    private static func rank(_ track: MediaTrack, in languages: [String]) -> Int {
        track.language.flatMap(baseLanguage).flatMap(languages.firstIndex(of:)) ?? languages.count
    }

    static func baseLanguage(_ identifier: String) -> String? {
        let language = Locale.Language(identifier: identifier).languageCode
        return language?.identifier(.alpha2) ?? language?.identifier
    }
}
