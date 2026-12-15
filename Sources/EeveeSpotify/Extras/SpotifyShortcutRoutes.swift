import Foundation

enum SpotifyShortcutRoutes {
    static func candidates(for uri: String) -> [String] {
        switch uri {
        case "spotify:recently-played", "spotify:internal:recents":
            return ["spotify:internal:recents", "spotify:recently-played"]
        case "spotify:internal:now-playing-queue", "spotify:now-playing:queue":
            return ["spotify:now-playing:queue", "spotify:internal:now-playing-queue"]
        default:
            // A song radio: Spotify's current station route first, the older radio one as a fallback.
            if uri.hasPrefix("spotify:radio:track:") {
                let track = String(uri.dropFirst("spotify:radio:".count))
                return ["spotify:station:\(track)", uri]
            }
            return [uri]
        }
    }

    // A copied open.spotify.com link (with or without /intl-xx/ and ?si=) as a spotify: URI.
    static func uri(fromWebLink text: String) -> String? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.host?.lowercased() == "open.spotify.com" else { return nil }
        var parts = url.pathComponents.filter { $0 != "/" }
        if let first = parts.first, first.hasPrefix("intl-") { parts.removeFirst() }
        let kinds = ["track", "album", "artist", "playlist", "show", "episode", "audiobook"]
        guard parts.count >= 2, kinds.contains(parts[0]), !parts[1].isEmpty else { return nil }
        return "spotify:\(parts[0]):\(parts[1])"
    }

    // "1.25×" for the Equalizer tile when music isn't at normal speed.
    static func speedBadge(_ speed: Double) -> String? {
        guard abs(speed - 1) >= 0.005 else { return nil }
        var text = String(format: "%.2f", speed)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text + "×"
    }

    // "Song radio from here": a station seeded by the track, nil for anything that isn't a track.
    static func radio(forTrack uri: String) -> String? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify", parts[1] == "track", !parts[2].isEmpty else { return nil }
        return "spotify:radio:track:\(parts[2])"
    }
}
