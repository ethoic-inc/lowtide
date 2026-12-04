import LowtideKit
import SwiftUI

/// The mini player while a station is on.
struct RadioMiniPlayer: View {
    @Environment(AppModel.self) private var model
    /// Inline beside the shrunken tab bar: title only, so it has room.
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let radio = model.radio
        let inline = placement == .inline
        HStack(spacing: inline ? Theme.s : Theme.m) {
            if let station = radio.station {
                StationArtwork(station: station, size: inline ? 28 : 32)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(radio.nowPlaying?.title ?? radio.station?.name ?? "Radio")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if !inline || radio.errorMessage != nil {
                    Text(subtitle(radio))
                        .font(.caption)
                        .foregroundStyle(radio.errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens Now Playing")
            Spacer(minLength: Theme.xs)
            Group {
                if radio.isLoading {
                    ProgressView()
                } else {
                    Button { radio.togglePlayPause() } label: {
                        Image(systemName: radio.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.transport(diameter: 38))
                    .accessibilityLabel(radio.isPlaying ? "Stop" : "Play")
                }
            }
            .frame(width: 38, height: 38)
        }
        .foregroundStyle(.primary)
        .padding(.leading, inline ? Theme.s : Theme.m)
        .padding(.trailing, inline ? Theme.xs : Theme.m)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func subtitle(_ radio: RadioPlayer) -> String {
        if let error = radio.errorMessage { return error }
        guard let station = radio.station else { return "" }
        if let artist = radio.nowPlaying?.artist { return "\(artist) · \(station.name)" }
        return radio.nowPlaying == nil ? "Live Radio" : station.name
    }
}

/// Now Playing for a live station: no scrubber, a LIVE mark, the song the
/// station says is on, and stop instead of skip.
struct RadioNowPlayingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let radio = model.radio
        VStack(spacing: Theme.xl) {
            Capsule().fill(Theme.moonlight.opacity(0.35)).frame(width: 40, height: 5).padding(.top, Theme.s)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            if let station = radio.station {
                StationArtwork(station: station, size: 300, cornerRadius: Theme.card)
                    .shadow(color: .black.opacity(radio.isPlaying ? 0.45 : 0.25),
                            radius: radio.isPlaying ? 30 : 14, y: radio.isPlaying ? 16 : 8)
                    .scaleEffect(radio.isPlaying ? 1 : 0.88)
                    .animation(.spring(duration: 0.55, bounce: 0.22), value: radio.isPlaying)
            }
            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: Theme.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(radio.nowPlaying?.title ?? radio.station?.name ?? "Radio")
                        .font(.title2.bold())
                        .lineLimit(2)
                    Spacer(minLength: Theme.s)
                    if let station = radio.station {
                        let isOn = model.radioLibrary.isSaved(station)
                        FavoriteButton(isOn: isOn, size: 24, onColor: Theme.amber,
                                       offColor: Theme.moonlight.opacity(0.75),
                                       labels: ("Remove from Saved", "Save Station")) {
                            model.radioLibrary.toggle(station)
                        }
                        .padding(.trailing, -10)
                    }
                }
                if let artist = radio.nowPlaying?.artist {
                    Text(artist).font(.title3).foregroundStyle(Theme.moonlight.opacity(0.7)).lineLimit(1)
                }
                if radio.nowPlaying != nil, let station = radio.station {
                    Text(station.name).font(.subheadline).foregroundStyle(Theme.moonlight.opacity(0.6)).lineLimit(1)
                }
                if let notice = model.radioLibrary.notice {
                    Text(notice).font(.caption).foregroundStyle(Theme.moonlight.opacity(0.6))
                }
                HStack(spacing: Theme.s) {
                    LiveMark(isOn: radio.isPlaying)
                    if let station = radio.station, let label = station.qualityLabel {
                        StationQualityBadge(label: label, lossless: station.isLossless).environment(\.colorScheme, .dark)
                    }
                    if let error = radio.errorMessage {
                        Text(error).font(.caption).foregroundStyle(Theme.moonlight.opacity(0.7)).lineLimit(1)
                    }
                }
                .padding(.top, Theme.xs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { radio.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Theme.amberFill)
                        .overlay { Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1).blendMode(.overlay) }
                        .shadow(color: Theme.amber.opacity(radio.isPlaying ? 0.5 : 0.25), radius: radio.isPlaying ? 18 : 8, y: 6)
                    if radio.isLoading {
                        ProgressView().controlSize(.large).tint(Theme.night)
                    } else {
                        Image(systemName: radio.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Theme.night)
                            .offset(x: radio.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace.downUp))
                    }
                }
                .frame(width: 76, height: 76)
                .animation(Motion.swap, value: radio.isPlaying)
            }
            .buttonStyle(.transport(diameter: 76, highlight: Theme.amber))
            .accessibilityLabel(radio.isPlaying || radio.isLoading ? "Stop" : "Play")

            VolumeSlider().frame(height: 34).tint(Theme.moonlight)

            HStack {
                Spacer()
                RoutePicker().frame(width: 44, height: 44)
                    .accessibilityLabel("Play on another speaker")
                Spacer()
            }
            .padding(.bottom, Theme.s)
        }
        .foregroundStyle(Theme.moonlight)
        .padding(.horizontal, Theme.xxl - 4)
        .background {
            ZStack {
                Theme.nightGradient
                if let station = radio.station {
                    StationArtwork(station: station, size: 600, cornerRadius: 0)
                        .blur(radius: 90)
                        .opacity(0.35)
                }
                // Keeps text on light logos readable.
                LinearGradient(colors: [.clear, Theme.night.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
        .presentationDragIndicator(.hidden)
    }
}

/// A small "LIVE" capsule that glows while the stream is playing.
struct LiveMark: View {
    let isOn: Bool

    var body: some View {
        HStack(spacing: Theme.xs) {
            Circle().fill(isOn ? Color.red : Theme.moonlight.opacity(0.4)).frame(width: 6, height: 6)
            Text("LIVE")
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, Theme.s)
        .padding(.vertical, 3)
        .background(Theme.moonlight.opacity(0.12), in: .capsule)
        .accessibilityLabel(isOn ? "Live" : "Live, stopped")
    }
}
