import Foundation

// Builds Spotify search queries for the Era & Genre Horizon strip on the Search tab. Everything maps
// to Spotify's own search syntax (year:, genre:), so results are Spotify's real ones.
enum SearchHorizonQueries {
    struct Era: Equatable {
        let title: String
        let from: Int
        let to: Int?  // nil = up to now
    }

    static let eras = [
        Era(title: "1970s", from: 1970, to: 1979),
        Era(title: "1980s", from: 1980, to: 1989),
        Era(title: "1990s", from: 1990, to: 1999),
        Era(title: "2000s", from: 2000, to: 2009),
        Era(title: "2010s", from: 2010, to: 2019),
        Era(title: "Today", from: 2020, to: nil),
    ]

    struct Genre: Equatable {
        let title: String
        let tags: String
        let query: String
    }

    static let genres = [
        Genre(title: "Alternative & Indie", tags: "Dream pop, shoegaze", query: "genre:\"indie\""),
        Genre(title: "Synthwave & Retrowave", tags: "Cyberpunk, 80s revival", query: "genre:\"synthwave\""),
        Genre(title: "Lo-Fi & Chillhop", tags: "Rainy day, study", query: "genre:\"lo-fi\""),
        Genre(title: "Slowed + Reverb", tags: "Atmospheric, night", query: "slowed reverb"),
        Genre(title: "Phonk", tags: "Drift, gym", query: "genre:\"phonk\""),
        Genre(title: "Hyperpop", tags: "Glitch, digicore", query: "genre:\"hyperpop\""),
    ]

    static let sounds = ["Acoustic guitar", "Heavy synth", "Sax & brass", "Piano", "808 bass", "Strings", "Live"]

    static func yearFilter(_ era: Era, currentYear: Int) -> String {
        "year:\(era.from)-\(era.to ?? currentYear)"
    }

    // A genre card, sound chip or typed lyric, narrowed to the chosen era when there is one.
    static func query(_ base: String, era: Era?, currentYear: Int) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let era else { return trimmed }
        let filter = yearFilter(era, currentYear: currentYear)
        return trimmed.isEmpty ? filter : "\(trimmed) \(filter)"
    }

    static func uri(for query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return "spotify:search:\(encoded)"
    }
}
