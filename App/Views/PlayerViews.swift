import LowtideKit
import SwiftUI

/// Sits above the tab bar. Shows what's playing with its progress, or, when
/// nothing is, one tap to shuffle the library.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    /// Inline when the tab bar shrinks on scroll: the bar sits between the tab
    /// button and Search with little room, so drop the artist line and Next.
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @State private var shuffling = false
    @State private var nextTaps = 0

    var body: some View {
        let player = model.player
        let inline = placement == .inline
        if let song = player.current {
            HStack(spacing: inline ? Theme.s : Theme.m) {
                CoverArt(id: song.coverArt, size: 120, cornerRadius: Theme.rowArt)
                    .frame(width: inline ? 28 : 32)
                    .id(song.id)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let error = player.errorMessage {
                        Text(error).font(.caption).foregroundStyle(.red).lineLimit(1)
                    } else if !inline, let artist = song.artist {
                        Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .id(song.id)
                .transition(.opacity.combined(with: .offset(y: 6)))
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens Now Playing")
                Spacer(minLength: Theme.xs)
                Group {
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.transport(diameter: 38))
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    }
                }
                .frame(width: 38, height: 38)
                if !inline {
                    Button {
                        nextTaps += 1
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .symbolEffect(.bounce.byLayer, value: nextTaps)
                    }
                    .buttonStyle(.transport(diameter: 38))
                    .accessibilityLabel("Next")
                }
            }
            .foregroundStyle(.primary)
            .animation(Motion.swap, value: song.id)
            .padding(.leading, inline ? Theme.s : Theme.m)
            .padding(.trailing, inline ? Theme.xs : Theme.m)
            .overlay(alignment: .bottom) {
                ProgressLine(fraction: player.duration > 0 ? player.currentTime / player.duration : 0)
                    .padding(.horizontal, inline ? Theme.m : Theme.xl)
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
                        .font(.subheadline.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Theme.amberFill, in: .circle)
                        .foregroundStyle(Theme.night)
                    Text("Shuffle Everything").font(.subheadline.weight(.semibold))
                    Spacer()
                    if shuffling { ProgressView() }
                }
                .padding(.horizontal, Theme.m)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: shuffling) { _, now in now }
            .disabled(shuffling)
            .accessibilityHint("Plays a random mix from your library")
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}

/// "Plays at 96 kHz, untouched" or "Device plays at 48 kHz", beside or under
/// the quality badge.
private struct OutputNote: View {
    let output: OutputMatch

    var body: some View {
        Label(output.label, systemImage: output.isNative ? "checkmark.circle" : "arrow.triangle.2.circlepath")
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .imageScale(.small)
            .foregroundStyle(Theme.moonlight.opacity(0.62))
            .lineLimit(1)
            .fixedSize()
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
    @State private var previousTaps = 0
    @State private var nextTaps = 0

    var body: some View {
        let player = model.player
        VStack(spacing: 0) {
            Capsule().fill(Theme.moonlight.opacity(0.35)).frame(width: 40, height: 5).padding(.top, Theme.s)
                .accessibilityHidden(true)

            if showingQueue {
                QueueList()
                    .padding(.top, Theme.l)
                    // Rows fade out above the title instead of being cut off.
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.bottom, Theme.l)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                Spacer(minLength: 0)
                ZStack {
                    CoverArt(id: player.current?.coverArt, size: 900, cornerRadius: Theme.card)
                        .id(player.current?.id)
                        .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity),
                                                removal: .opacity))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.card, style: .continuous)
                        .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                }
                .shadow(color: .black.opacity(player.isPlaying ? 0.45 : 0.25),
                        radius: player.isPlaying ? 30 : 14, y: player.isPlaying ? 16 : 8)
                .scaleEffect(player.isPlaying ? 1 : 0.88)
                .animation(.spring(duration: 0.55, bounce: 0.22), value: player.isPlaying)
                .animation(Motion.swap, value: player.current?.id)
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .padding(.vertical, Theme.xl)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: Theme.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(player.current?.title ?? "Not Playing")
                        .font(.system(size: 24, weight: .bold))
                        .tracking(-0.3)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(Motion.swap, value: player.current?.id)
                    Spacer(minLength: Theme.s)
                    if let song = player.current {
                        let isOn = model.favorites.contains(song)
                        FavoriteButton(isOn: isOn, size: 24, onColor: Theme.amber,
                                       offColor: Theme.moonlight.opacity(0.75)) { model.favorites.toggle(song) }
                            .padding(.trailing, -10)
                    }
                }
                Text(player.current?.artist ?? " ")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.moonlight.opacity(0.62))
                    .lineLimit(1)
                if let song = player.current {
                    let badge = QualityBadge(quality: song.quality).environment(\.colorScheme, .dark)
                    let output = song.quality.tier == .lossy ? nil : player.output
                    // Side by side when both fit on one line, else stacked;
                    // neither ever wraps mid-phrase.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.s) {
                            badge
                            if let output { OutputNote(output: output) }
                        }
                        VStack(alignment: .leading, spacing: Theme.xs) {
                            badge
                            if let output { OutputNote(output: output) }
                        }
                    }
                    .padding(.top, Theme.xs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Scrubber(time: player.currentTime, duration: player.duration) { player.seek(to: $0) }
                .padding(.top, Theme.xl)

            HStack {
                Spacer()
                Button {
                    previousTaps += 1
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .symbolEffect(.bounce.byLayer.down, value: previousTaps)
                }
                .buttonStyle(.transport(diameter: 60))
                .accessibilityLabel("Previous")
                Spacer()
                Button { player.togglePlayPause() } label: {
                    ZStack {
                        Circle().fill(Theme.amberFill)
                            .overlay { Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1).blendMode(.overlay) }
                            .shadow(color: Theme.amber.opacity(player.isPlaying ? 0.5 : 0.25), radius: player.isPlaying ? 18 : 8, y: 6)
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Theme.night)
                            .offset(x: player.isPlaying ? 0 : 2) // optical centering for the triangle
                            .contentTransition(.symbolEffect(.replace.downUp))
                    }
                    .frame(width: 76, height: 76)
                    .animation(Motion.swap, value: player.isPlaying)
                }
                .buttonStyle(.transport(diameter: 76, highlight: Theme.amber))
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Spacer()
                Button {
                    nextTaps += 1
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .symbolEffect(.bounce.byLayer.down, value: nextTaps)
                }
                .buttonStyle(.transport(diameter: 60))
                .accessibilityLabel("Next")
                Spacer()
            }
            .disabled(player.current == nil)
            .padding(.top, Theme.m)

            VolumeSlider().frame(height: 34).tint(Theme.moonlight)
                .padding(.top, Theme.m)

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
                    withAnimation(Motion.swap) { showingQueue.toggle() }
                }
            }
            .padding(.top, Theme.s)
            .padding(.bottom, Theme.s)
        }
        .foregroundStyle(Theme.moonlight)
        .padding(.horizontal, Theme.xxl - 4)
        .background { ArtBackground(coverArt: player.current?.coverArt).ignoresSafeArea() }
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
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
                .frame(width: 44, height: 32)
                .background {
                    Capsule().fill(Theme.moonlight)
                        .scaleEffect(isOn ? 1 : 0.4)
                        .opacity(isOn ? 1 : 0)
                }
                .frame(height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isOn)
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
            .sensoryFeedback(.selection, trigger: dragging == nil)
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
        .buttonStyle(.row)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Theme.moonlight.opacity(0.12))
        .accessibilityLabel([song.title, song.artist].compactMap { $0 }.joined(separator: ", "))
    }
}
