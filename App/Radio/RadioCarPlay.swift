import CarPlay
import LowtideKit
import UIKit

/// CarPlay's Radio tab: Saved, Popular and Genres. Plays through the same
/// `RadioPlayer` as the phone.
@MainActor
final class RadioCarPlay {
    let template: CPListTemplate
    private weak var interfaceController: CPInterfaceController?
    private var model: AppModel { AppModel.shared }

    init(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        template = CPListTemplate(title: "Radio", sections: [])
        template.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")
        template.emptyViewSubtitleVariants = ["Loading…"]
        Task { await load() }
    }

    private func load() async {
        let library = model.radioLibrary
        await library.refresh()
        var sections: [CPListSection] = []
        if !library.saved.isEmpty {
            sections.append(CPListSection(items: library.saved.map(item), header: "Saved", sectionIndexTitle: nil))
        }
        let genres = CPListItem(text: "Genres", detailText: nil, image: UIImage(systemName: "square.grid.2x2"))
        genres.accessoryType = .disclosureIndicator
        genres.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.pushGenres()
                completion()
            }
        }
        let popular = (try? await nearby()) ?? []
        if !popular.isEmpty {
            sections.append(CPListSection(items: popular.prefix(12).map(item), header: "Popular", sectionIndexTitle: nil))
        }
        sections.append(CPListSection(items: [genres]))
        if popular.isEmpty && library.saved.isEmpty {
            template.emptyViewSubtitleVariants = ["Couldn't reach the radio directory."]
        }
        template.updateSections(sections)
    }

    private func nearby() async throws -> [RadioStation] {
        let directory = model.radioLibrary.directory
        if let region = Locale.current.region?.identifier {
            let local = try await directory.search(RadioQuery(countryCode: region, order: .clickcount, limit: 20))
            if local.count >= 5 { return local }
        }
        return try await directory.topClicked(limit: 20)
    }

    private func pushGenres() async {
        guard let tags = try? await model.radioLibrary.directory.tags(limit: 30) else { return }
        let items = tags.map { tag in
            let item = CPListItem(text: tag.name.capitalized, detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    await self?.pushStations(tag: tag)
                    completion()
                }
            }
            return item
        }
        interfaceController?.pushTemplate(CPListTemplate(title: "Genres", sections: [CPListSection(items: items)]), animated: true, completion: nil)
    }

    private func pushStations(tag: RadioTag) async {
        let stations = (try? await model.radioLibrary.directory.search(RadioQuery(tag: tag.name, order: .clickcount, limit: 40))) ?? []
        let list = CPListTemplate(title: tag.name.capitalized, sections: [CPListSection(items: stations.map(item))])
        list.emptyViewSubtitleVariants = ["No stations."]
        interfaceController?.pushTemplate(list, animated: true, completion: nil)
    }

    private func item(_ station: RadioStation) -> CPListItem {
        let item = CPListItem(text: station.name, detailText: [station.qualityLabel, station.tagLine].compactMap { $0 }.joined(separator: " · "))
        item.isPlaying = model.radio.station?.id == station.id
        item.setImage(model.radioArtwork.cached(station) ?? RadioArtwork.fallback(for: station))
        Task { [weak item, model] in
            if let image = await model.radioArtwork.image(for: station) { item?.setImage(image) }
        }
        item.handler = { [weak self] _, completion in
            guard let self else { completion(); return }
            self.model.radio.play(self.model.radioLibrary.resolved(station))
            if let controller = self.interfaceController, controller.topTemplate !== CPNowPlayingTemplate.shared {
                controller.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
            }
            completion()
        }
        return item
    }
}
