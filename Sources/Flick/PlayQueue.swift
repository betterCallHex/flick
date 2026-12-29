import Foundation

struct PlayQueue: Equatable {
    enum RepeatMode {
        case off
        case one
        case all
    }

    private(set) var urls: [URL]
    private(set) var index = 0
    var repeatMode = RepeatMode.off

    init(_ urls: [URL] = [], repeatMode: RepeatMode = .off) {
        self.urls = urls
        self.repeatMode = repeatMode
    }

    var hasSeveral: Bool { urls.count > 1 }

    var next: URL? { index(movedBy: 1).map { urls[$0] } }

    var previous: URL? { index(movedBy: -1).map { urls[$0] } }

    var loopsCurrentItem: Bool {
        repeatMode == .one || (repeatMode == .all && !hasSeveral)
    }

    var place: String { "\(index + 1) of \(urls.count)" }

    mutating func moveToNext() -> URL? {
        move(by: 1)
    }

    mutating func moveToPrevious() -> URL? {
        move(by: -1)
    }

    private mutating func move(by offset: Int) -> URL? {
        guard let target = index(movedBy: offset) else { return nil }
        index = target
        return urls[target]
    }

    private func index(movedBy offset: Int) -> Int? {
        guard hasSeveral else { return nil }
        let target = index + offset
        guard !urls.indices.contains(target) else { return target }
        return repeatMode == .all ? (target + urls.count) % urls.count : nil
    }
}
