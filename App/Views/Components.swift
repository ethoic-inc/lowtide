import AVKit
import LowtideKit
import MediaPlayer
import SwiftUI

/// Cover art from the shared artwork cache, with a quiet placeholder. Shows any
/// size already in memory while the asked-for size loads, so big art never
/// starts blank.
struct CoverArt: View {
    @Environment(AppModel.self) private var model
    let id: String?
    var size: Int = 300
    var cornerRadius: CGFloat = Theme.tile
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(Theme.shallows.opacity(0.18))
            .overlay {
                if let image = image ?? model.artwork.cachedAny(id, preferring: size) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5)
            }
            .task(id: id) {
                let loaded = await model.artwork.image(id, size: size)
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
            .accessibilityHidden(true)
    }
}

/// "Hi-Res Lossless · 24-bit/96 kHz"
struct QualityBadge: View {
    let quality: AudioQuality

    var body: some View {
        if quality.tier != .unknown {
            HStack(spacing: Theme.xs) {
                if quality.tier != .lossy {
                    Image(systemName: "waveform")
                }
                Text(quality.label)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Theme.s)
            .padding(.vertical, 3)
            .foregroundStyle(quality.tier == .lossy ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            .background(.fill.tertiary, in: .capsule)
        }
    }
}

/// One song: artwork or track number, title and artist, then quiet details.
struct SongRow: View {
    @Environment(AppModel.self) private var model
    let song: Song
    var number: Int?
    var showsArtwork = false
    /// Off in Favorites, where every row would carry one.
    var showsHeart = true

    var body: some View {
        let player = model.player
        let isCurrent = player.current?.id == song.id
        let isFavorite = model.favorites.contains(song)
        let isKept = model.downloads.isKept(song)
        HStack(spacing: Theme.m) {
            if showsArtwork {
                CoverArt(id: song.coverArt, size: 120, cornerRadius: Theme.rowArt)
                    .frame(width: Theme.rowArtSize)
                    .overlay {
                        if isCurrent {
                            ZStack {
                                RoundedRectangle(cornerRadius: Theme.rowArt, style: .continuous).fill(.black.opacity(0.45))
                                PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(Theme.amber)
                            }
                            .transition(.opacity)
                        }
                    }
            } else if let number {
                Group {
                    if isCurrent {
                        PlayingIndicator(isPlaying: player.isPlaying)
                    } else {
                        Text("\(number)")
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(minWidth: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if let artist = song.artist {
                    Text(artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: Theme.s)
            HStack(spacing: Theme.s) {
                if showsHeart, isFavorite {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.amberDeep)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
                if isKept {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.secondary)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
                if let duration = song.duration {
                    Text(formatTime(TimeInterval(duration))).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: isFavorite)
        .animation(Motion.swap, value: isCurrent)
        .animation(Motion.swap, value: isKept)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(isCurrent: isCurrent, isFavorite: isFavorite, isKept: isKept))
        .accessibilityAddTraits(.isButton)
    }

    private func accessibilityText(isCurrent: Bool, isFavorite: Bool, isKept: Bool) -> String {
        var parts = [song.title]
        if let artist = song.artist { parts.append(artist) }
        if let duration = song.duration { parts.append(formatTime(TimeInterval(duration))) }
        if isCurrent { parts.append(model.player.isPlaying ? "Playing" : "Paused") }
        if isFavorite { parts.append("Favorite") }
        if isKept { parts.append("On this iPhone") }
        return parts.joined(separator: ", ")
    }
}

/// Heart, Play Next and Add to Queue for any song: in a long-press menu, and
/// as swipes in lists (right for Play Next, left for the heart).
struct SongMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let song: Song

    func body(content: Content) -> some View {
        let isOn = model.favorites.contains(song)
        content
            .contextMenu {
                HeartButton(isOn: isOn) { model.favorites.toggle(song) }
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.player.playNext(song) }
                Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") { model.player.addToQueue([song]) }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.player.playNext(song) }
                    .tint(Theme.shallows)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(isOn ? "Remove from Favorites" : "Favorite", systemImage: isOn ? "heart.slash" : "heart") {
                    model.favorites.toggle(song)
                }
                .tint(isOn ? .gray : Theme.amberDeep)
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

/// Square album tile for grids and shelves. Long-press to play it straight away.
struct AlbumTile: View {
    @Environment(AppModel.self) private var model
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.xs) {
            CoverArt(id: album.coverArt, size: 300)
                .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                .padding(.bottom, Theme.xs)
            Text(album.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(album.artist ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(.rect)
        .contextMenu {
            Button("Play", systemImage: "play.fill") { Task { await play(shuffled: false) } }
            Button("Shuffle", systemImage: "shuffle") { Task { await play(shuffled: true) } }
            let isOn = model.favorites.contains(album)
            HeartButton(isOn: isOn) { model.favorites.toggle(album) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([album.name, album.artist].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Play") { Task { await play(shuffled: false) } }
    }

    private func play(shuffled: Bool) async {
        let songs = (try? await model.api().album(id: album.id))?.songs ?? model.downloads.album(id: album.id)?.songs ?? []
        guard !songs.isEmpty else { return }
        shuffled ? model.player.shuffle(songs) : model.player.play(songs)
    }
}

/// An artist, playlist or album in a list: artwork, a title and one quiet line.
struct ArtworkRow: View {
    let coverArt: String?
    let title: String
    var subtitle: String?
    /// Artists get round art.
    var round = false

    var body: some View {
        HStack(spacing: Theme.m) {
            CoverArt(id: coverArt, size: 120, cornerRadius: round ? Theme.rowArtSize / 2 : Theme.rowArt)
                .frame(width: Theme.rowArtSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Loads a value once, with a retry when it fails and pull to refresh. Shows
/// `placeholder` (shaded) while loading, so the screen keeps its shape.
struct Loader<Value, Content: View, Placeholder: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var value: Value?
    @State private var error: Error?

    init(
        load: @escaping () async throws -> Value,
        @ViewBuilder content: @escaping (Value) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.load = load
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let value {
                content(value).refreshable { await run() }
            } else if let error {
                ProblemView(error: error) { Task { await run() } }
            } else {
                placeholder()
                    .redacted(reason: .placeholder)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading")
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
            if value == nil { self.error = error }
        }
    }
}

extension Loader where Placeholder == LoadingView {
    init(load: @escaping () async throws -> Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.init(load: load, content: content) { LoadingView() }
    }
}

/// The moon's reflection rippling while something loads.
struct LoadingView: View {
    var body: some View {
        MoonMark(size: 56, animating: true, tint: Theme.shallows)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .unredacted()
    }
}

/// A failed load, in plain words: offline, or the server's own reason.
struct ProblemView: View {
    let error: Error
    let retry: () -> Void

    var body: some View {
        let offline = Self.isOffline(error)
        ContentUnavailableView {
            Label(offline ? "Can't Reach Your Server" : "Couldn't Load", systemImage: offline ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(offline
                 ? "Check your connection. Favorites you keep on this iPhone still play."
                 : error.localizedDescription)
        } actions: {
            Button("Try Again", action: retry)
                .buttonStyle(.lowtideSecondary)
                .fixedSize()
        }
    }

    static func isOffline(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .timedOut, .cannotConnectToHost, .cannotFindHost].contains(code)
    }
}

func formatTime(_ seconds: TimeInterval) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// "12 songs · 48 min"
func songsSummary(_ songs: [Song]) -> String {
    let minutes = songs.reduce(0) { $0 + ($1.duration ?? 0) } / 60
    let count = songs.count == 1 ? "1 song" : "\(songs.count) songs"
    return minutes >= 60 ? "\(count) · \(minutes / 60) hr \(minutes % 60) min" : "\(count) · \(minutes) min"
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
        view.activeTintColor = UIColor(Theme.amber)
        view.tintColor = UIColor.white.withAlphaComponent(0.75) // sits on the dark Now Playing background
    }
}
