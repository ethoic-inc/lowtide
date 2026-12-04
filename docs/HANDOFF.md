# Lowtide handoff

_Updated 2026-12-04._

## State
- 0.1.0 (2), the first build with CarPlay, is on TestFlight as "Lowtide Music" (the plain name was taken;
  the home-screen name stays Lowtide), Testing in the internal group
  "Jake's iPhone". Not on the App Store.
- Works in the simulator against demo.navidrome.org: sign-in, Home shelves,
  Library (playlists, artists, albums, favorites, recently added), search,
  album and playlist pages, playback with gapless queue, Now Playing, queue,
  Lock Screen controls. CarPlay templates build; check them in the simulator's
  CarPlay window.
- Hearts on songs and albums (rows, album page, Now Playing) and Keep on This
  iPhone in Library > Favorites: downloads every favorite's original file to
  Application Support, skips what's already there, removes unhearted songs,
  waits for Wi-Fi unless cellular is on, and plays kept files first.
- Playback stability: downloads retry and resume mid-file, playback waits
  for a dropped connection and picks up at the same spot, a song that won't
  play is skipped (three in a row stops), formats iOS can't decode go straight
  to a server conversion, the engine is rebuilt after an iOS audio reset, and
  the next two songs are prefetched. Now Playing says whether the device plays
  the file at its own sample rate ("Plays at 96 kHz, untouched").
- UI polish (branch `claude/ui-polish`, in review): one look from the icon,
  night-teal surfaces and amber for Play and what's playing, set in
  `App/Views/Theme.swift` (spacing, radii, button styles). Branded sign-in,
  See All on Home shelves, play from a long press on any album, swipe for Play
  Next or heart, artist pages, Play/Shuffle for favorites, calmer Now Playing
  with a custom scrubber, Up Next sections, search that focuses and never
  flashes "No Results". Before/after shots: `docs/screenshots/ui-polish/`.
- The simulator sometimes has no audio output (CoreAudio "no system object");
  check playback on a real iPhone, ideally with a USB DAC for hi-res rates.

## Blockers
- None. Apple granted the CarPlay audio entitlement (2026-12-04); it's on the
  App ID, the App Store profile and Config/Lowtide.entitlements.

## Next
- Progressive streaming so the first song starts before its file finishes
  downloading (see the `shortcut:` note in `TrackCache.swift`).
- Downloads finish only while the app is open or just closed (see the
  `shortcut:` note in `Downloads.swift`); move to a background URLSession if
  big first syncs need to finish overnight.
- Keeping playlists offline, lyrics
  (OpenSubsonic `getLyricsBySongId`), iPad and Mac layouts.
- Check Now Playing eligibility and CarPlay on a real iPhone.
