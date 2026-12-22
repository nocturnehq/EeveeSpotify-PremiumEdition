import UIKit

extension Notification.Name {
    static let eeveeBlockedChanged = Notification.Name("EeveeBlockedChanged")
}

// Things the user asked to happen by themselves while music plays: skip blocked songs and
// artists, and give a playlist its own sound. Everything is stored on this phone only.
enum PlaybackRules {
    @UserDefault(key: "eeveeBlocked", defaultValue: BlockList()) private static var storedBlocked: BlockList
    @UserDefault(key: "eeveePlaylistSounds", defaultValue: [:]) private static var storedSounds: [String: Int]
    @UserDefault(key: "eeveeSongBookmarks", defaultValue: SongBookmarks()) private static var storedBookmarks: SongBookmarks

    private(set) static var blocked: BlockList = storedBlocked {
        didSet {
            storedBlocked = blocked
            NotificationCenter.default.post(name: .eeveeBlockedChanged, object: nil)
        }
    }
    private static var sounds: [String: Int] = storedSounds { didSet { storedSounds = sounds } }
    static var bookmarks: SongBookmarks = storedBookmarks { didSet { storedBookmarks = bookmarks } }

    private static var skips = SkipGuard()
    private static var soundContext: String?
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // Runs once a second (from the sleep timer's tick).
    static func step() {
        guard !blocked.items.isEmpty || !sounds.isEmpty, SpotifyPlayback.hasPlayer,
              let info = SpotifyPlayback.info, !info.isPaused else { return }
        // Only when a playlist starts, so a sound picked by hand stays until the next one.
        if let context = info.contextURI, context != soundContext {
            soundContext = context
            if let mode = sound(for: context), mode != SoundMode.current {
                SoundMode.apply(mode)
                PremiumDiag.note("playlist sound: \(mode.title)")
            }
        }
        guard let song = info.trackURI else { return }
        let match = blocked.match(song: song, artist: info.artistURI, artistName: info.artist)
        switch skips.decide(song, blocked: match != nil, at: now) {
        case .play: break
        case .skip:
            guard let match else { return }
            SpotifyPlayback.next()
            PremiumDiag.note("skipped a blocked \(match.isArtist ? "artist" : "song")")
            offerUndo("Skipped", match, song: song)
        case .stop:
            SpotifyPlayback.pause()
            PremiumDiag.note("paused: too many blocked songs in a row")
            if UIApplication.shared.applicationState == .active {
                SponsorBlockToast.shared.show(message: "Paused: too many blocked songs in a row", actions: [], duration: 4)
            }
        }
    }

    // MARK: Never play again

    // The menu behind holding Next. Nil when Spotify doesn't say which song it is.
    static func blockMenu(for info: NowPlayingInfo?) -> UIMenu? {
        guard let info, !info.isSpokenWord, let song = info.trackURI else { return nil }
        var children = [action("Block This Song", subtitle: info.title, symbol: "nosign") {
            block(BlockedItem(uri: song, name: info.title, isArtist: false), song: song)
        }]
        let artist = BlockList.mainArtist(info.artist)
        if !artist.isEmpty {
            children.append(action("Block This Artist", subtitle: artist, symbol: "person.crop.circle.badge.xmark") {
                block(BlockedItem(uri: info.artistURI, name: artist, isArtist: true), song: song)
            })
        }
        return UIMenu(title: "Never play again", children: children)
    }

    private static func action(_ title: String, subtitle: String, symbol: String, _ run: @escaping () -> Void) -> UIAction {
        let action = UIAction(title: title, image: UIImage(systemName: symbol), attributes: .destructive) { _ in run() }
        if #available(iOS 15.0, *) { action.subtitle = subtitle }
        return action
    }

    private static func block(_ item: BlockedItem, song: String) {
        blocked.add(item)
        // The song may have ended while the menu was open.
        if SpotifyPlayback.info?.trackURI == song {
            skips.skipped(song, at: now)
            SpotifyPlayback.next()
        }
        offerUndo("Blocked", item, song: song)
    }

    static func unblock(_ item: BlockedItem) { blocked.remove(item) }

    private static func offerUndo(_ verb: String, _ item: BlockedItem, song: String) {
        guard UIApplication.shared.applicationState == .active else { return }
        let name = item.isArtist ? item.name : "“\(item.name)”"
        SponsorBlockToast.shared.showAction(message: "\(verb) \(name)", actionTitle: "Undo") {
            unblock(item)
            goBack(to: song)
        }
    }

    // Previous restarts the current song when it's a few seconds in; then it takes a second press.
    private static func goBack(to song: String) {
        let current = SpotifyPlayback.info?.trackURI
        guard current != song else { return }
        SpotifyPlayback.previous()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if let current, SpotifyPlayback.info?.trackURI == current { SpotifyPlayback.previous() }
        }
    }

    // MARK: Sound memory

    static func sound(for context: String) -> SoundMode? { sounds[context].flatMap(SoundMode.init(rawValue:)) }
    static func remember(_ mode: SoundMode?, for context: String) { sounds[context] = mode?.rawValue }
}
