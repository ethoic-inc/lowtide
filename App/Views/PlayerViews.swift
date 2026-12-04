import LowtideKit
import SwiftUI

/// Sits above the tab bar. Shows what's playing, or a quiet empty state.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        HStack(spacing: 10) {
            CoverArt(id: player.current?.coverArt, size: 120, cornerRadius: 6)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(player.current?.title ?? "Not Playing")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let error = player.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red).lineLimit(1)
                } else if let artist = player.current?.artist {
                    Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if player.isLoading {
                ProgressView().frame(width: 32)
            } else {
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 32, height: 32)
                }
                .disabled(player.current == nil)
            }
            Button { player.next() } label: {
                Image(systemName: "forward.fill").frame(width: 32, height: 32)
            }
            .disabled(player.current == nil)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
    }
}

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var scrubbing: Double?
    @State private var showingQueue = false

    var body: some View {
        let player = model.player
        VStack(spacing: 20) {
            Capsule().fill(.white.opacity(0.35)).frame(width: 40, height: 5).padding(.top, 8)

            if showingQueue {
                QueueList()
            } else {
                Spacer(minLength: 0)
                CoverArt(id: player.current?.coverArt, size: 900, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.86)
                    .animation(.spring(duration: 0.45, bounce: 0.25), value: player.isPlaying)
                    .padding(.horizontal, 8)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(player.current?.title ?? "Not Playing")
                        .font(.title2.bold())
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let song = player.current {
                        let isOn = model.favorites.contains(song)
                        HeartButton(isOn: isOn) { model.favorites.toggle(song) }
                            .labelStyle(.iconOnly)
                            .font(.title2)
                            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.75)))
                            .symbolEffect(.bounce, value: isOn)
                    }
                }
                Text(player.current?.artist ?? " ")
                    .font(.title3)
                    .opacity(0.7)
                    .lineLimit(1)
                if let song = player.current {
                    HStack(spacing: 8) {
                        QualityBadge(quality: song.quality).environment(\.colorScheme, .dark)
                        if let output = player.output, song.quality.tier != .lossy {
                            Label(output.label, systemImage: output.isNative ? "checkmark.circle" : "arrow.triangle.2.circlepath")
                                .font(.caption)
                                .opacity(0.7)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                Slider(
                    value: Binding(get: { scrubbing ?? player.currentTime }, set: { scrubbing = $0 }),
                    in: 0...max(player.duration, 1)
                ) { editing in
                    if !editing, let value = scrubbing {
                        player.seek(to: value)
                        scrubbing = nil
                    }
                }
                .tint(.white)
                HStack {
                    Text(formatTime(scrubbing ?? player.currentTime))
                    Spacer()
                    Text("-" + formatTime(max(0, player.duration - (scrubbing ?? player.currentTime))))
                }
                .font(.caption.monospacedDigit())
                .opacity(0.7)
            }

            HStack {
                Spacer()
                Button { player.previous() } label: { Image(systemName: "backward.fill") }
                Spacer()
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 54))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 70, height: 70)
                }
                Spacer()
                Button { player.next() } label: { Image(systemName: "forward.fill") }
                Spacer()
            }
            .font(.system(size: 34))
            .disabled(player.current == nil)

            VolumeSlider().frame(height: 34).tint(.white)

            HStack {
                Button { player.setShuffle(!player.queue.isShuffled) } label: {
                    Image(systemName: "shuffle").opacity(player.queue.isShuffled ? 1 : 0.5)
                }
                Spacer()
                RoutePicker().frame(width: 44, height: 44)
                Spacer()
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                        .opacity(player.queue.repeatMode == .off ? 0.5 : 1)
                }
                Spacer()
                Button { withAnimation { showingQueue.toggle() } } label: {
                    Image(systemName: "list.bullet").opacity(showingQueue ? 1 : 0.5)
                }
            }
            .font(.title3)
            .padding(.bottom, 8)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.42, blue: 0.48), Color(red: 0.03, green: 0.1, blue: 0.16)],
                    startPoint: .top, endPoint: .bottom
                )
                CoverArt(id: player.current?.coverArt, size: 900, cornerRadius: 0)
                    .scaledToFill()
                    .blur(radius: 80)
                    .opacity(0.45)
            }
            .ignoresSafeArea()
        }
        .presentationDragIndicator(.hidden)
    }
}

/// Up Next, tap to jump.
struct QueueList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let queue = model.player.queue
        VStack(alignment: .leading, spacing: 8) {
            Text("Up Next").font(.headline)
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(queue.songs.enumerated()), id: \.offset) { index, song in
                        Button { model.player.jump(to: index) } label: {
                            HStack(spacing: 12) {
                                CoverArt(id: song.coverArt, size: 120, cornerRadius: 4).frame(width: 40)
                                VStack(alignment: .leading) {
                                    Text(song.title).lineLimit(1)
                                    Text(song.artist ?? "").font(.caption).opacity(0.7).lineLimit(1)
                                }
                                Spacer()
                                if index == queue.index {
                                    Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: model.player.isPlaying)
                                }
                            }
                            .opacity(index < queue.index ? 0.5 : 1)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .id(index)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onAppear { proxy.scrollTo(queue.index, anchor: .top) }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
