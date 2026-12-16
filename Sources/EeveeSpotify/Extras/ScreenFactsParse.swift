import Foundation

// Reads numbers off text Spotify already shows on screen (no Spotify calls), so Eevee Home can
// reuse them: the Liked Songs count and the downloads size from the storage breakdown.
enum ScreenFactsParse {
    // "109 songs", "1,248 songs", "1 song" -> count.
    static func songCount(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.range(of: #"^[\d.,\u{202F}\u{00A0} ]+ songs?$"#, options: .regularExpression) else { return nil }
        let digits = trimmed[match].filter(\.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }

    // "Spotify downloads | 910 MB" -> "910 MB".
    static func downloadsSize(_ text: String) -> String? {
        let parts = text.components(separatedBy: "|")
        guard parts.count == 2,
              parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "spotify downloads" else { return nil }
        let size = parts[1].trimmingCharacters(in: .whitespaces)
        return size.range(of: #"^[\d.,]+ ?(B|KB|MB|GB|TB)$"#, options: .regularExpression) == nil ? nil : size
    }
}
