import LowtideKit
import SwiftUI

/// Library > Radio: saved stations first, then popular near you, genres and search.
struct RadioView: View {
    @Environment(AppModel.self) private var model
    @State private var popular: [RadioStation] = []
    @State private var tags: [RadioTag] = []
    @State private var loadError: String?
    @State private var query = ""
    @State private var results: [RadioStation]?
    @State private var searching = false

    var body: some View {
        let library = model.radioLibrary
        List {
            if let results {
                Section(searching ? "Searching…" : "Stations") {
                    if results.isEmpty && !searching {
                        Text("No stations match “\(query)”.").foregroundStyle(.secondary)
                    }
                    ForEach(results) { StationRow(station: $0) }
                }
            } else {
                Section {
                    if library.saved.isEmpty {
                        Text("Heart a station to keep it here. Saved stations are stored on your music server.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(library.saved) { StationRow(station: $0) }
                } header: {
                    Text("Saved")
                } footer: {
                    if let notice = library.notice { Text(notice) }
                }

                Section(popularTitle) {
                    if let loadError, popular.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.s) {
                            Label(loadError, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary)
                            Button("Try Again") { Task { await loadDirectory() } }
                                .buttonStyle(.lowtideSecondary)
                        }
                        .padding(.vertical, Theme.xs)
                    } else if popular.isEmpty {
                        MoonMark(size: 36, animating: true, tint: Theme.shallows)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.m)
                    }
                    ForEach(popular.prefix(12)) { StationRow(station: $0) }
                }

                if !tags.isEmpty {
                    Section("Genres") {
                        ForEach(tags.prefix(24)) { tag in
                            NavigationLink {
                                RadioGenreView(tag: tag)
                            } label: {
                                LabeledContent(tag.name.capitalized, value: tag.stationcount.formatted())
                            }
                        }
                    }
                }

                Section {
                    Text("Station directory by Radio Browser (radio-browser.info).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Radio")
        .searchable(text: $query, prompt: "Stations, genres, cities")
        .task(id: query) { await search() }
        .task { await loadDirectory() }
        .refreshable {
            await library.refresh()
            await loadDirectory()
        }
    }

    private var popularTitle: String {
        guard let region = Locale.current.region?.identifier,
              let name = Locale.current.localizedString(forRegionCode: region) else { return "Popular" }
        return "Popular in \(name)"
    }

    private func loadDirectory() async {
        let directory = model.radioLibrary.directory
        do {
            async let near = nearby(directory)
            async let genres = directory.tags(limit: 40)
            popular = try await near
            tags = (try? await genres) ?? tags
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Most played in this country; the world's most played if the country has few.
    private func nearby(_ directory: RadioBrowserClient) async throws -> [RadioStation] {
        if let region = Locale.current.region?.identifier {
            let local = try await directory.search(RadioQuery(countryCode: region, order: .clickcount, limit: 30))
            if local.count >= 5 { return local }
        }
        return try await directory.topClicked(limit: 30)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { results = nil; return }
        try? await Task.sleep(for: .milliseconds(350)) // wait for typing to pause
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        let directory = model.radioLibrary.directory
        // Names first; a genre match ("jazz") fills in when names find little.
        let byName = (try? await directory.search(RadioQuery(name: text, limit: 40))) ?? []
        guard !Task.isCancelled else { return }
        var found = byName
        if byName.count < 10, let byTag = try? await directory.search(RadioQuery(tag: text.lowercased(), limit: 30)) {
            let known = Set(found.map(\.id))
            found += byTag.filter { !known.contains($0.id) }
        }
        guard !Task.isCancelled else { return }
        results = found
    }
}

/// One genre's stations, most played first.
struct RadioGenreView: View {
    @Environment(AppModel.self) private var model
    let tag: RadioTag

    var body: some View {
        Loader {
            try await model.radioLibrary.directory.search(RadioQuery(tag: tag.name, order: .clickcount, limit: 80))
        } content: { stations in
            List(stations) { StationRow(station: $0) }
        }
        .navigationTitle(tag.name.capitalized)
    }
}

/// Station logo, name, genres, quality and a heart. Tap to play.
struct StationRow: View {
    @Environment(AppModel.self) private var model
    let station: RadioStation

    var body: some View {
        let radio = model.radio
        let isCurrent = radio.station?.id == station.id
        let isSaved = model.radioLibrary.isSaved(station)
        HStack(spacing: Theme.s) {
            Button {
                radio.play(model.radioLibrary.resolved(station))
            } label: {
                HStack(spacing: Theme.m) {
                    StationArtwork(station: station, size: Theme.rowArtSize)
                        .overlay {
                            if isCurrent {
                                // Station logos are often dark or busy: a deeper scrim and a
                                // heavier mark keep "what's playing" readable on any of them.
                                // The bars breathe at full strength instead of PlayingIndicator's
                                // variable color, which fades them to nearly nothing mid-cycle.
                                RoundedRectangle(cornerRadius: Theme.rowArt).fill(Theme.night.opacity(0.72))
                                Image(systemName: "waveform")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Theme.amber)
                                    .symbolEffect(.breathe.plain.byLayer, isActive: radio.isPlaying)
                                    .accessibilityLabel(radio.isPlaying ? "Playing" : "Paused")
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name)
                            .font(.body.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            .lineLimit(1)
                        HStack(spacing: Theme.s) {
                            if let label = station.qualityLabel { StationQualityBadge(label: label, lossless: station.isLossless) }
                            if let line = station.tagLine {
                                Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button {
                model.radioLibrary.toggle(station)
            } label: {
                Image(systemName: isSaved ? "heart.fill" : "heart")
                    .foregroundStyle(isSaved ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 36, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSaved ? "Remove from Saved" : "Save Station")
            .sensoryFeedback(.impact(weight: .light), trigger: isSaved)
        }
        .contextMenu {
            Button("Play", systemImage: "play.fill") { radio.play(model.radioLibrary.resolved(station)) }
            Button(isSaved ? "Remove from Saved" : "Save Station", systemImage: isSaved ? "heart.slash" : "heart") {
                model.radioLibrary.toggle(station)
            }
            if let homepage = station.homepage {
                Link(destination: homepage) { Label("Station Website", systemImage: "safari") }
            }
        }
    }
}

/// "FLAC" / "AAC 320", in the same capsule as the music quality badge.
struct StationQualityBadge: View {
    let label: String
    let lossless: Bool

    var body: some View {
        HStack(spacing: Theme.xs) {
            if lossless { Image(systemName: "waveform") }
            Text(label)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, Theme.s)
        .padding(.vertical, 3)
        .foregroundStyle(lossless ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .background(.fill.tertiary, in: .capsule)
    }
}

/// The station's logo, or Lowtide's tile while it loads or when there is none.
struct StationArtwork: View {
    @Environment(AppModel.self) private var model
    let station: RadioStation
    var size: CGFloat
    var cornerRadius: CGFloat = Theme.rowArt
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                // Logos come in every shape: fit them on a quiet tile.
                Color.white.opacity(0.92)
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.08)
            } else {
                StationFallbackArt(name: station.name)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .task(id: station.id) {
            image = model.radioArtwork.cached(station)
            if image == nil { image = await model.radioArtwork.image(for: station) }
        }
    }
}

/// Lowtide's tile for stations without a logo: night-teal water, a radio wave
/// and the station's first letter.
struct StationFallbackArt: View {
    let name: String

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(colors: [Theme.shallows, Theme.night], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: side * 0.62, weight: .light))
                    .foregroundStyle(Theme.moonlight.opacity(0.12))
                Text(initial)
                    .font(.system(size: side * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.moonlight.opacity(0.92))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var initial: String {
        let letters = name.drop { !$0.isLetter && !$0.isNumber }
        return letters.first.map { String($0).uppercased() } ?? "•"
    }
}
