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
