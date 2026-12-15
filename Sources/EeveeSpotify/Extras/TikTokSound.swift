import UIKit

// Finds a TikTok sound in Spotify: copy a TikTok video or sound link, tap the TikTok tile
// on Eevee Home, and Spotify searches for that song. Only the sound's title and artist are
// read from TikTok's public page; nothing is downloaded and nothing touches the account.
enum TikTokSound {
    private static func toast(_ text: String) {
        SponsorBlockToast.shared.show(message: text, actions: [], duration: 2.4)
    }

    static func findFromClipboard() {
        guard let text = UIPasteboard.general.string, let link = tikTokURL(in: text) else {
            toast("Copy a TikTok link first, then tap here")
            return
        }
        guard !Connectivity.isOffline else { return toast("You're offline: connect to find the sound") }
        toast("Finding the sound…")
        resolve(link) { query in
            DispatchQueue.main.async {
                guard let query else { return toast("Couldn't read that TikTok sound") }
                guard !isOriginalSound(query) else { return toast("That's an original TikTok sound, not a song") }
                PremiumDiag.note("tiktok sound resolved")
                let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
                SpotifyNavigator.open("spotify:search:\(encoded)")
            }
        }
    }

    static func tikTokURL(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        return detector?.matches(in: text, range: range).compactMap(\.url)
            .first { $0.host?.lowercased().hasSuffix("tiktok.com") == true }
    }

    static func isOriginalSound(_ query: String) -> Bool {
        let lowered = query.lowercased()
        return ["original sound", "som original", "sonido original", "αρχικός ήχος"].contains { lowered.contains($0) }
    }

    private static func resolve(_ link: URL, completion: @escaping (String?) -> Void) {
        var request = URLRequest(url: link, timeoutInterval: 12)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let html = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            completion(query(html: html, finalURL: response?.url ?? link))
        }.resume()
    }

    // Prefer the sound object embedded in the page; a /music/ link's slug is the fallback.
    static func query(html: String, finalURL: URL) -> String? {
        if let range = html.range(of: "\"music\":{") {
            let window = String(html[range.upperBound...].prefix(4000))
            let title = field("title", in: window)
            let author = field("authorName", in: window)
            if let title, !title.isEmpty {
                return [title, author].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        let parts = finalURL.pathComponents
        guard let index = parts.firstIndex(of: "music"), index + 1 < parts.count else { return nil }
        var slug = parts[index + 1].removingPercentEncoding ?? parts[index + 1]
        if let dash = slug.range(of: "-[0-9]{6,}$", options: .regularExpression) { slug.removeSubrange(dash) }
        let words = slug.replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : words
    }

    private static func field(_ name: String, in text: String) -> String? {
        guard let match = text.range(of: "\"\(name)\":\"((?:[^\"\\\\]|\\\\.)*)\"", options: .regularExpression) else { return nil }
        let raw = String(text[match]).dropFirst(name.count + 4).dropLast()
        // The page escapes the strings as JSON; decode them the same way.
        return (try? JSONDecoder().decode(String.self, from: Data("\"\(raw)\"".utf8))) ?? String(raw)
    }
}
