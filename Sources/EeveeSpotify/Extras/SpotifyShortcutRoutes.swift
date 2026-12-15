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

    // "Song radio from here": a station seeded by the track, nil for anything that isn't a track.
    static func radio(forTrack uri: String) -> String? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify", parts[1] == "track", !parts[2].isEmpty else { return nil }
        return "spotify:radio:track:\(parts[2])"
    }
}
