import Foundation
import CoreGraphics

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
}

// Actual phone diagnostics: online y769/h83; offline y751/h49, window h852, safe34.
let onlineInset = GlassTabBarGeometry.bottomInset(stockBottom: 852, windowBottom: 852, homeInset: 34)
let offlineInset = GlassTabBarGeometry.bottomInset(stockBottom: 800, windowBottom: 852, homeInset: 34)
check(onlineInset == 34, "online keeps the home indicator inset")
check(offlineInset == 82, "offline: banner + indicator are safe area, plus the lift over the banner")
let online = CGRect(x: 0, y: 0, width: 393, height: 83)
let offline = CGRect(x: 0, y: 0, width: 393, height: 49)
check(GlassTabBarGeometry.phoneFrame(in: online, bottomInset: onlineInset) == online, "online fits its container")
let offlineFrame = GlassTabBarGeometry.phoneFrame(in: offline, bottomInset: offlineInset, gapBelow: 52)
check(offlineFrame == CGRect(x: 0, y: -30, width: 393, height: 131), "offline capsule raised over the banner, bar reaches the window bottom")
check(!GlassTabBarGeometry.needsCompactRenderer(height: offlineFrame.height, homeInset: 34),
      "offline uses the real system Liquid Glass bar, not the compact fallback")
check(GlassTabBarGeometry.needsCompactRenderer(height: 49, homeInset: 34),
      "offline must use compact glass instead of compressing the system UITabBar")
check(!GlassTabBarGeometry.needsCompactRenderer(height: 83, homeInset: 34),
      "online keeps the system Liquid Glass tab bar")
check(!GlassTabBarGeometry.needsCompactRenderer(height: 49, homeInset: 0),
      "ordinary 49-point bars without a home indicator retain their renderer")
for width: CGFloat in [320, 393, 430, 852] {
    let area = CGRect(x: 0, y: 0, width: width, height: 49)
    for count in 3...6 {
        let frames = GlassTabBarGeometry.compactItemFrames(in: area, count: count)
        check(frames.count == count, "compact bar retains every tab")
        for frame in frames {
            check(area.contains(frame), "compact tab must stay above the offline banner")
            check(frame.height >= 44, "compact tabs retain a usable touch height")
            check(frame.height >= 22 + 2 + 12, "icon and caption fit without squeezing")
        }
        for index in 1..<frames.count {
            check(frames[index - 1].maxX <= frames[index].minX + 0.001, "compact tabs must not overlap")
        }
    }
}
check(GlassTabBarGeometry.compactItemFrames(in: offline, count: 0).isEmpty,
      "loading without tabs must not divide by zero")
for bottom in stride(from: 800.0, through: 852.0, by: 1) {
    let gap = GlassTabBarGeometry.gapBelow(stockBottom: bottom, windowBottom: 852)
    let inset = GlassTabBarGeometry.bottomInset(stockBottom: bottom, windowBottom: 852, homeInset: 34)
    let stock = CGRect(x: 0, y: 0, width: 393, height: 49 + max(0, 34 - gap))
    let frame = GlassTabBarGeometry.phoneFrame(in: stock, bottomInset: inset, gapBelow: gap)
    check(frame.minY == -GlassTabBarGeometry.lift(gap: gap, homeInset: 34), "capsule top only moves by the offline lift")
    check(frame.maxY == stock.maxY + gap, "bar always reaches the window bottom")
    check(frame.height - inset == 49, "transition retains full icon height")
    check(gap <= 34 || frame.maxY - inset <= stock.maxY - 30 + 0.001, "offline capsule clears the banner")
}
check(GlassTabBarGeometry.bottomInset(stockBottom: 667, windowBottom: 667, homeInset: 0) == 0,
      "phones without home indicator need no extra inset")
check(SpotifyShortcutRoutes.candidates(for: "spotify:internal:now-playing-queue").first == "spotify:now-playing:queue",
      "queue uses the registered route")
check(SpotifyShortcutRoutes.radio(forTrack: "spotify:track:abc") == "spotify:radio:track:abc", "song radio is seeded by the track")
check(SpotifyShortcutRoutes.radio(forTrack: "spotify:episode:abc") == nil, "episodes have no song radio")
check(SpotifyShortcutRoutes.radio(forTrack: "spotify:track:") == nil, "an empty track id has no radio")
check(SpotifyShortcutRoutes.candidates(for: "spotify:radio:track:abc") == ["spotify:station:track:abc", "spotify:radio:track:abc"],
      "song radio tries the station route first")
check(SpotifyShortcutRoutes.uri(fromWebLink: "https://open.spotify.com/track/abc?si=x") == "spotify:track:abc", "copied track link")
check(SpotifyShortcutRoutes.uri(fromWebLink: " https://open.spotify.com/intl-de/album/xyz\n") == "spotify:album:xyz", "localised album link")
check(SpotifyShortcutRoutes.uri(fromWebLink: "https://example.com/track/abc") == nil, "other sites are ignored")
check(SpotifyShortcutRoutes.uri(fromWebLink: "https://open.spotify.com/user/abc") == nil, "unsupported kinds are ignored")
check(SpotifyShortcutRoutes.speedBadge(1) == nil, "normal speed has no badge")
check(SpotifyShortcutRoutes.speedBadge(1.25) == "1.25×", "speed badge keeps hundredths")
check(SpotifyShortcutRoutes.speedBadge(1.5) == "1.5×", "speed badge trims zeros")
check(SpotifyShortcutRoutes.speedBadge(0.75) == "0.75×", "slow speed badge")
check(SpotifyShortcutRoutes.candidates(for: "spotify:recently-played").first == "spotify:internal:recents",
      "recents uses the in-app route")
for uri in ["spotify:collection:tracks", "spotify:collection:downloads", "spotify:internal:sleepTimer", "spotify:internal:equalizer"] {
    check(SpotifyShortcutRoutes.candidates(for: uri) == [uri], "other destinations are preserved")
}
print("POLISH2 device regression checks passed")
