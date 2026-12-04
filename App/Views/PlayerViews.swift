import LowtideKit
import SwiftUI

/// Sits above the tab bar. Shows what's playing with its progress, or, when
/// nothing is, one tap to shuffle the library.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @State private var shuffling = false

    var body: some View {
        let player = model.player
        if let song = player.current {
            HStack(spacing: Theme.m) {
                CoverArt(id: song.coverArt, size: 120, cornerRadius: Theme.rowArt)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let error = player.errorMessage {
                        Text(error).font(.caption).foregroundStyle(.red).lineLimit(1)
                    } else if let artist = song.artist {
                        Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens Now Playing")
                Spacer(minLength: Theme.xs)
                Group {
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    }
                }
                .frame(width: 36, height: 36)
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").frame(width: 36, height: 36)
                }
                .accessibilityLabel("Next")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.m)
            .overlay(alignment: .bottom) {
                ProgressLine(fraction: player.duration > 0 ? player.currentTime / player.duration : 0)
                    .padding(.horizontal, Theme.xl)
            }
            // The accessory bar has a fixed height; larger text would clip.
            // VoiceOver still reads the full title and artist.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        } else {
            Button {
                Task {
                    shuffling = true
                    defer { shuffling = false }
                    if let songs = try? await model.api().randomSongs(size: 100), !songs.isEmpty {
                        model.player.play(songs)
                    }
                }
            } label: {
                HStack(spacing: Theme.m) {
                    Image(systemName: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(.tint.opacity(0.16), in: .circle)
                        .foregroundStyle(.tint)
                    Text("Shuffle Everything").font(.subheadline.weight(.semibold))
                    Spacer()
                    if shuffling { ProgressView() }
                }
                .padding(.horizontal, Theme.m)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(shuffling)
            .accessibilityHint("Plays a random mix from your library")
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}

/// A hairline of progress under the mini player.
private struct ProgressLine: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.primary.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(.tint).frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @State private var showingQueue = false

    var body: some View {
        let player = model.player
        VStack(spacing: Theme.xl) {
            Capsule().fill(Theme.moonlight.opacity(0.35)).frame(width: 40, height: 5).padding(.top, Theme.s)
                .accessibilityHidden(true)

            if showingQueue {
                QueueList()
            } else {
                Spacer(minLength: 0)
                CoverArt(id: player.current?.coverArt, size: 900, cornerRadius: Theme.card)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.9)
                    .animation(.spring(duration: 0.5, bounce: 0.15), value: player.isPlaying)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: Theme.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(player.current?.title ?? "Not Playing")
                        .font(.title2.bold())
                        .lineLimit(1)
                    Spacer(minLength: Theme.s)
                    if let song = player.current {
                        let isOn = model.favorites.contains(song)
                        HeartButton(isOn: isOn) { model.favorites.toggle(song) }
                            .labelStyle(.iconOnly)
                            .font(.title2)
                            .foregroundStyle(isOn ? Theme.amber : Theme.moonlight.opacity(0.75))
                            .symbolEffect(.bounce, value: isOn)
                    }
                }
                Text(player.current?.artist ?? " ")
                    .font(.title3)
                    .foregroundStyle(Theme.moonlight.opacity(0.7))
                    .lineLimit(1)
                if let song = player.current {
                    HStack(spacing: Theme.s) {
                        QualityBadge(quality: song.quality).environment(\.colorScheme, .dark)
                        if let output = player.output, song.quality.tier != .lossy {
                            Label(output.label, systemImage: output.isNative ? "checkmark.circle" : "arrow.triangle.2.circlepath")
                                .font(.caption)
                                .foregroundStyle(Theme.moonlight.opacity(0.7))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .padding(.top, Theme.xs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Scrubber(time: player.currentTime, duration: player.duration) { player.seek(to: $0) }

            HStack {
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").frame(width: 56, height: 56)
                }
                .accessibilityLabel("Previous")
                Spacer()
                Button { player.togglePlayPause() } label: {
                    ZStack {
                        Circle().fill(Theme.amber)
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Theme.night)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 76, height: 76)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Spacer()
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").frame(width: 56, height: 56)
                }
                .accessibilityLabel("Next")
                Spacer()
            }
            .font(.system(size: 30))
            .disabled(player.current == nil)

            VolumeSlider().frame(height: 34).tint(Theme.moonlight)

            HStack {
                ModeButton(systemImage: "shuffle", isOn: player.queue.isShuffled, label: "Shuffle") {
                    player.setShuffle(!player.queue.isShuffled)
                }
                Spacer()
                RoutePicker().frame(width: 44, height: 44)
                    .accessibilityLabel("Play on another speaker")
                Spacer()
                ModeButton(systemImage: player.queue.repeatMode == .one ? "repeat.1" : "repeat",
                           isOn: player.queue.repeatMode != .off,
                           label: player.queue.repeatMode == .one ? "Repeat One" : "Repeat") {
                    player.cycleRepeat()
                }
                Spacer()
                ModeButton(systemImage: "list.bullet", isOn: showingQueue, label: "Queue") {
                    withAnimation(.snappy) { showingQueue.toggle() }
                }
            }
            .padding(.bottom, Theme.s)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.moonlight)
        .padding(.horizontal, Theme.xxl - 4)
        .background {
            ZStack {
                Theme.nightGradient
                CoverArt(id: player.current?.coverArt, size: 900, cornerRadius: 0)
                    .scaledToFill()
                    .blur(radius: 90)
                    .opacity(0.35)
                // Keeps text on light artwork readable.
                LinearGradient(colors: [.clear, Theme.night.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
        .presentationDragIndicator(.hidden)
    }
}

/// Shuffle, repeat and queue: a filled capsule when on, so it doesn't rely on dimming.
private struct ModeButton: View {
    let systemImage: String
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(isOn ? Theme.night : Theme.moonlight.opacity(0.8))
                .frame(width: 44, height: 32)
                .background(isOn ? AnyShapeStyle(Theme.moonlight) : AnyShapeStyle(.clear), in: .capsule)
                .frame(height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .animation(.snappy(duration: 0.2), value: isOn)
    }
}

/// A thin track that thickens while you drag it, with times underneath.
struct Scrubber: View {
    let time: TimeInterval
    let duration: TimeInterval
    let seek: (TimeInterval) -> Void
    @State private var dragging: TimeInterval?

    var body: some View {
        let shown = dragging ?? time
        let total = max(duration, 1)
        VStack(spacing: Theme.s) {
            GeometryReader { geo in
                let fraction = min(max(shown / total, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.moonlight.opacity(0.2))
                    Capsule().fill(Theme.moonlight).frame(width: geo.size.width * fraction)
                }
                .frame(height: dragging == nil ? 5 : 10)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragging = min(max(value.location.x / geo.size.width, 0), 1) * total
                        }
                        .onEnded { _ in
                            if let dragging { seek(dragging) }
                            dragging = nil
                        }
                )
            }
            .frame(height: 24)
            .animation(.snappy(duration: 0.2), value: dragging == nil)
            HStack {
                Text(formatTime(shown))
                Spacer()
                Text("-" + formatTime(max(0, duration - shown)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.moonlight.opacity(dragging == nil ? 0.65 : 1))
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(formatTime(shown)) of \(formatTime(duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: seek(min(time + 15, duration))
            case .decrement: seek(max(time - 15, 0))
            @unknown default: break
            }
        }
    }
}

/// What's playing, then Up Next; tap to jump. Played songs stay out of the way.
struct QueueList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let queue = model.player.queue
        let songs = Array(queue.songs.enumerated())
        List {
            if queue.songs.indices.contains(queue.index) {
                Section {
                    row(queue.index, queue.songs[queue.index], isCurrent: true)
                } header: { header("Now Playing") }
            }
            Section {
                let upcoming = songs.filter { $0.offset > queue.index }
                if upcoming.isEmpty {
                    Text("Nothing else queued. Long-press a song for Play Next.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.moonlight.opacity(0.65))
                        .listRowBackground(Color.clear)
                }
                ForEach(upcoming, id: \.offset) { index, song in
                    row(index, song, isCurrent: false)
                }
            } header: { header("Up Next") }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(maxHeight: .infinity)
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(Theme.moonlight).textCase(nil)
    }

    private func row(_ index: Int, _ song: Song, isCurrent: Bool) -> some View {
        Button { model.player.jump(to: index) } label: {
            HStack(spacing: Theme.m) {
                CoverArt(id: song.coverArt, size: 120, cornerRadius: Theme.rowArt).frame(width: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).lineLimit(1)
                    Text(song.artist ?? "").font(.caption).foregroundStyle(Theme.moonlight.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                if isCurrent {
                    PlayingIndicator(isPlaying: model.player.isPlaying).foregroundStyle(Theme.amber)
                }
            }
            .foregroundStyle(Theme.moonlight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Theme.moonlight.opacity(0.12))
        .accessibilityLabel([song.title, song.artist].compactMap { $0 }.joined(separator: ", "))
    }
}
