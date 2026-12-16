import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL", what); exit(1) } }

let q = SearchHorizonQueries.self
let eighties = q.eras[1]
check(q.yearFilter(eighties, currentYear: 2026) == "year:1980-1989", "80s")
check(q.yearFilter(q.eras.last!, currentYear: 2026) == "year:2020-2026", "today")
check(q.query("genre:\"synthwave\"", era: eighties, currentYear: 2026) == "genre:\"synthwave\" year:1980-1989", "genre+era")
check(q.query("Piano", era: nil, currentYear: 2026) == "Piano", "no era")
check(q.query("  ", era: eighties, currentYear: 2026) == "year:1980-1989", "era only")
check(q.uri(for: "") == nil, "empty")
check(q.uri(for: "sax & brass") == "spotify:search:sax%20%26%20brass", "encode")
print("SearchHorizon OK")
