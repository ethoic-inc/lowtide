# Lowtide

A native iPhone music player for your own music server. Lowtide plays the
library you keep on your own drive, at full quality, on your phone and in your
car.

<p>
<img src="docs/screenshots/home.png" width="240" alt="Home">
<img src="docs/screenshots/album.png" width="240" alt="An album">
<img src="docs/screenshots/now-playing.png" width="240" alt="Now Playing">
</p>

## What it does

- **Your server, your files.** Works with [Navidrome](https://www.navidrome.org)
  and other OpenSubsonic servers (Gonic, Airsonic-Advanced and others).
- **Hi-fi playback.** Original files play untouched: FLAC and ALAC up to
  24-bit, with no transcoding. Songs play back to back with no gap.
- **Hearts and Keep on This iPhone.** Heart songs and albums; the hearts live
  on your server, so they match everywhere. Turn on Keep on This iPhone and
  every favorite downloads as the original file and plays with no signal.
  Unheart something and its download goes away.
- **CarPlay.** Home, playlists, albums and Now Playing on your car's screen.
- **Lock Screen and Control Center.** Play, pause, skip and scrub from anywhere.
- **Private.** Your password stays in the Keychain on your phone. Lowtide signs
  each request with a salted token and talks only to your server.

## Try it

1. Run a Navidrome server, or use the public demo at `demo.navidrome.org`
   (username and password `demo`).
2. Open `Lowtide.xcodeproj` in Xcode 26 or later and run the Lowtide scheme on
   an iPhone or the simulator (iOS 26).
3. Enter your server address, username and password.

The `LowtideKit` package holds the server client and play queue and has its
own tests: `cd LowtideKit && swift test`.

## CarPlay

CarPlay works in the simulator out of the box (I/O > External Displays >
CarPlay). Running it on a real iPhone in a car needs Apple's CarPlay audio
entitlement on your developer account.

## Status

Early. Works today: lossless and hi-res playback with no gaps, hearts, Keep
Favorites on This iPhone, and playback that rides out dropped connections.
Planned next: progressive streaming, lyrics, and a Mac and iPad layout.

## License

MIT. See [LICENSE](LICENSE).

---

An open-source project from **Ethoic Inc**. Useful intelligence. Human control.
Questions: hello@ethoic.com
