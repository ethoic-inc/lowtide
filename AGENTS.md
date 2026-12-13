# Lowtide: working instructions

Lowtide is a native SwiftUI music player for OpenSubsonic servers (Navidrome
first), with hi-fi gapless playback and CarPlay. Open source (MIT), owned by
Ethoic Inc. Start with `docs/HANDOFF.md`.

## Layout
- `LowtideKit/`: Swift package. `SubsonicClient` (token auth, JSON
  endpoints, stream and cover art URLs), models, `AudioQuality`, `PlayQueue`.
  No UIKit; keep it testable with `swift test`.
- `App/`: the iOS app. The Xcode project uses a synchronized folder, so new
  files under `App/` are picked up without editing the project.
  - `Player/AudioPlayer.swift`: AVAudioEngine + AVAudioPlayerNode, gapless
    scheduling, Now Playing info, remote commands, scrobbling.
  - `Player/TrackCache.swift`: whole-file download cache (4 GB, least recently
    played pruned first).
  - `CarPlay/CarPlaySceneDelegate.swift`: CarPlay templates.
  - `Views/`: SwiftUI screens.

## Rules
- Swift 6 with MainActor default isolation. Callbacks from the audio thread
  must be nonisolated and hop to the MainActor; never touch app state from them.
- Play original files (`format=raw`). Transcode only formats iOS can't decode.
- Never commit credentials, a personal server address or a real account.
  Tests and screenshots use the public Navidrome demo.
- The look is Lowtide's own (teal accent, wave mark). Don't copy another
  player's name, icons or layout.
- Write "Ethoic Inc" with no period.

## Verify
- `cd LowtideKit && swift test`
- `xcodebuild -project Lowtide.xcodeproj -scheme Lowtide -destination 'platform=iOS Simulator,name=<an existing iPhone>' build`
  with a DerivedData folder under `~/Library/Caches/lowtide-build/`; delete
  it when the task is done. Reuse existing simulators.
- Launch argument `-LowtideDemoSignIn` signs in to the demo for screenshots.
- CI: `.github/workflows/ci.yml` runs both.

## Release (autonomous release rule)
Merging to main deploys: no. CI only builds and tests; no Xcode Cloud check, deploying workflow or other hookup (checked 2026-12-13).
