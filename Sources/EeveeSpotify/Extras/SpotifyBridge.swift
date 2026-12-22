import EeveeSpotifyC
import Foundation
import MediaPlayer
import Network
import ObjectiveC.runtime
import Orion
import UIKit

// Read-only access to Spotify's player plus in-app navigation, shared by Eevee Home
// and the sleep fade. Everything goes through Spotify's own public-in-process APIs
// (the same stateful player the lyrics use, the same link dispatcher Custom Tabs use);
// nothing here talks to Spotify's servers.

// MARK: - Typed ObjC calls

// Spotify's Swift classes change return types between builds (seconds as Double vs
// milliseconds as Int64), so every call checks the method's encoded return type first.
enum ObjCCall {
    // The return-type code of a no-argument instance method, or nil if the object has no such
    // method (or it takes arguments): every call below is skipped rather than guessed at.
    static func returnType(_ object: NSObject, _ selector: Selector) -> Character? {
        guard object.responds(to: selector),
              let method = class_getInstanceMethod(type(of: object), selector),
              method_getNumberOfArguments(method) == 2 else { return nil }
        let raw = method_copyReturnType(method)
        defer { free(raw) }
        // Skip type qualifiers (r = const, etc.).
        return String(cString: raw).first { !"rnNoORV".contains($0) }
    }

    static func object(_ object: NSObject?, _ name: String) -> NSObject? {
        guard let object else { return nil }
        let selector = NSSelectorFromString(name)
        guard returnType(object, selector) == "@" else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    static func number(_ object: NSObject?, _ name: String) -> Double? {
        guard let object else { return nil }
        let selector = NSSelectorFromString(name)
        guard let kind = returnType(object, selector) else { return nil }
        let imp = object.method(for: selector)
        switch kind {
        case "d":
            return unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Double).self)(object, selector)
        case "f":
            return Double(unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Float).self)(object, selector))
        case "q", "l", "Q", "L":
            return Double(unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Int64).self)(object, selector))
        case "i", "I":
            return Double(unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Int32).self)(object, selector))
        case "B", "c", "C":
            return unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Bool).self)(object, selector) ? 1 : 0
        case "@":
            let value = object.perform(selector)?.takeUnretainedValue()
            if let number = value as? NSNumber { return number.doubleValue }
            if let date = value as? Date { return date.timeIntervalSince1970 * 1000 }
            if let string = value as? String { return Double(string) }
            return nil
        default:
            return nil
        }
    }

    static func string(_ object: NSObject?, _ name: String) -> String? {
        guard let value = Self.object(object, name) else { return nil }
        if let string = value as? String { return string }
        if let url = value as? URL { return url.absoluteString }
        if value.responds(to: NSSelectorFromString("absoluteString")) {
            return Self.object(value, "absoluteString") as? String
        }
        return value.description
    }

    // Calls a no-argument, void method. Returns false if it isn't there.
    @discardableResult
    static func call(_ object: NSObject?, _ name: String) -> Bool {
        guard let object else { return false }
        let selector = NSSelectorFromString(name)
        guard returnType(object, selector) == "v" else { return false }
        unsafeBitCast(object.method(for: selector), to: (@convention(c) (NSObject, Selector) -> Void).self)(object, selector)
        return true
    }
}

// MARK: - Navigation

struct SpotifyNavigatorGroup: HookGroup { }
struct SpotifyLinkCaptureGroup: HookGroup { }

// On 9.1.94 the URI-service providers are never asked for a dispatcher after launch, so Eevee had
// none and every in-app link fell back to a toast. Spotify's own link dispatcher is used for every
// native tap, so take it the first time it navigates (then call through unchanged).
class SpotifyLinkCaptureHook: ClassHook<NSObject> {
    typealias Group = SpotifyLinkCaptureGroup
    static let targetName = "SPTLinkDispatcherImplementation"

    @objc(navigateToURI:options:reason:completionHandler:resultHandler:)
    func navigate(_ uri: NSURL?, options: Int, reason: AnyObject?, completionHandler: AnyObject?, resultHandler: AnyObject?) {
        SpotifyNavigator.capture(target, via: "first navigation")
        orig.navigate(uri, options: options, reason: reason, completionHandler: completionHandler, resultHandler: resultHandler)
    }
}


class SpotifyNavigatorHook: ClassHook<NSObject> {
    typealias Group = SpotifyNavigatorGroup
    static let targetName = "SPTLinkDispatcherImplementation"

    func setMainUILoaded(_ loaded: Bool) {
        orig.setMainUILoaded(loaded)
        SpotifyNavigator.capture(target, via: "legacy UI loaded")
        if loaded { SpotifyNavigator.mainUIDidLoad() }
    }
}

struct SpotifyNavigationProviderGroup: HookGroup { }
struct SpotifyQuasarNavigationProviderGroup: HookGroup { }

class SpotifyNavigationProviderHook: ClassHook<NSObject> {
    typealias Group = SpotifyNavigationProviderGroup
    static let targetName = "_TtC26Navigation_URIDispatchImpl35SPTURIDispatchServiceImplementation"

    func provideDefaultLinkDispatcher() -> NSObject {
        let dispatcher = orig.provideDefaultLinkDispatcher()
        SpotifyNavigator.capture(dispatcher, via: "URI service")
        return dispatcher
    }
}

class SpotifyQuasarNavigationProviderHook: ClassHook<NSObject> {
    typealias Group = SpotifyQuasarNavigationProviderGroup
    static let targetName = "_TtC26Navigation_URIDispatchImpl28URIDispatchServiceQuasarImpl"

    func provideDefaultLinkDispatcher() -> NSObject {
        let dispatcher = orig.provideDefaultLinkDispatcher()
        SpotifyNavigator.capture(dispatcher, via: "Quasar URI service")
        return dispatcher
    }
}

// Presses a tab bar button by its accessibility label (stock or renamed).
private func tapTab(_ names: [String]) -> Bool {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    var queue: [UIView] = windows
    while !queue.isEmpty {
        let view = queue.removeFirst()
        if let control = view as? UIControl, !control.isHidden, control.window != nil,
           let label = control.accessibilityLabel, names.contains(where: { label.hasPrefix($0) }),
           control.convert(control.bounds, to: nil).minY > (control.window?.bounds.height ?? 0) * 0.75 {
            if !EeveeFireTap(control) { control.sendActions(for: .touchUpInside) }
            PremiumDiag.note("navigation: pressed tab \(label)")
            return true
        }
        queue += view.subviews
    }
    PremiumDiag.note("navigation: tab \(names.first ?? "?") not found")
    return false
}

// The mini player's own tap handler, which opens the full player.
private func tapNowPlayingBar() -> Bool {
    let tap = NSSelectorFromString("didPerformTap")
    guard let barClass = NSClassFromString("_TtC18NowPlaying_BarImpl27NowPlayingBarViewController") else { return false }
    var queue = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows).compactMap(\.rootViewController)
    while !queue.isEmpty {
        let controller = queue.removeFirst()
        if controller.isKind(of: barClass), controller.viewIfLoaded?.window != nil, controller.responds(to: tap) {
            controller.perform(tap)
            PremiumDiag.note("navigation: opened the player from the mini player")
            return true
        }
        queue += controller.children
        if let presented = controller.presentedViewController, presented.presentingViewController === controller { queue.append(presented) }
    }
    PremiumDiag.note("navigation: mini player not found")
    return false
}

// Spotify keeps one link dispatcher alive for the whole session; find it in memory.
// If a scan ever takes the app down, later launches skip it.
private func locateLinkDispatcher() -> NSObject? {
    let key = "eeveeNavigationScanRunning"
    guard !UserDefaults.standard.bool(forKey: key), let cls = NSClassFromString(SpotifyLinkCaptureHook.targetName) else { return nil }
    UserDefaults.standard.set(true, forKey: key)
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    defer { UserDefaults.standard.set(false, forKey: key) }
    return EeveeFindInstance(cls) as? NSObject
}

func activateSpotifyNavigator() {
    SpotifyNavigator.locate = locateLinkDispatcher
    SpotifyNavigator.openPlayer = tapNowPlayingBar
    // Spotify's own "main UI loaded" signal never arrives on 9.1.94, which left the launch actions
    // (resume, open downloads) waiting forever. Shortly after the app is active is close enough.
    NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { SpotifyNavigator.mainUIDidLoad() }
    }
    // Public spotify: links also work through iOS, which hands them back to Spotify.
    // Internal routes don't, so say so instead of failing silently.
    SpotifyNavigator.fallback = { uri in
        let cannot = { SponsorBlockToast.shared.show(message: "Spotify can't open that here", actions: [], duration: 2.2) }
        if uri.hasPrefix("spotify:") {
            // Pages that are a tab: press that tab, which always works.
            if uri == "spotify:search" || uri.hasPrefix("spotify:search:") { return tapTab(["Search", "Explore"]) ? () : cannot() }
            if uri == "spotify:recently-played" { return tapTab(["Your Library", "Your Space"]) ? () : cannot() }
            // Shareable kinds go through Spotify's own link handler, as if iOS had opened the link.
            // Internal routes (queue, now playing) get a "Couldn't Open Link" alert there, so they stay out.
            let kind = uri.split(separator: ":").dropFirst().first.map(String.init) ?? ""
            let shareable = ["playlist", "album", "artist", "track", "show", "episode", "user", "collection"]
            guard shareable.contains(kind), let url = URL(string: uri), let delegate = UIApplication.shared.delegate,
                  delegate.responds(to: #selector(UIApplicationDelegate.application(_:open:options:))) else { return cannot() }
            let handled = delegate.application?(UIApplication.shared, open: url, options: [:]) ?? false
            PremiumDiag.note("navigation via app link handler \(handled ? "worked" : "refused"): \(kind)")
            return handled ? () : cannot()
        }
        guard let url = URL(string: uri) else { return cannot() }
        UIApplication.shared.open(url, options: [:]) { opened in
            PremiumDiag.note("navigation through iOS \(opened ? "worked" : "failed"): \(uri)")
            if !opened { cannot() }
        }
    }
    func hasProvider(_ name: String) -> Bool {
        guard let cls = NSClassFromString(name),
              let method = class_getInstanceMethod(cls, NSSelectorFromString("provideDefaultLinkDispatcher")),
              method_getNumberOfArguments(method) == 2 else { return false }
        let raw = method_copyReturnType(method)
        defer { free(raw) }
        return String(cString: raw).hasPrefix("@")
    }
    if hasProvider(SpotifyNavigationProviderHook.targetName) {
        SpotifyNavigationProviderGroup().activate()
        PremiumDiag.note("navigation URI provider hook active")
    }
    if hasProvider(SpotifyQuasarNavigationProviderHook.targetName) {
        SpotifyQuasarNavigationProviderGroup().activate()
        PremiumDiag.note("navigation Quasar provider hook active")
    }
    if let cls = NSClassFromString(SpotifyLinkCaptureHook.targetName),
       let method = class_getInstanceMethod(cls, NSSelectorFromString("navigateToURI:options:reason:completionHandler:resultHandler:")),
       method_getNumberOfArguments(method) == 7 {
        SpotifyLinkCaptureGroup().activate()
        PremiumDiag.note("navigation capture hook active")
    }
    if let cls = NSClassFromString(SpotifyNavigatorHook.targetName),
       class_getInstanceMethod(cls, NSSelectorFromString("setMainUILoaded:")) != nil {
        SpotifyNavigatorGroup().activate()
    }
}

// MARK: - Playback

struct NowPlayingInfo: Equatable {
    var title: String
    var artist: String
    var artworkURL: URL?
    var contextURI: String?
    var contextTitle: String?
    var isPaused: Bool
    var isSpokenWord: Bool
    var trackURI: String?
    var artistURI: String?
    var albumURI: String?
    var albumTitle: String?
}

// Whether the phone has a usable network path. Spotify's own offline state isn't exposed,
// so Eevee Home treats "no network" as offline.
enum Connectivity {
    private(set) static var isOffline = false
    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let offline = path.status != .satisfied
            DispatchQueue.main.async {
                guard offline != isOffline else { return }
                isOffline = offline
                PremiumDiag.note("connectivity: \(offline ? "offline" : "online")")
                NotificationCenter.default.post(name: .eeveeConnectivityChanged, object: nil)
            }
        }
        monitor.start(queue: DispatchQueue(label: "eevee.connectivity"))
        return monitor
    }()

    static func start() { _ = monitor }
}

extension Notification.Name {
    static let eeveeConnectivityChanged = Notification.Name("EeveeConnectivityChanged")
}

enum SleepTimerState: Equatable {
    case off
    case at(Date)
    case endOfTrack
    case songs(Int)
}

enum SpotifyPlayback {
    private static var loggedState = false
    private static var loggedMeta = false

    // Tracks waiting in the queue after the current one, if Spotify tells us.
    static var upNextCount: Int? {
        ObjCCall.number(player, "numberOfNextTracks").map { Int($0) }
    }

    static var player: NSObject? { statefulPlayer.map { $0 as AnyObject } as? NSObject }

    // The next couple of queued tracks, when Spotify exposes them (nil otherwise, so the strip hides).
    static func upNext(_ limit: Int = 2) -> [(title: String, artist: String, artwork: URL?)]? {
        // 9.1.x calls it "future" on the player state.
        let list = ["future", "nextTracks"].lazy.compactMap { ObjCCall.object(state, $0) as? [NSObject] }.first
            ?? ObjCCall.object(player, "nextTracks") as? [NSObject]
        guard let list, !list.isEmpty else { return nil }
        let tracks: [(title: String, artist: String, artwork: URL?)] = Array(list.lazy.compactMap { track -> (title: String, artist: String, artwork: URL?)? in
            guard ObjCCall.number(track, "spt_trackIsDelimiter") != 1,
                  let title = ObjCCall.string(track, "trackTitle"), !title.isEmpty else { return nil }
            let art = ["spt_coverArtURL", "imageURL"].lazy.compactMap { ObjCCall.string(track, $0).flatMap(imageURL) }.first
            return (title, ObjCCall.string(track, "artistName") ?? "", art)
        }.prefix(limit))
        return tracks.isEmpty ? nil : tracks
    }
    static var state: NSObject? { ObjCCall.object(player, "playerState") }

    static var isPaused: Bool {
        if let paused = ObjCCall.number(player, "isPaused") { return paused != 0 }
        if let paused = ObjCCall.number(state, "isPaused") { return paused != 0 }
        return (MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) == 0
    }

    static var hasPlayer: Bool { player != nil }

    static func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    static func pause() {
        if ObjCCall.call(player, "pause") { return }
        tapButton(["SPTNowPlayingPlayButton", "NowPlayingBar.PlayPauseButton"])
    }

    static func resume() {
        if ObjCCall.call(player, "resume") { return }
        tapButton(["SPTNowPlayingPlayButton", "NowPlayingBar.PlayPauseButton"])
    }

    static func next() {
        if ObjCCall.call(player, "skipToNextTrack") { return }
        tapButton(["SPTNowPlayingNextTrackButton"])
    }

    static func previous() {
        if ObjCCall.call(player, "skipToPreviousTrack") { return }
        tapButton(["SPTNowPlayingPreviousTrackButton"])
    }

    // Jumps to a point in the song. The player takes the same unit it reports its duration in.
    static func seek(to fraction: Double) {
        let selector = NSSelectorFromString("seekTo:")
        guard let player, ObjCCall.number(player, "disallowSeeking") != 1,
              let duration = ObjCCall.number(player, "duration"), duration > 0,
              let method = class_getInstanceMethod(type(of: player), selector),
              let kind = method_copyArgumentType(method, 2) else { return }
        defer { free(kind) }
        guard String(cString: kind) == "d" else { return }
        typealias Seek = @convention(c) (NSObject, Selector, Double) -> Void
        unsafeBitCast(player.method(for: selector), to: Seek.self)(player, selector, duration * min(max(fraction, 0), 1))
    }

    private static func tapButton(_ ids: [String]) {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows {
            if let button = window.eeveeFirst(UIView.self, where: { view in ids.contains { view.accessibilityIdentifier?.contains($0) == true } }),
               EeveeFireTap(button) { return }
        }
        writeDebugLog("[Playback] no player and no button for \(ids)")
    }

    // Seconds into / length of the current track. Spotify reports either seconds or ms
    // depending on build, so the lock-screen duration (always seconds) settles the unit.
    static var timing: (position: Double, duration: Double)? {
        guard var position = ObjCCall.number(player, "position"),
              var duration = ObjCCall.number(player, "duration"), duration > 0 else {
            return lockScreenTiming
        }
        let reference = lockScreenTiming?.duration
        let inMilliseconds = reference.map { abs(duration / 1000 - $0) < abs(duration - $0) } ?? (duration > 20000)
        if inMilliseconds { position /= 1000; duration /= 1000 }
        return (position, duration)
    }

    private static var lockScreenTiming: (position: Double, duration: Double)? {
        guard let info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
              let duration = info[MPMediaItemPropertyPlaybackDuration] as? Double, duration > 0 else { return nil }
        return (info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double ?? 0, duration)
    }

    static var info: NowPlayingInfo? {
        let track = ObjCCall.object(player, "currentTrack") ?? ObjCCall.object(state, "track")
        let lock = MPNowPlayingInfoCenter.default().nowPlayingInfo
        let title = ObjCCall.string(track, "trackTitle") ?? lock?[MPMediaItemPropertyTitle] as? String
        guard let title, !title.isEmpty else { return nil }
        let artist = ObjCCall.string(track, "artistName") ?? lock?[MPMediaItemPropertyArtist] as? String ?? ""

        var artwork: URL?
        for key in ["spt_coverArtURLLarge", "spt_coverArtURL", "imageURL"] {
            if let raw = ObjCCall.string(track, key), let url = imageURL(raw) { artwork = url; break }
        }
        let context = ObjCCall.string(state, "contextURI")
        let metadata = ObjCCall.object(state, "contextMetadata") as? [String: Any]
        let contextTitle = ["context_description", "context_title"].lazy.compactMap { metadata?[$0] as? String }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let spoken = ObjCCall.number(track, "isPodcast") == 1 || ObjCCall.number(track, "isAudiobook") == 1
        let meta = ObjCCall.object(track, "metadata") as? [String: Any]
        func metaURI(_ key: String) -> String? {
            guard let value = meta?[key] as? String, value.hasPrefix("spotify:") else { return nil }
            return value
        }
        let trackURI = ObjCCall.string(track, "URI").flatMap { $0.hasPrefix("spotify:") ? $0 : nil }

        if !loggedState {
            loggedState = true
            PremiumDiag.note("playback: player=\(player.map { NSStringFromClass(type(of: $0)) } ?? "nil") state=\(state.map { NSStringFromClass(type(of: $0)) } ?? "nil") track=\(track.map { NSStringFromClass(type(of: $0)) } ?? "nil") context=\(context ?? "nil") art=\(artwork?.absoluteString ?? "nil")")
        }
        if !loggedMeta, let meta {
            loggedMeta = true
            PremiumDiag.note("track meta keys: " + meta.keys.sorted().prefix(40).joined(separator: " ") + " uri=\(trackURI ?? "nil")")
        }
        return NowPlayingInfo(title: title, artist: artist, artworkURL: artwork, contextURI: context,
                              contextTitle: contextTitle, isPaused: isPaused, isSpokenWord: spoken,
                              trackURI: trackURI, artistURI: metaURI("artist_uri"), albumURI: metaURI("album_uri"),
                              albumTitle: meta?["album_title"] as? String)
    }

    // spotify:image:<id> → https://i.scdn.co/image/<id>
    static func imageURL(_ raw: String) -> URL? {
        if raw.hasPrefix("spotify:image:") { return URL(string: "https://i.scdn.co/image/" + raw.dropFirst("spotify:image:".count)) }
        if raw.hasPrefix("http") { return URL(string: raw) }
        return nil
    }

    static var lockScreenArtwork: UIImage? {
        (MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork)?
            .image(at: CGSize(width: 300, height: 300))
    }

    // MARK: Sleep timer (Spotify's own, read-only)

    private static var loggedTimer = 0

    static var sleepTimer: SleepTimerState {
        guard let timer = ObjCCall.object(state, "sleepTimer") else { return .off }
        let rawType = ObjCCall.string(timer, "type") ?? ObjCCall.number(timer, "type").map { String(Int($0)) } ?? "?"
        let stamp = ObjCCall.number(timer, "timestamp") ?? 0
        if loggedTimer < 4 {
            loggedTimer += 1
            PremiumDiag.note("sleep timer: class=\(NSStringFromClass(type(of: timer))) type=\(rawType) timestamp=\(stamp)")
        }
        let now = Date().timeIntervalSince1970
        for scale in [1000.0, 1.0] where stamp > 0 {
            let seconds = stamp / scale
            if seconds > now - 60, seconds < now + 86_400 * 2 { return .at(Date(timeIntervalSince1970: seconds)) }
        }
        let lowered = rawType.lowercased()
        if lowered.contains("end") || lowered.contains("track") || lowered == "2" { return .endOfTrack }
        return .off
    }
}
