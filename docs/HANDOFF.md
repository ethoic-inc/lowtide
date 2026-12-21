Parked by Jake 2026-12-21: no work until he reopens it.

# Lowtide handoff

_Updated 2026-12-04._

## State
- 0.1.0 (5), with the redesign, internet radio, visual polish, the
  album-art Now Playing, downloads in Settings and the compact album header,
  is uploaded to TestFlight as "Lowtide Music" (the plain name was taken;
  the home-screen name stays Lowtide), Testing in the internal group
  "Internal testers". Not on the App Store.
- TestFlight upload: archive, export with manual signing (Apple Distribution
  cert, "Lowtide App Store" profile), then `altool --upload-app` with the App Manager API
  key the Stratumus TestFlight script uses (it can't cloud-sign, so automatic
  export fails).
- Works in the simulator against demo.navidrome.org: sign-in, Home shelves,
  Library (playlists, artists, albums, favorites, recently added), search,
  album and playlist pages, playback with gapless queue, Now Playing, queue,
  Lock Screen controls. CarPlay templates build; check them in the simulator's
  CarPlay window.
- Hearts on songs and albums (rows, album page, Now Playing) and Download Favorites
  in Settings (person icon): downloads every favorite's original file to
  Application Support, skips what's already there, removes unhearted songs,
  waits for Wi-Fi unless cellular is on, and plays kept files first.
- Playback stability: downloads retry and resume mid-file, playback waits
  for a dropped connection and picks up at the same spot, a song that won't
  play is skipped (three in a row stops), formats iOS can't decode go straight
  to a server conversion, the engine is rebuilt after an iOS audio reset, and
  the next two songs are prefetched. Now Playing says whether the device plays
  the file at its own sample rate ("Plays at 96 kHz, untouched").
- UI polish (merged, #6): one look from the icon,
  night-teal surfaces and amber for Play and what's playing, set in
  `App/Views/Theme.swift` (spacing, radii, button styles). Branded sign-in,
  See All on Home shelves, play from a long press on any album, swipe for Play
  Next or heart, artist pages, Play/Shuffle for favorites, calmer Now Playing
  with a custom scrubber, Up Next sections, search that focuses and never
  flashes "No Results". Before/after shots: `docs/screenshots/ui-polish/`.
- Internet radio (branch `claude/radio-65fc5e`, in review): Library > Radio
  has Saved, Popular near you, Genres and search from Radio Browser (mirrors
  found by DNS, random pick, failover; User-Agent `Lowtide/<version>`). Hearts
  save stations to the server's internet radio list; non-admin accounts keep
  them on the phone with a quiet notice. Stations play on a separate AVPlayer
  (`App/Radio/RadioPlayer.swift`); radio and the music queue stop each other.
  Now Playing, the Lock Screen (live, no scrubber) and CarPlay (Radio tab:
  Saved, Popular, Genres) show the song the station names. Song titles come
  from a small side request every 20 s (one ICY metadata block, about one
  metaint of audio); a refused check (stream hosts rate-limit with 403) is
  retried, and only three answers without titles in a row stop it. HLS
  stations use AVPlayer's own metadata. Checked in the simulator with SomaFM
  Groove Salad: plays, title matches the stream.
- Visual polish (branch `claude/visual-polish`, in review): motion and
  feel in `App/Views/Motion.swift`. Buttons dip and spring back, transport
  buttons bloom and give a light tap, hearts pop with a ring and sparks and a
  firmer tap, shelves fade up in order, song changes cross-fade. Lit amber
  Play, crisp outlined Shuffle, continuous corners throughout, filled
  category icons in Library. Reduce Motion drops the burst and the slide-up.
  Before/after shots: `docs/screenshots/visual-polish/`.
- Now Playing takes its background from the album art: `ArtPalette` in
  LowtideKit (tested) picks the cover's main hue, kept dark enough for white
  text, and `App/Views/ArtBackground.swift` cross-fades it on song changes.
  Tighter spacing gives the art the full width; the queue fades out above the
  title. Shot: `docs/screenshots/now-playing-art/`.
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
- Check Now Playing eligibility and CarPlay on a real iPhone, including the
  Radio tab: this Xcode's Device Hub has its CarPlay window menu disabled, so
  the Radio tab has no screenshot yet.
- Radio: plain-http-only stations don't play. Streams try https first, which
  most hosts serve; `NSAllowsArbitraryLoadsForMedia` doesn't cover AVPlayer
  here. Info.plist also has `NSAllowsLocalNetworking`, which makes iOS ignore
  its `NSAllowsArbitraryLoads` (pre-existing); decide whether that's wanted.
- Radio: CarPlay Now Playing still shows shuffle and repeat while a station
  plays.
