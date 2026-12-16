import UIKit

// Remembers the Liked Songs count and the downloads size when Spotify shows them on screen.
// Only reads labels already on screen; never calls into Spotify. Values refresh each time the
// Liked Songs page or the storage breakdown is opened.
enum ScreenFacts {
    private static let likedKey = "eeveeLikedSongsCount"
    private static let downloadsKey = "eeveeDownloadsSize"

    static var likedCount: Int? {
        let value = UserDefaults.standard.integer(forKey: likedKey)
        return value > 0 ? value : nil
    }
    static var downloadsSize: String? { UserDefaults.standard.string(forKey: downloadsKey) }

    private static var timer: Timer?

    static func start() {
        guard timer == nil else { return }
        // shortcut: polls every 2 s while active; a label hook would be cheaper if this shows up in profiles.
        let tick = Timer(timeInterval: 2, repeats: true) { _ in
            guard UIApplication.shared.applicationState == .active else { return }
            scan()
        }
        tick.tolerance = 0.5
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    private static func scan() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter { !$0.isHidden }
        var count: Int?
        var sawLikedTitle = false
        var size: String?
        func visit(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if let label = view as? UILabel, let text = label.text ?? label.attributedText?.string {
                if text == "Liked Songs" { sawLikedTitle = true }
                if count == nil { count = ScreenFactsParse.songCount(text) }
                if size == nil { size = ScreenFactsParse.downloadsSize(text) }
            }
            view.subviews.forEach(visit)
        }
        windows.forEach(visit)

        let defaults = UserDefaults.standard
        // "N songs" also shows on playlists; only trust it next to the Liked Songs title.
        if let count, sawLikedTitle, count != defaults.integer(forKey: likedKey) { defaults.set(count, forKey: likedKey) }
        if let size, size != defaults.string(forKey: downloadsKey) { defaults.set(size, forKey: downloadsKey) }
    }
}
