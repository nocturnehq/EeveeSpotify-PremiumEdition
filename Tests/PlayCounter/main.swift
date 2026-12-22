import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL", what); exit(1) } }
func song(_ uri: String, _ at: Double = 0) -> SongPlays {
    SongPlays(uri: uri, title: uri, artist: "", artwork: nil, count: 0, last: Date(timeIntervalSince1970: at))
}

var counter = PlayCounter()
func hear(_ uri: String, in context: String, from start: Double = 0, seconds: Double, at: Double = 0) {
    for second in stride(from: start, to: start + seconds, by: 5) {
        _ = counter.listen(context: context, song: song(uri, at), position: second, elapsed: 5)
    }
}

hear("a", in: "p", seconds: 20)
check(counter.top("p", limit: 5).isEmpty, "a skipped song isn't a play")
hear("a", in: "p", from: 20, seconds: 100)
check(counter.top("p", limit: 5).map(\.count) == [1], "one listen is one play")
hear("a", in: "p", seconds: 60)
check(counter.top("p", limit: 5).map(\.count) == [2], "repeat counts again")
hear("b", in: "p", seconds: 60, at: 5)
hear("a", in: "q", seconds: 60)
check(counter.top("p", limit: 5).map(\.uri) == ["a", "b"], "most played first")
check(counter.top("q", limit: 5).map(\.count) == [1], "playlists are counted apart")
check(counter.top("p", limit: 1).count == 1, "limit")
for index in 0..<80 { hear("s\(index)", in: "p", seconds: 40, at: Double(index + 10)) }
check(counter.plays["p"]?.count == PlayCounter.keepSongs, "songs are capped")
check(counter.top("p", limit: 1).first?.uri == "a", "the most played song survives the cap")
for index in 0..<40 { hear("x", in: "c\(index)", seconds: 40, at: Double(1000 + index)) }
check(counter.plays.count == PlayCounter.keepContexts, "contexts are capped")
check(counter.plays["c39"] != nil && counter.plays["q"] == nil, "the oldest context goes first")
print("PlayCounter OK")
