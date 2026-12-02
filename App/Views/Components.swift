import AVKit
import LowtideKit
import MediaPlayer
import SwiftUI

/// Cover art from the shared artwork cache, with a quiet placeholder.
struct CoverArt: View {
    @Environment(AppModel.self) private var model
    let id: String?
    var size: Int = 300
    var cornerRadius: CGFloat = 8
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image = image ?? model.artwork.cached(id, size: size) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .task(id: id) {
                image = await model.artwork.image(id, size: size)
            }
    }
}

/// "Hi-Res Lossless · 24-bit/96 kHz"
struct QualityBadge: View {
    let quality: AudioQuality

    var body: some View {
        if quality.tier != .unknown {
            HStack(spacing: 4) {
                if quality.tier != .lossy {
                    Image(systemName: "waveform")
                }
                Text(quality.label)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(quality.tier == .lossy ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            .background(.fill.tertiary, in: .capsule)
        }
    }
}

struct SongRow: View {
    @Environment(AppModel.self) private var model
    let song: Song
    var number: Int?
    var showsArtwork = false

    var body: some View {
        let isCurrent = model.player.current?.id == song.id
        HStack(spacing: 12) {
            if showsArtwork {
                CoverArt(id: song.coverArt, size: 120, cornerRadius: 4).frame(width: 44)
            } else if let number {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: model.player.isPlaying)
                    } else {
                        Text("\(number)")
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if let artist = song.artist {
                    Text(artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if model.favorites.contains(song) {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(.tint)
                    .accessibilityLabel("Favorite")
            }
            if model.downloads.isKept(song) {
                Image(systemName: "arrow.down.circle.fill").font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("On this iPhone")
            }
            if let duration = song.duration {
                Text(formatTime(TimeInterval(duration)))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }
}

/// Play next / add to queue for any song.
struct SongMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let song: Song

    func body(content: Content) -> some View {
        content.contextMenu {
            HeartButton(isOn: model.favorites.contains(song)) { model.favorites.toggle(song) }
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.player.playNext(song) }
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") { model.player.addToQueue([song]) }
        }
    }
}

/// Favorite / Remove from Favorites, for menus and toolbars.
struct HeartButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(isOn ? "Remove from Favorites" : "Favorite", systemImage: isOn ? "heart.fill" : "heart", action: action)
            .sensoryFeedback(.impact(weight: .light), trigger: isOn)
    }
}

extension View {
    func songMenu(_ song: Song) -> some View { modifier(SongMenu(song: song)) }
}

/// Square album tile for grids and carousels.
struct AlbumTile: View {
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverArt(id: album.coverArt, size: 300)
            Text(album.name).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(album.artist ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// Loads a value once, with a retry when it fails and pull to refresh.
struct Loader<Value, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?

    var body: some View {
        Group {
            if let value {
                content(value).refreshable { await run() }
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await run() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if value == nil { await run() } }
    }

    private func run() async {
        do {
            value = try await load()
            error = nil
        } catch is CancellationError {
        } catch {
            if value == nil { self.error = error.localizedDescription }
        }
    }
}

func formatTime(_ seconds: TimeInterval) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// The system volume slider (hardware buttons move it too).
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsVolumeSlider = true
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

/// AirPlay and Bluetooth output picker.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(named: "AccentColor")
        view.tintColor = UIColor.white.withAlphaComponent(0.75) // sits on the dark Now Playing background
    }
}
