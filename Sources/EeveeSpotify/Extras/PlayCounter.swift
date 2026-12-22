import Foundation

struct SongPlays: Codable, Equatable {
    var uri: String
    var title: String
    var artist: String
    var artwork: String?
    var count: Int
    var last: Date
}

// Counts how often each song is played from each playlist, album or artist. A play counts once,
// after 30 seconds of listening; starting the same song again counts again.
struct PlayCounter {
    static let threshold: TimeInterval = 30
    static let keepContexts = 24
    static let keepSongs = 60

    var plays: [String: [SongPlays]] = [:]
    private var key = ""
    private var heard: TimeInterval = 0
    private var position: TimeInterval = 0
    private var counted = false

    // Returns true when this step completed a play.
    mutating func listen(context: String, song: SongPlays, position now: TimeInterval, elapsed: TimeInterval) -> Bool {
        let key = context + "|" + song.uri
        // Back near the start after getting further in: played again (repeat).
        if key != self.key || (now < 15 && position > Self.threshold) {
            self.key = key
            heard = 0
            counted = false
        }
        position = now
        heard += elapsed
        guard !counted, heard >= Self.threshold else { return false }
        counted = true

        var songs = plays[context] ?? []
        var entry = song
        entry.count = 1
        if let index = songs.firstIndex(where: { $0.uri == song.uri }) {
            entry.count = songs.remove(at: index).count + 1
        }
        if songs.count >= Self.keepSongs, let least = songs.indices.min(by: { (songs[$0].count, songs[$0].last) < (songs[$1].count, songs[$1].last) }) {
            songs.remove(at: least)
        }
        songs.append(entry)
        plays[context] = songs
        if plays.count > Self.keepContexts {
            func latest(_ context: String) -> Date { plays[context]?.map(\.last).max() ?? .distantPast }
            if let oldest = plays.keys.min(by: { latest($0) < latest($1) }) { plays[oldest] = nil }
        }
        return true
    }

    func top(_ context: String, limit: Int) -> [SongPlays] {
        Array((plays[context] ?? []).sorted { ($0.count, $0.last) > ($1.count, $1.last) }.prefix(limit))
    }
}
