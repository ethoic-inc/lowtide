import LowtideKit
import SwiftUI

/// The mini player while a station is on.
struct RadioMiniPlayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let radio = model.radio
        HStack(spacing: 10) {
            if let station = radio.station {
                StationArtwork(station: station, size: 32, cornerRadius: 6)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(radio.nowPlaying?.title ?? radio.station?.name ?? "Radio")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(subtitle(radio))
                    .font(.caption)
                    .foregroundStyle(radio.errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if radio.isLoading {
                ProgressView().frame(width: 32)
            } else {
                Button { radio.togglePlayPause() } label: {
                    Image(systemName: radio.isPlaying ? "stop.fill" : "play.fill").frame(width: 32, height: 32)
                }
                .accessibilityLabel(radio.isPlaying ? "Stop" : "Play")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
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
        VStack(spacing: 20) {
            Capsule().fill(.white.opacity(0.35)).frame(width: 40, height: 5).padding(.top, 8)
            Spacer(minLength: 0)
            if let station = radio.station {
                StationArtwork(station: station, size: 300, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(radio.isPlaying ? 1 : 0.86)
                    .animation(.spring(duration: 0.45, bounce: 0.25), value: radio.isPlaying)
            }
            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(radio.nowPlaying?.title ?? radio.station?.name ?? "Radio")
                        .font(.title2.bold())
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    if let station = radio.station {
                        let isOn = model.radioLibrary.isSaved(station)
                        Button { model.radioLibrary.toggle(station) } label: {
                            Image(systemName: isOn ? "heart.fill" : "heart")
                        }
                        .font(.title2)
                        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.75)))
                        .symbolEffect(.bounce, value: isOn)
                        .accessibilityLabel(isOn ? "Remove from Saved" : "Save Station")
                    }
                }
                if let artist = radio.nowPlaying?.artist {
                    Text(artist).font(.title3).opacity(0.7).lineLimit(1)
                }
                if radio.nowPlaying != nil, let station = radio.station {
                    Text(station.name).font(.subheadline).opacity(0.6).lineLimit(1)
                }
                if let notice = model.radioLibrary.notice {
                    Text(notice).font(.caption).opacity(0.6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                LiveMark(isOn: radio.isPlaying)
                if let station = radio.station, let label = station.qualityLabel {
                    StationQualityBadge(label: label, lossless: station.isLossless).environment(\.colorScheme, .dark)
                }
                if let error = radio.errorMessage {
                    Text(error).font(.caption).opacity(0.7).lineLimit(1)
                }
                Spacer()
            }

            Button { radio.togglePlayPause() } label: {
                ZStack {
                    if radio.isLoading {
                        ProgressView().controlSize(.large).tint(.white)
                    } else {
                        Image(systemName: radio.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 54))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 70, height: 70)
            }
            .accessibilityLabel(radio.isPlaying || radio.isLoading ? "Stop" : "Play")

            VolumeSlider().frame(height: 34).tint(.white)

            HStack {
                Spacer()
                RoutePicker().frame(width: 44, height: 44)
                Spacer()
            }
            .padding(.bottom, 8)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .background {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.42, blue: 0.48), Color(red: 0.03, green: 0.1, blue: 0.16)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }
}

/// A small "LIVE" capsule that glows while the stream is playing.
struct LiveMark: View {
    let isOn: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(isOn ? Color.red : Color.white.opacity(0.4)).frame(width: 6, height: 6)
            Text("LIVE")
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.white.opacity(0.12), in: .capsule)
        .accessibilityLabel(isOn ? "Live" : "Live, stopped")
    }
}
