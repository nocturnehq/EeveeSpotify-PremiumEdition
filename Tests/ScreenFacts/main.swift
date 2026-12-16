import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL", what); exit(1) } }

check(ScreenFactsParse.songCount("109 songs") == 109, "109")
check(ScreenFactsParse.songCount("1,248 songs") == 1248, "comma")
check(ScreenFactsParse.songCount("1 song") == 1, "singular")
check(ScreenFactsParse.songCount("Liked Songs") == nil, "title")
check(ScreenFactsParse.songCount("Play 3 songs now") == nil, "sentence")
check(ScreenFactsParse.downloadsSize("Spotify downloads | 910 MB") == "910 MB", "MB")
check(ScreenFactsParse.downloadsSize("Spotify downloads | 1.2 GB") == "1.2 GB", "GB")
check(ScreenFactsParse.downloadsSize("Spotify cache | 881 MB") == nil, "cache")
check(ScreenFactsParse.downloadsSize("Other apps | 73.2 GB") == nil, "other")
print("ScreenFacts OK")
