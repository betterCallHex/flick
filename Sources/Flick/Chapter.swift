import Foundation

struct Chapter: Equatable {
    var title: String
    var start: Double

    static func chapters(inChapterList json: String) -> [Chapter] {
        struct Entry: Decodable {
            var title: String?
            var time: Double
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: Data(json.utf8)) else { return [] }
        return entries.enumerated().map { index, entry in
            Chapter(title: entry.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Chapter \(index + 1)", start: entry.time)
        }
    }
}

extension PlaybackState {
    var currentChapter: Int? {
        chapters.lastIndex { $0.start <= position }
    }
}
