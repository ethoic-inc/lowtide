import CarPlay
import LowtideKit
import UIKit

/// The car screen: a Home tab (Shuffle Everything plus recent albums) and a
/// Playlists tab. Playback goes through the same AudioPlayer as the phone.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var radio: RadioCarPlay? // Radio hook
    private var model: AppModel { AppModel.shared }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        configureNowPlaying()
        rebuild()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
    }

    // MARK: Root

    /// Rebuilds the tabs now and again whenever sign-in changes.
    private func rebuild() {
        guard let interfaceController else { return }
        let signedIn = withObservationTracking {
            model.isSignedIn
        } onChange: { [weak self] in
            Task { @MainActor in self?.rebuild() }
        }

        guard signedIn else {
            let item = CPListItem(text: "Open Lowtide on your iPhone", detailText: "Sign in to your music server to start listening.")
            let template = CPListTemplate(title: "Lowtide", sections: [CPListSection(items: [item])])
            interfaceController.setRootTemplate(template, animated: false, completion: nil)
            return
        }

        let home = CPListTemplate(title: "Home", sections: [])
        home.tabImage = UIImage(systemName: "water.waves")
        home.emptyViewSubtitleVariants = ["Loading…"]
        let playlists = CPListTemplate(title: "Playlists", sections: [])
        playlists.tabImage = UIImage(systemName: "music.note.list")
        playlists.emptyViewSubtitleVariants = ["Loading…"]

        // Radio hook: the Radio tab lives in App/Radio/RadioCarPlay.swift.
        let radio = RadioCarPlay(interfaceController: interfaceController)
        self.radio = radio
        let tabs = CPTabBarTemplate(templates: [home, playlists, radio.template])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)

        Task {
            await loadHome(into: home)
            await loadPlaylists(into: playlists)
        }
    }

    private func loadHome(into template: CPListTemplate) async {
        let shuffle = CPListItem(text: "Shuffle Everything", detailText: "A random mix from your library", image: UIImage(systemName: "shuffle"))
        shuffle.handler = { [weak self] _, completion in
            Task { @MainActor in
                if let songs = try? await self?.model.api().randomSongs(size: 100), !songs.isEmpty {
                    self?.model.player.play(songs)
                    self?.showNowPlaying()
                }
                completion()
            }
        }

        var sections = [CPListSection(items: [shuffle])]
        if let albums = try? await model.api().albumList(.newest, size: 24), !albums.isEmpty {
            let items = albums.map { albumItem($0) }
            sections.append(CPListSection(items: items, header: "Recently Added", sectionIndexTitle: nil))
        } else {
            template.emptyViewSubtitleVariants = ["Couldn't reach your server."]
        }
        template.updateSections(sections)
    }

    private func loadPlaylists(into template: CPListTemplate) async {
        guard let playlists = try? await model.api().playlists() else {
            template.emptyViewSubtitleVariants = ["Couldn't reach your server."]
            return
        }
        template.emptyViewSubtitleVariants = ["No playlists yet."]
        let items = playlists.map { playlist in
            let item = CPListItem(text: playlist.name, detailText: playlist.songCount.map { $0 == 1 ? "1 song" : "\($0) songs" })
            item.accessoryType = .disclosureIndicator
            loadArtwork(playlist.coverArt, into: item)
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    let songs = (try? await self?.model.api().playlist(id: playlist.id))?.entry ?? []
                    self?.pushSongs(title: playlist.name, songs: songs)
                    completion()
                }
            }
            return item
        }
        template.updateSections([CPListSection(items: items)])
    }

    // MARK: Lists

    private func albumItem(_ album: Album) -> CPListItem {
        let item = CPListItem(text: album.name, detailText: album.artist)
        item.accessoryType = .disclosureIndicator
        loadArtwork(album.coverArt, into: item)
        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                let songs = (try? await self?.model.api().album(id: album.id))?.songs ?? []
                self?.pushSongs(title: album.name, songs: songs)
                completion()
            }
        }
        return item
    }

    private func pushSongs(title: String, songs: [Song]) {
        let items = songs.enumerated().map { index, song in
            let item = CPListItem(text: song.title, detailText: song.artist)
            item.isPlaying = model.player.current?.id == song.id
            item.handler = { [weak self] _, completion in
                self?.model.player.play(songs, startAt: index)
                self?.showNowPlaying()
                completion()
            }
            return item
        }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        template.emptyViewSubtitleVariants = ["No songs."]
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func loadArtwork(_ id: String?, into item: CPListItem) {
        guard let id else { return }
        if let image = model.artwork.cached(id, size: 300) {
            item.setImage(image)
            return
        }
        Task { @MainActor [weak self] in
            if let image = await self?.model.artwork.image(id, size: 300) { item.setImage(image) }
        }
    }

    // MARK: Now Playing

    private func configureNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        let shuffle = CPNowPlayingShuffleButton { [weak self] _ in
            guard let player = self?.model.player else { return }
            player.setShuffle(!player.queue.isShuffled)
        }
        let repeatButton = CPNowPlayingRepeatButton { [weak self] _ in
            self?.model.player.cycleRepeat()
        }
        nowPlaying.updateNowPlayingButtons([shuffle, repeatButton])
        nowPlaying.isUpNextButtonEnabled = false
    }

    private func showNowPlaying() {
        guard let interfaceController else { return }
        if interfaceController.topTemplate === CPNowPlayingTemplate.shared { return }
        interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }
}
