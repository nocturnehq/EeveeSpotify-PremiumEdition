# Overnight work notes (branch `overnight-home-qol`)

Built on `fix/polish2-device-issues` (734cd9d). Spotify target: 9.1.94. Every change is client-side;
no entitlement, product-state, license or logout code was added (Premium Edition rule).

## What "missing features" means here

Sources, in order of weight:

1. **README.md → "Premium Edition roadmap"** (unchecked list). Status against the code:

   | Roadmap item | Status before tonight | Source of status |
   |---|---|---|
   | Sleep timer fade / end of track | Done (`Extras/SleepFade.swift`), plus Eevee's own timer from the Sleep tile | code |
   | Lyrics copy a line / share as text | Done (custom lyrics view) | `ExtrasSettingsView` text |
   | Home: choose shelves and order | Partly: Eevee sections can be reordered/hidden; Spotify's own shelves can't (feed isn't intercepted) | `HomeLayout`, earlier device diag |
   | Hide podcasts & audiobooks everywhere | Partly: Home only | `HomeDeclutter.x.swift` |
   | Volume normalization presets | Missing | — |
   | "Song radio from here" shortcut | Missing | — |
   | Queue tools: clear, shuffle queue only, remove played | Missing; queue mutation isn't exposed to ObjC, Spotify's own queue page has Clear | session notes |
   | Startup page | Done | `ExtrasOptions.startupPage` |
   | Compact now-playing bar, hide Canvas | Missing | — |
   | Per-playlist cover blur / colour themes | Missing | — |

2. **User requests this session** (chat, 2026-12-15): Eevee Home reliability (done in 5ab1181), glass tab
   bar on cold launch (e0d2ec8), TikTok sound import (734cd9d), and porting speed/pitch + equalizer from
   upstream 7.5.1 to 9.1.94.
3. **Open GitHub issues**: none open on `nocturnehq/EeveeSpotify-PremiumEdition`.
4. **TODO/FIXME in sources**: none relevant (only one in vendored XMLCoder).

### Picked for tonight (missing features stage)

- Song radio from here (roadmap) — long-press on the now-playing card.
- Hide podcasts & audiobooks in more places (roadmap) — extend beyond Home where safe.
- Speed & pitch + 15-band equalizer port (user request) — only if it builds cleanly for 9.1.94.

Not attempted, with reasons: queue tools (no ObjC API), volume normalization presets and Canvas hiding
(would mean writing Spotify's own preference keys blind, without a device to check), per-playlist themes
(large, needs device iteration).

## Stage 1 — Home redesign

- Artwork aura: a soft glow in the playing song's colour behind the whole header, reaching under
  Spotify's pill bar, cross-fading between songs (honours Reduce Motion).
- Greeting gets a time-of-day symbol (sunrise / sun / sunset / moon) in its own tint, and the subline
  adds today's listening time once there is a minute of it (`Extras/HomeMoment.swift`, tested in
  `Tests/HomeMoment`).
- Tiles: lit-from-above gradient icon wells and a fine glass edge; grid is now 3×3 with TikTok sound,
  Search and Your Library.

## Stage 2 — Missing features

- **Speed & pitch** (user request, port of upstream 7.5.1 / Vitrine, GPL-3.0): row in the full-screen
  player's ⋯ menu. Every hooked class and selector (`SPTPlayerState`, `SPTEsperantoPlayer`,
  `NowPlaying_ModesImpl.HeaderElementsUnit`, `ContextMenu_InternalImpl.ContextMenuViewController`,
  `player:stateDidChange:`, `seekTo:relative:options:creatorTimestampPositionMs:` …) was found in the
  9.1.94 binary before porting. Activated with the Premium Extras, so a crash loop's safe mode skips it.
- **15-band equalizer + AutoEq headphone correction** (same port): new "Equalizer" page in Eevee settings.
- **Song radio from here** (README roadmap): "Song Radio" in the now-playing card's long-press menu.
  Tries `spotify:station:track:…`, then `spotify:radio:track:…`; if Spotify refuses both, the navigator
  hands it to iOS and shows a toast if that fails too (tested in `Tests/Polish2DeviceIssues`).

## Stage 3 — Quality-of-life tweaks (12)

1. Equalizer tile opens Eevee's own equalizer as a sheet when the engine is in (Spotify's page otherwise).
2. Equalizer tile long-press: speed presets 0.75× / Normal / 1.25× / 1.5× / 2×, current one ticked.
3. Equalizer tile shows the current speed ("1.25×") when it isn't normal.
4. Sleep timer menu gains "Add 10 minutes" while Eevee's timer runs.
5. Sleep timer choices confirm with a toast ("Music stops in 30 minutes", "Sleep timer off").
6. Search tile long-press: "Search “copied text”" from the clipboard.
7. Search tile long-press: "More by <current artist>".
8. TikTok tile: a copied open.spotify.com link opens directly (localised /intl-xx/ links too, tested).
9. Now-playing card: "Copy Song & Artist" as plain text.
10. "Share Song" shares "Title · Artist" with the link, not a bare URL.
11. Tapping the "Your listening" card opens Recently played.
12. Holding the greeting opens Eevee Home's settings (Premium Extras) in a sheet.

## Builds and checks

- CI run 49650251061 (`macos-latest`, branch head 2bc35ad): green. It covers all three stages, since the
  stage 1 runs never got a runner (GitHub macOS capacity: "job was not acquired by Runner", not a code
  error); the stages were then pushed together and built once. macOS tests that passed in that run:
  `Tests/Polish2DeviceIssues` (routes, song radio, web-link parsing, speed badge), `Tests/SpotifyNavigation`,
  `Tests/HomeMoment`. There is no Swift linter in this repo; the Theos build with warnings is the check.
- IPAs: `~/.local/share/eevee-tools/build_ipa.sh 49650251061`. The clean decrypted 9.1.94 IPA is missing on
  this machine, so the script now swaps the new `EeveeSpotify.dylib`, `EeveeSwiftProtobuf.framework`,
  `EeveeSpotify.bundle` and `zxPluginsInject.dylib` into the earlier Eevee build
  (`~/Downloads/EeveeSpotify-old-builds/EeveeSpotify-PremiumEdition-WithExtensions.ipa`, same @rpath
  load commands, so no re-injection). Checked: one load command per tweak library, new code present,
  binaries keep +x.
- Output: `~/VMs/windows-11/shared/ipas/EeveeSpotify-PremiumEdition-Extras.ipa` and
  `…-Extras-WithExtensions.ipa`. **Not in the VM's Downloads folder**: the VM has no guest agent, its
  `\\10.0.2.4\qemu` share doesn't open, typing commands into Windows set off Defender, and writing the
  NTFS disk offline needs root (`qemu-nbd`/libguestfs). In Windows, open Edge at the shared folder or copy
  from `\\10.0.2.4\qemu\ipas` once file sharing is allowed.

## Open assumptions / not verified

- Nothing tonight ran on the phone. Speed & pitch and the equalizer are upstream code built for Spotify
  9.2.x; their hooks exist in 9.1.94, but whether the audio rebinding behaves the same is unverified. If
  Spotify crash-loops, Eevee's safe mode pauses all Premium Extras (including this) automatically.
- `spotify:station:track:<id>` for Song Radio is a guess at 9.1.94's route; the older `spotify:radio:` URI
  and iOS hand-off are fallbacks, with a toast if all fail.
- The aura and greeting symbol colours were chosen without a device screenshot.
- iPhone: visible in `lsusb` but not to `usbmuxd` after the VM released it; the earlier fix (stop
  gvfsd-gphoto2, restart usbmuxd) needs sudo, so it was left.

## Round 2 ("more", 2026-12-16)

- **Hide Home shelves by heading** (README roadmap "choose which shelves appear"): upstream 7.5.1's
  `HomeFeedFilter` + `HomeShelfPolicy` run as a second pass after the ad stripper in
  `SpotifyResponsePatcher` (no new network hooks). Off by default; Premium Extras → Home shelves.
  Personal mixes are protected; unknown layouts are left untouched. Built for 9.2.0's Home protobuf, so on
  9.1.94 it may simply find nothing to hide (the debug log says `[SHELVES] … hid N`). Tests:
  `Tests/HomeFeedFilter` (upstream's, minus the capture-route cases for code not ported).
- **7-day listening chart** in the "Your listening" card (today in green, weekday initials).
- Toasts: "Sleep timer ended" when Eevee's timer pauses music with the app open; TikTok lookup says
  you're offline instead of failing.
- CI run 49669002637 green (5 test suites). IPAs rebuilt into `~/VMs/windows-11/shared/ipas/`.

## Round 3

- Greeting subline adds "N-day streak" after 3+ days in a row with music (today not played yet doesn't
  break it); Jump back in cards say when you last played them ("2 h ago", "Yesterday"). Both in
  `HomeMoment`, unit-tested.
- CI run 49672003506 green; IPAs rebuilt into `~/VMs/windows-11/shared/ipas/` (2026-12-16).

## Final round and polish

- Sheets opened from Home (Equalizer, Home settings) get a **Done** button and stay dark.
- Search tile long-press adds "Other versions of “current song”" (covers, remixes, live takes).
- "Your listening" card reads out how many of the last 7 days had music (VoiceOver).
- The TikTok tile no longer shows the search menu on long-press; that menu lives on the Search tile only.

## Final summary (2026-12-16)

Branch `overnight-home-qol` on top of `fix/polish2-device-issues`, all pushed. Last CI: run 49675514899, green.

- **Home redesign:** artwork-coloured aura, time-of-day greeting with icon, listening time and streak,
  polished 3×3 tile grid, 7-day chart, "2 h ago" on Jump back in.
- **Features:** speed & pitch, 15-band equalizer with AutoEq (upstream 7.5.1 port), song radio, hide Home
  shelves by heading, TikTok sound finder.
- **QoL:** the 12 listed in stage 3 plus the round 2/3/final additions above.
- **Tests (macOS, in CI):** Polish2DeviceIssues, SpotifyNavigation, HomeMoment, HomeFeedFilter.
- **IPAs:** `~/VMs/windows-11/shared/ipas/` (built from the last green run). Not in the VM's Downloads; see
  "Builds and checks" for why.
- **Untested on device:** everything from tonight. Highest risk: speed & pitch/equalizer audio rebinding
  on 9.1.94 (safe mode catches a crash loop) and whether 9.1.94's Home feed matches the shelf filter.

## Home redesign v3 (from the user's mockup, 2026-12-16)

Built: sky backdrop (drawn in code, time of day), lighter frosted glass, greeting pill with Search and
Settings, full player card (two-line title, waveform progress, centred transport, AirPlay output pill,
UP NEXT strip from Spotify's `nextTracks`), bento hub (TikTok Sound, Speed slider, Liked Songs,
Equalizer curve + preset, Sleep ring, Downloads, Recents mosaic). CI run 49732403210.

Not built, on purpose: Vibe Tuner (no way to steer Spotify's mix; replaced by a real Speed slider),
"hum to identify" (needs ShazamKit entitlements a sideloaded app can't get; paste-link only),
Liked count / "42.8 GB saved" / Shuffle Mood (no data or play API reachable), renaming Spotify's
filter chips and tab bar or adding AI DJ / Live tabs (Spotify's own UI), hiding the mini player (risky
blind; separate change), notifications bell (no route). The waveform shape is decorative (seeded per
track); Spotify exposes no real waveform.
