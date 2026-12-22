import Foundation

// The plain logic behind "never play again", song bookmarks and "sleep after songs".

struct BlockedItem: Codable, Equatable, Identifiable {
    var uri: String?
    var name: String
    var isArtist: Bool

    var id: String { (isArtist ? "artist|" : "song|") + (uri ?? name.lowercased()) }
}

struct BlockList: Codable, Equatable {
    private(set) var items: [BlockedItem] = []

    mutating func add(_ item: BlockedItem) {
        if !items.contains(where: { $0.id == item.id }) { items.insert(item, at: 0) }
    }

    mutating func remove(_ item: BlockedItem) { items.removeAll { $0.id == item.id } }

    // An artist counts when they're the song's main artist, not when they're only featured.
    func match(song: String, artist: String?, artistName: String) -> BlockedItem? {
        let main = Self.mainArtist(artistName)
        return items.first { item in
            guard item.isArtist else { return item.uri == song }
            if let blocked = item.uri, let artist { return blocked == artist }
            return !main.isEmpty && item.name.caseInsensitiveCompare(main) == .orderedSame
        }
    }

    static func mainArtist(_ names: String) -> String {
        (names.components(separatedBy: ", ").first ?? names).trimmingCharacters(in: .whitespaces)
    }
}

// Decides when to skip a blocked song, without skipping forever when everything is blocked.
struct SkipGuard {
    enum Decision { case play, skip, stop }
    static let limit = 10
    private static let settle: TimeInterval = 3

    private var last: String?
    private var lastTime: TimeInterval = 0
    private var streak = 0

    // Spotify can report the old song for a moment after a skip; don't skip twice for it.
    mutating func skipped(_ song: String, at now: TimeInterval) {
        last = song
        lastTime = now
    }

    mutating func decide(_ song: String, blocked: Bool, at now: TimeInterval) -> Decision {
        guard blocked else { streak = 0; return .play }
        if song == last, now - lastTime < Self.settle { return .play }
        skipped(song, at: now)
        streak += 1
        guard streak > Self.limit else { return .skip }
        streak = 0
        return .stop
    }
}

struct SongBookmarks: Codable, Equatable {
    private var marks: [String: [Double]] = [:]

    func of(_ song: String) -> [Double] { marks[song] ?? [] }

    // False when there's already one within two seconds.
    mutating func add(_ seconds: Double, to song: String) -> Bool {
        guard !of(song).contains(where: { abs($0 - seconds) < 2 }) else { return false }
        marks[song] = (of(song) + [seconds]).sorted()
        return true
    }

    mutating func remove(_ seconds: Double, from song: String) {
        let left = of(song).filter { $0 != seconds }
        marks[song] = left.isEmpty ? nil : left
    }
}

// Counts songs that played to the end. Skipped songs don't count.
struct SongCountdown: Equatable {
    private(set) var left: Int
    private var song: String?
    private var position: Double = 0
    private var duration: Double = 0
    // Crossfade starts the next song up to 12 seconds before this one ends.
    private static let ending: Double = 15

    init(_ songs: Int) { left = songs }

    mutating func step(song: String, position: Double, duration: Double) {
        let restarted = position < Self.ending && position < self.position - 5
        if let old = self.song, old != song || restarted, self.duration - self.position <= Self.ending { left = max(0, left - 1) }
        self.song = song
        self.position = position
        self.duration = duration
    }
}
