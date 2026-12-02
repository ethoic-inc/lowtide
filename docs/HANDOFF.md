# Lowtide handoff

_Updated 2026-12-01._

## State
- 0.1.0, first build. Not on TestFlight or the App Store.
- Works in the simulator against demo.navidrome.org: sign-in, Home shelves,
  Library (playlists, artists, albums, favorites, recently added), search,
  album and playlist pages, playback with gapless queue, Now Playing, queue,
  Lock Screen controls. CarPlay templates build; check them in the simulator's
  CarPlay window.

## Blockers
- CarPlay on a real device needs Apple's CarPlay audio entitlement for
  com.ethoic.lowtide (request at developer.apple.com/contact/carplay). The
  device entitlements file stays empty until it's granted.

## Next
- Progressive streaming so the first song starts before its file finishes
  downloading (see the `shortcut:` note in `TrackCache.swift`).
- Downloads for offline listening, starring in Now Playing, lyrics
  (OpenSubsonic `getLyricsBySongId`), iPad and Mac layouts.
- Check Now Playing eligibility and CarPlay on a real iPhone.
