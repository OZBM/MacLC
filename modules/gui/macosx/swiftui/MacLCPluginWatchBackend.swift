/*****************************************************************************
 * MacLCPluginWatchBackend.swift: the Mac Watch backend for MacLCUI
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/* WatchBackend over the plugin's Objective-C Watch stack (MacLCAddonStore,
 * MacLCWatchLibrary, MacLCWatchDiscovery, MacLCWatchPlayback and
 * MacLCStreamFacts). Both interfaces share the same library file, add-ons
 * store, playback tracker and change notifications. */

import AppKit
import Foundation

final class MacLCPluginWatchBackend: WatchBackend {
    private let addonStore: MacLCAddonStore
    private let library: MacLCWatchLibrary
    private let discovery: MacLCWatchDiscovery
    private let playback: MacLCWatchPlayback

    private weak var store: WatchStore?
    private nonisolated(unsafe) var observers: [any NSObjectProtocol] = []

    /// Caches of Objective-C objects handed out as SwiftUI value types so
    /// subsequent actions reuse the original native instances.
    private var cachedItems: [String: MacLCAddonItem] = [:]
    private var cachedCatalogs: [String: MacLCAddonTitleCatalog] = [:]
    private var cachedVideos: [String: MacLCAddonVideo] = [:]
    private var cachedStreams: [String: MacLCAddonStream] = [:]
    private var cachedCollections: [String: MacLCWatchCollection] = [:]

    init(
        addonStore: MacLCAddonStore = .shared,
        library: MacLCWatchLibrary = .shared,
        discovery: MacLCWatchDiscovery = .shared,
        playback: MacLCWatchPlayback = .shared
    ) {
        self.addonStore = addonStore
        self.library = library
        self.discovery = discovery
        self.playback = playback
    }

    deinit {
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    // MARK: Synchronization

    private func syncAddonsAndDiscovery() {
        guard let store else { return }
        let nativeCatalogs = addonStore.titleCatalogs
        let primaryAddon = nativeCatalogs.first?.addon
        let servicesAddon = discovery.servicesAddon

        var catalogMap: [String: MacLCAddonTitleCatalog] = [:]
        catalogMap.reserveCapacity(nativeCatalogs.count)
        let mappedCatalogs = nativeCatalogs.map { native -> WatchCatalog in
            let id = Self.catalogID(for: native)
            catalogMap[id] = native
            return Self.watchCatalog(
                from: native,
                id: id,
                primaryAddon: primaryAddon,
                servicesAddon: servicesAddon
            )
        }
        cachedCatalogs = catalogMap

        let hasStreams = addonStore.hasStreamAddon
        let active = discovery.activeServices.map(Self.watchService(from:))
        let known = MacLCWatchDiscovery.knownServices.map(Self.watchService(from:))
        let country = discovery.activeServicesCountry() ?? "US"

        if store.catalogs != mappedCatalogs { store.catalogs = mappedCatalogs }
        if store.hasStreamSource != hasStreams { store.hasStreamSource = hasStreams }
        if store.activeServices != active { store.activeServices = active }
        if store.knownServices != known { store.knownServices = known }
        if store.servicesCountry != country { store.servicesCountry = country }
    }

    private func syncLibrary() {
        guard let store else { return }
        let continueList = library.continueWatchingEntries.map(watchEntry(from:))
        let favoritesList = library.favoriteEntries.map(watchEntry(from:))
        let historyList = library.historyEntries.map(watchEntry(from:))

        var allEntries: [String: WatchEntry] = [:]
        allEntries.reserveCapacity(historyList.count + favoritesList.count)
        for entry in historyList { allEntries[entry.id] = entry }
        for entry in favoritesList { allEntries[entry.id] = entry }
        for entry in continueList { allEntries[entry.id] = entry }

        if store.entries != allEntries { store.entries = allEntries }
        if store.continueWatching != continueList { store.continueWatching = continueList }
        if store.favorites != favoritesList { store.favorites = favoritesList }
        if store.history != historyList { store.history = historyList }
    }

    // MARK: WatchBackend — Lifecycle

    func attach(_ store: WatchStore) {
        self.store = store
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()

        observers.append(center.addObserver(
            forName: .MacLCAddonsDidChange,
            object: addonStore,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncAddonsAndDiscovery()
            }
        })

        observers.append(center.addObserver(
            forName: .MacLCWatchDiscoveryDidChange,
            object: discovery,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncAddonsAndDiscovery()
            }
        })

        observers.append(center.addObserver(
            forName: .MacLCWatchLibraryDidChange,
            object: library,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncLibrary()
            }
        })

        syncAddonsAndDiscovery()
        syncLibrary()
    }

    // MARK: WatchBackend — Browsing

    func titles(in catalog: WatchCatalog, genre: String?, skip: Int) async throws -> [WatchTitle] {
        guard let native = nativeCatalog(for: catalog) else {
            throw WatchError(
                title: String(localized: "Catalog unavailable"),
                detail: String(localized: "This catalog is no longer available from your installed add-ons.")
            )
        }
        let pending = PendingWatchRequest<[WatchTitle]>()
        let offset = UInt(max(0, skip))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    addonStore.fetchTitleCatalog(native, genre: genre, skip: offset) { [weak self] items, error in
                        MainActor.assumeIsolated {
                            if let items, error == nil {
                                let mapped = self?.mapTitles(items) ?? items.map(Self.untrackedWatchTitle(from:))
                                pending.finish(.success(mapped))
                            } else {
                                pending.finish(.failure(Self.watchError(for: error)))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    func search(_ query: String) async -> [WatchSearchSection] {
        let pending = PendingWatchRequest<[WatchSearchSection]>()
        let firstAddonID = addonStore.installedAddons.first?.identifier
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    pending.start(continuation) {
                        addonStore.searchTitles(query) { [weak self] groups in
                            MainActor.assumeIsolated {
                                var sections: [WatchSearchSection] = []
                                sections.reserveCapacity(groups.count)
                                for (index, group) in groups.enumerated() {
                                    guard group.error == nil, !group.items.isEmpty else { continue }
                                    let baseName: String
                                    switch group.type {
                                    case "movie": baseName = "Movies"
                                    case "series": baseName = "TV Shows"
                                    default:
                                        baseName = group.catalogName.isEmpty
                                            ? maclcWatchPlural(group.type)
                                            : group.catalogName
                                    }
                                    let sectionName: String
                                    if let firstAddonID, group.addon.identifier != firstAddonID {
                                        sectionName = "\(baseName) · \(group.addon.name)"
                                    } else {
                                        sectionName = baseName
                                    }
                                    let titles = self?.mapTitles(group.items)
                                        ?? group.items.map(Self.untrackedWatchTitle(from:))
                                    let sectionID = "\(group.addon.transportURL)|\(group.type)|\(group.catalogName)|\(index)"
                                    sections.append(WatchSearchSection(
                                        id: sectionID,
                                        name: sectionName,
                                        type: group.type,
                                        titles: titles
                                    ))
                                }
                                pending.finish(.success(sections))
                            }
                        }
                    }
                }
            } onCancel: {
                pending.cancel()
            }
        } catch {
            return []
        }
    }

    func meta(for title: WatchTitle) async throws -> WatchMeta {
        guard let item = nativeItem(for: title) else {
            return WatchMeta(title: title)
        }
        let pending = PendingWatchRequest<WatchMeta>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    addonStore.fetchMeta(for: item) { [weak self] meta, error in
                        MainActor.assumeIsolated {
                            if let error {
                                pending.finish(.failure(Self.watchError(for: error)))
                                return
                            }
                            guard let meta else {
                                let fallback = self?.watchTitle(from: item) ?? title
                                pending.finish(.success(WatchMeta(title: fallback)))
                                return
                            }
                            if !meta.videos.isEmpty {
                                self?.library.updateEpisodes(meta.videos, for: item)
                            }
                            let episodes = self?.mapEpisodes(meta.videos)
                                ?? meta.videos.map(Self.untrackedWatchEpisode(from:))
                            let mergedTitle = WatchTitle(
                                id: title.id,
                                type: title.type,
                                name: Self.nonEmpty(meta.name) ?? title.name,
                                releaseInfo: Self.nonEmpty(meta.releaseInfo) ?? title.releaseInfo ?? item.releaseInfo,
                                posterURL: meta.posterURL ?? title.posterURL ?? item.posterURL,
                                backgroundURL: meta.backgroundURL ?? title.backgroundURL ?? item.backgroundURL,
                                logoURL: meta.logoURL ?? title.logoURL ?? item.logoURL,
                                summary: Self.nonEmpty(meta.itemDescription) ?? title.summary ?? item.itemDescription,
                                genres: !meta.genres.isEmpty ? meta.genres : (!title.genres.isEmpty ? title.genres : item.genres),
                                imdbRating: Self.nonEmpty(meta.imdbRating) ?? title.imdbRating ?? item.imdbRating,
                                runtime: Self.formattedRuntime(meta.runtime) ?? title.runtime ?? Self.formattedRuntime(item.runtime),
                                addonTransportURL: title.addonTransportURL.isEmpty ? item.addon.transportURL : title.addonTransportURL
                            )
                            let trailerIDs = !meta.trailerYouTubeIdentifiers.isEmpty
                                ? meta.trailerYouTubeIdentifiers
                                : Self.nonEmpty(meta.trailerYouTubeIdentifier).map { [$0] } ?? []
                            let watchMeta = WatchMeta(
                                title: mergedTitle,
                                episodes: episodes,
                                cast: !meta.fullCast.isEmpty ? meta.fullCast : meta.cast,
                                directors: meta.directors,
                                writers: meta.writers,
                                trailerYouTubeID: trailerIDs.first,
                                trailerYouTubeIDs: trailerIDs,
                                country: Self.nonEmpty(meta.country),
                                awards: Self.nonEmpty(meta.awards),
                                released: meta.released
                            )
                            pending.finish(.success(watchMeta))
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    func related(to title: WatchTitle) async -> [WatchTitle] {
        let genres = title.genres.isEmpty ? (cachedItems[title.id]?.genres ?? []) : title.genres
        guard !genres.isEmpty else { return [] }

        let servicesAddonID = discovery.servicesAddon?.identifier
        for catalog in addonStore.titleCatalogs
        where catalog.identifier == "top"
            && catalog.type == title.type
            && catalog.addon.identifier != servicesAddonID {
            guard let genre = genres.lazy.compactMap({ genre in
                catalog.genres.first { $0.caseInsensitiveCompare(genre) == .orderedSame }
            }).first else { continue }
            let pending = PendingWatchRequest<[WatchTitle]>()
            do {
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { continuation in
                        pending.start(continuation) {
                            addonStore.fetchTitleCatalog(catalog, genre: genre, skip: 0) { [weak self] items, error in
                                MainActor.assumeIsolated {
                                    guard let items, error == nil else {
                                        pending.finish(.success([]))
                                        return
                                    }
                                    let others = items.filter { $0.identifier != title.id }.prefix(20)
                                    let mapped = self?.mapTitles(Array(others))
                                        ?? others.map(Self.untrackedWatchTitle(from:))
                                    pending.finish(.success(mapped))
                                }
                            }
                        }
                    }
                } onCancel: {
                    pending.cancel()
                }
            } catch {
                return []
            }
        }
        return []
    }

    // MARK: WatchBackend — Playing

    func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup> {
        let videoID = episode?.id ?? title.id
        let mediaType = title.type
        return AsyncStream { continuation in
            let requestBox = WatchStreamRequestBox()
            let request = addonStore.fetchStreams(
                forType: mediaType,
                videoIdentifier: videoID,
                eachGroup: { [weak self] group in
                    MainActor.assumeIsolated {
                        let mappedStreams = group.streams.enumerated().map { index, stream -> WatchStream in
                            self?.watchStream(from: stream, index: index)
                                ?? Self.untrackedWatchStream(from: stream, index: index)
                        }
                        let errorMessage = group.error.map { Self.watchError(for: $0).title }
                        continuation.yield(WatchStreamGroup(
                            addonName: group.addon.name,
                            streams: mappedStreams,
                            error: errorMessage
                        ))
                    }
                },
                completion: {
                    MainActor.assumeIsolated {
                        requestBox.clear()
                        continuation.finish()
                    }
                }
            )
            requestBox.set(request)
            continuation.onTermination = { _ in
                requestBox.cancel()
            }
        }
    }

    func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double?) {
        guard let item = nativeItem(for: title) else { return }
        let startPosition = max(0, resumeAt ?? 0)
        if let nativeStream = cachedStreams[stream.id] {
            let video = episode.flatMap { nativeVideo(for: $0, titleID: title.id) }
            playback.play(nativeStream, item: item, video: video, startPosition: startPosition)
        } else {
            let labelParts = [stream.facts.resolution, stream.addonName].compactMap { Self.nonEmpty($0) }
            let streamLabel = labelParts.isEmpty ? nil : labelParts.joined(separator: " · ")
            playback.playMRL(
                stream.mrl,
                streamLabel: streamLabel,
                item: item,
                videoIdentifier: episode?.id,
                season: episode?.season ?? 0,
                episode: episode?.episode ?? 0,
                episodeName: episode?.name,
                startPosition: startPosition
            )
        }
    }

    func resume(_ entry: WatchEntry) -> Bool {
        let nativeEntry = library.entry(forTitle: entry.title.id)
        guard let item = nativeEntry?.item ?? nativeItem(for: entry.title) else { return false }

        if let target = nativeEntry?.resumeTarget {
            guard target.kind == .resume, let progress = target.progress else { return false }
            return playback.resumeProgress(progress, item: item)
        }
        if let resume = entry.resume {
            guard resume.kind == .resume,
                  let progress = library.progress(forTitle: entry.title.id, video: resume.videoID) else {
                return false
            }
            return playback.resumeProgress(progress, item: item)
        }
        guard let progress = library.progress(forTitle: entry.title.id, video: nil), progress.canResume else {
            return false
        }
        return playback.resumeProgress(progress, item: item)
    }

    func playTrailer(youTubeID: String, title: WatchTitle) {
        guard !youTubeID.isEmpty else { return }
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        MacLCWatchPlayTrailer(youTubeID, title.name, window, nil)
    }

    // MARK: WatchBackend — Library

    func setFavorite(_ title: WatchTitle, _ favorite: Bool) {
        guard let item = nativeItem(for: title) else { return }
        library.setFavorite(favorite, for: item)
        syncLibrary()
    }

    func markWatched(_ title: WatchTitle, episodes: [WatchEpisode], _ watched: Bool) {
        guard let item = nativeItem(for: title) else { return }
        if episodes.isEmpty {
            library.markWatched(watched, for: item, video: nil)
        } else {
            let videos = episodes.compactMap { nativeVideo(for: $0, titleID: title.id) }
            if !videos.isEmpty {
                library.markWatched(watched, for: item, videos: videos)
            }
        }
        syncLibrary()
    }

    func removeFromHistory(_ title: WatchTitle) {
        library.remove(fromHistory: title.id)
        syncLibrary()
    }

    func clearHistory() {
        library.clearHistory()
        syncLibrary()
    }

    // MARK: WatchBackend — Discovery

    func edit(for type: WatchMediaType?, date: Date) -> [WatchCollection] {
        discovery.edit(for: date, mediaType: type, count: UInt(MacLCWatchDiscoveryData.editCount)).map(watchCollection(from:))
    }

    func nextEditDate(after date: Date) -> Date {
        discovery.nextEditDate(after: date)
    }

    func titles(in collection: WatchCollection) async -> [WatchTitle] {
        guard let native = nativeCollection(for: collection) else { return [] }
        if let cached = discovery.resolvedItems(for: native) {
            return mapTitles(cached)
        }
        let pending = PendingWatchRequest<[WatchTitle]>()
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    pending.start(continuation) {
                        discovery.resolve(native) { [weak self] items in
                            MainActor.assumeIsolated {
                                let resolved = self?.discovery.resolvedItems(for: native) ?? items
                                let mapped = self?.mapTitles(resolved)
                                    ?? resolved.map(Self.untrackedWatchTitle(from:))
                                pending.finish(.success(mapped))
                            }
                        }
                    }
                }
            } onCancel: {
                pending.cancel()
            }
        } catch {
            return []
        }
    }

    func genres(for type: WatchMediaType?) -> [String] {
        discovery.genres(forMediaType: type)
    }

    func symbolName(forGenre genre: String) -> String {
        MacLCWatchDiscovery.symbolName(forGenre: genre)
    }

    func catalog(for service: WatchService, type: WatchMediaType) -> WatchCatalog? {
        guard let nativeService = MacLCWatchDiscovery.service(forCode: service.code),
              let native = discovery.catalog(for: nativeService, type: type) else {
            return nil
        }
        let id = Self.catalogID(for: native)
        cachedCatalogs[id] = native
        let primaryAddon = addonStore.titleCatalogs.first?.addon
        return Self.watchCatalog(
            from: native,
            id: id,
            primaryAddon: primaryAddon,
            servicesAddon: discovery.servicesAddon
        )
    }

    func setServices(_ codes: [String], country: String) {
        discovery.setServiceCodes(codes, country: country) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncAddonsAndDiscovery()
            }
        }
    }

    // MARK: Native lookups

    private func nativeItem(for title: WatchTitle) -> MacLCAddonItem? {
        if let cached = cachedItems[title.id] {
            return cached
        }
        var raw: [String: Any] = [
            "id": title.id,
            "type": title.type,
            "name": title.name,
        ]
        if let poster = title.posterURL?.absoluteString { raw["poster"] = poster }
        if let background = title.backgroundURL?.absoluteString { raw["background"] = background }
        if let logo = title.logoURL?.absoluteString { raw["logo"] = logo }
        if let releaseInfo = Self.nonEmpty(title.releaseInfo) { raw["releaseInfo"] = releaseInfo }
        if !title.genres.isEmpty { raw["genres"] = title.genres }
        if let imdbRating = Self.nonEmpty(title.imdbRating) { raw["imdbRating"] = imdbRating }
        if let runtime = Self.nonEmpty(title.runtime) { raw["runtime"] = runtime }
        if let summary = Self.nonEmpty(title.summary) { raw["description"] = summary }

        guard let built = MacLCAddonItem(fromRawMeta: raw, addonTransportURL: title.addonTransportURL) else {
            return nil
        }
        cachedItems[title.id] = built
        return built
    }

    private func nativeCatalog(for catalog: WatchCatalog) -> MacLCAddonTitleCatalog? {
        if let cached = cachedCatalogs[catalog.id] {
            return cached
        }
        if let found = addonStore.titleCatalogs.first(where: { Self.catalogID(for: $0) == catalog.id }) {
            cachedCatalogs[catalog.id] = found
            return found
        }
        return nil
    }

    private func nativeVideo(for episode: WatchEpisode, titleID: String) -> MacLCAddonVideo? {
        if let cached = cachedVideos[episode.id] {
            return cached
        }
        var videoDict: [String: Any] = [
            "id": episode.id,
            "season": episode.season,
            "episode": episode.episode,
        ]
        if let name = Self.nonEmpty(episode.name) { videoDict["name"] = name }
        if let released = episode.released {
            videoDict["released"] = ISO8601DateFormatter().string(from: released)
        }
        if let thumbnail = episode.thumbnailURL?.absoluteString { videoDict["thumbnail"] = thumbnail }
        if let overview = Self.nonEmpty(episode.overview) { videoDict["overview"] = overview }

        let payload: [String: Any] = ["meta": ["videos": [videoDict]]]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let meta = try? MacLCAddonStore.meta(from: data, itemIdentifier: titleID),
              let video = meta.videos.first else {
            return nil
        }
        cachedVideos[episode.id] = video
        return video
    }

    private func nativeCollection(for collection: WatchCollection) -> MacLCWatchCollection? {
        if let cached = cachedCollections[collection.id] {
            return cached
        }
        if let found = discovery.pool.first(where: { $0.identifier == collection.id }) {
            cachedCollections[collection.id] = found
            return found
        }
        return nil
    }

    // MARK: Mapping

    private func mapTitles(_ items: [MacLCAddonItem]) -> [WatchTitle] {
        items.map(watchTitle(from:))
    }

    private func watchTitle(from item: MacLCAddonItem) -> WatchTitle {
        cachedItems[item.identifier] = item
        return Self.untrackedWatchTitle(from: item)
    }

    private static func untrackedWatchTitle(from item: MacLCAddonItem) -> WatchTitle {
        WatchTitle(
            id: item.identifier,
            type: item.type,
            name: item.name,
            releaseInfo: nonEmpty(item.releaseInfo),
            posterURL: item.posterURL,
            backgroundURL: item.backgroundURL,
            logoURL: item.logoURL,
            summary: nonEmpty(item.itemDescription),
            genres: item.genres,
            imdbRating: nonEmpty(item.imdbRating),
            runtime: formattedRuntime(item.runtime),
            addonTransportURL: item.addon.transportURL
        )
    }

    private static func catalogID(for catalog: MacLCAddonTitleCatalog) -> String {
        "\(catalog.addon.transportURL)|\(catalog.type)|\(catalog.identifier)"
    }

    private static func watchCatalog(
        from catalog: MacLCAddonTitleCatalog,
        id: String,
        primaryAddon: MacLCAddon?,
        servicesAddon: MacLCAddon?
    ) -> WatchCatalog {
        let isPrimary = primaryAddon != nil
            && catalog.addon.identifier == primaryAddon?.identifier
            && catalog.addon.transportURL == primaryAddon?.transportURL
        let isService = servicesAddon != nil
            && catalog.addon.identifier == servicesAddon?.identifier
        return WatchCatalog(
            id: id,
            catalogID: catalog.identifier,
            type: catalog.type,
            name: catalog.name,
            addonName: catalog.addon.name,
            isPrimaryAddon: isPrimary,
            isServiceCatalog: isService,
            genres: catalog.genres,
            requiresGenre: catalog.requiresGenre,
            supportsSkip: catalog.supportsSkip
        )
    }

    private func mapEpisodes(_ videos: [MacLCAddonVideo]) -> [WatchEpisode] {
        videos.map { video in
            cachedVideos[video.identifier] = video
            return Self.untrackedWatchEpisode(from: video)
        }
    }

    private static func untrackedWatchEpisode(from video: MacLCAddonVideo) -> WatchEpisode {
        WatchEpisode(
            id: video.identifier,
            season: video.season,
            episode: video.episode,
            name: nonEmpty(video.name),
            released: video.released,
            thumbnailURL: video.thumbnailURL,
            overview: nonEmpty(video.overview)
        )
    }

    private func watchStream(from stream: MacLCAddonStream, index: Int) -> WatchStream {
        let mapped = Self.untrackedWatchStream(from: stream, index: index)
        cachedStreams[mapped.id] = stream
        return mapped
    }

    private static func untrackedWatchStream(from stream: MacLCAddonStream, index: Int) -> WatchStream {
        let id = "\(stream.addon.identifier)|\(index)|\(stream.mrl)"
        let facts = streamFacts(from: MacLCStreamFacts(for: stream))
        let headline = nonEmpty(stream.headline) ?? stream.label
        return WatchStream(
            id: id,
            addonName: stream.addon.name,
            headline: headline,
            details: nonEmpty(stream.details),
            filename: nonEmpty(stream.filename),
            isTorrent: stream.infoHash != nil,
            isPlayable: true,
            facts: facts,
            mrl: stream.mrl
        )
    }

    private static func streamFacts(from facts: MacLCStreamFacts) -> WatchStreamFacts {
        let resolution: String? = facts.resolution == .resolutionUnknown
            ? nil
            : MacLCStreamFacts.name(for: facts.resolution)

        let dynamicRange: String?
        switch facts.dynamicRange {
        case .unknown, .SDR:
            dynamicRange = nil
        default:
            dynamicRange = MacLCStreamFacts.name(for: facts.dynamicRange)
        }

        let videoCodec: String?
        switch facts.videoCodec {
        case .unknown, .other:
            videoCodec = nil
        default:
            videoCodec = MacLCStreamFacts.name(for: facts.videoCodec)
        }

        let source: String? = facts.source == .unknown
            ? nil
            : MacLCStreamFacts.name(for: facts.source)

        let audio = facts.audio.map { track -> String in
            if let channels = nonEmpty(track.channels) {
                return "\(track.format) \(channels)"
            }
            return track.format
        }

        let languages = facts.languages
            .map { MacLCStreamFacts.displayName(forLanguage: $0) }
            .filter { !$0.isEmpty }
        let subtitleLanguages = facts.subtitleLanguages
            .map { MacLCStreamFacts.displayName(forLanguage: $0) }
            .filter { !$0.isEmpty }

        let verdict: WatchStreamFacts.Verdict
        switch facts.verdict {
        case .unknown: verdict = .unknown
        case .poor: verdict = .poor
        case .okay: verdict = .okay
        case .good: verdict = .good
        case .great: verdict = .great
        @unknown default: verdict = .unknown
        }

        let health: WatchStreamFacts.Health
        switch facts.health {
        case .unknown: health = .unknown
        case .none: health = .none
        case .weak: health = .weak
        case .fair: health = .fair
        case .good: health = .good
        case .excellent: health = .excellent
        @unknown default: health = .unknown
        }

        let sizeBytes = Int64(min(facts.sizeBytes, UInt64(Int64.max)))

        return WatchStreamFacts(
            resolution: resolution,
            dynamicRange: dynamicRange,
            videoCodec: videoCodec,
            source: source,
            audio: audio,
            languages: languages,
            subtitleLanguages: subtitleLanguages,
            sizeBytes: sizeBytes,
            seeders: facts.seeders,
            provider: nonEmpty(facts.provider),
            verdict: verdict,
            health: health,
            summary: streamSummary(for: facts, verdict: verdict, health: health)
        )
    }

    private static func streamSummary(
        for facts: MacLCStreamFacts,
        verdict: WatchStreamFacts.Verdict,
        health: WatchStreamFacts.Health
    ) -> String? {
        if verdict == .poor, let caution = facts.cautions.first, !caution.isEmpty {
            let message = Bundle.main.localizedString(forKey: caution, value: nil, table: nil)
            return message.hasSuffix(".") ? message : String(localized: "\(message).")
        }

        let quality: String?
        switch verdict {
        case .great: quality = String(localized: "Great picture")
        case .good: quality = String(localized: "Good picture")
        case .okay: quality = String(localized: "Okay picture")
        case .poor: quality = String(localized: "Low quality")
        case .unknown: quality = nil
        }

        let playback: String?
        switch health {
        case .excellent, .good: playback = String(localized: "plays smoothly")
        case .fair: playback = String(localized: "should play steadily")
        case .weak: playback = String(localized: "may pause to buffer")
        case .none: playback = String(localized: "nobody is sharing it")
        case .unknown: playback = nil
        }

        switch (quality, playback) {
        case let (q?, p?):
            return String(localized: "\(q), \(p).")
        case let (q?, nil):
            return String(localized: "\(q).")
        case let (nil, p?):
            let sentence = p.prefix(1).uppercased() + p.dropFirst()
            return String(localized: "\(sentence).")
        case (nil, nil):
            return nil
        }
    }

    private static func watchProgress(from progress: MacLCWatchProgress) -> WatchProgress {
        WatchProgress(
            videoID: progress.videoIdentifier,
            season: progress.season,
            episode: progress.episode,
            episodeName: nonEmpty(progress.episodeName),
            position: progress.position,
            duration: progress.duration,
            isWatched: progress.isWatched,
            lastPlayed: progress.lastPlayed
        )
    }

    private static func watchResume(from target: MacLCWatchResumeTarget) -> WatchResume {
        WatchResume(
            kind: target.kind == .nextUp ? .nextUp : .resume,
            videoID: target.videoIdentifier,
            season: target.season,
            episode: target.episode,
            episodeName: nonEmpty(target.episodeName),
            progress: target.progress.map(watchProgress(from:)),
            detailText: target.detailText
        )
    }

    private func watchEntry(from entry: MacLCWatchEntry) -> WatchEntry {
        WatchEntry(
            title: watchTitle(from: entry.item),
            isFavorite: entry.isFavorite,
            favoriteDate: entry.favoriteDate,
            lastPlayed: entry.lastPlayed,
            progress: entry.allProgress.map(Self.watchProgress(from:)),
            isWatched: entry.isWatched,
            fraction: entry.fraction,
            watchedEpisodeCount: Int(entry.watchedEpisodeCount),
            resume: entry.resumeTarget.map(Self.watchResume(from:))
        )
    }

    private func watchCollection(from collection: MacLCWatchCollection) -> WatchCollection {
        cachedCollections[collection.identifier] = collection
        return WatchCollection(
            id: collection.identifier,
            title: collection.title,
            subtitle: collection.subtitle,
            kind: collection.kind,
            symbolName: collection.symbolName,
            tintName: collection.tintName,
            sourceURL: collection.sourceURL,
            mediaType: collection.mediaType,
            entryCount: collection.entries.count
        )
    }

    private static func watchService(from service: MacLCWatchService) -> WatchService {
        WatchService(code: service.code, name: service.name, types: service.types)
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }

    private static func formattedRuntime(_ raw: String?) -> String? {
        guard let raw = nonEmpty(raw) else { return nil }
        return nonEmpty(MacLCFormatRuntime(raw))
    }

    // MARK: Errors

    private static func watchError(for error: (any Error)?) -> WatchError {
        if let nsError = error as NSError? {
            if let host = MacLCAddonsUnresolvedHost(nsError) {
                return WatchError(
                    title: String(localized: "Couldn't reach \(host)"),
                    detail: String(localized: "Check your internet connection and try again.")
                )
            }
            if nsError.domain == MacLCAddonsErrorDomain {
                switch nsError.code {
                case MacLCAddonsError.badAddress.rawValue:
                    return WatchError(
                        title: String(localized: "That address doesn't look right"),
                        detail: String(localized: "Check the add-on's address in Settings and try again.")
                    )
                case MacLCAddonsError.httpStatus.rawValue:
                    let status = (nsError.userInfo["status"] as? NSNumber)?.intValue ?? 0
                    return WatchError(
                        title: status > 0 ? "The server answered with error \(status)" : "The server isn't responding",
                        detail: String(localized: "Try again in a moment.")
                    )
                case MacLCAddonsError.notAnAddon.rawValue, MacLCAddonsError.badResponse.rawValue:
                    return WatchError(
                        title: String(localized: "Couldn't read the add-on's response"),
                        detail: String(localized: "This add-on returned data MacLC couldn't understand.")
                    )
                default:
                    break
                }
            }
            if nsError.domain == NSURLErrorDomain {
                switch nsError.code {
                case NSURLErrorTimedOut:
                    return WatchError(
                        title: String(localized: "The server took too long to respond"),
                        detail: String(localized: "Check your internet connection and try again.")
                    )
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                    return WatchError(
                        title: String(localized: "No internet connection"),
                        detail: String(localized: "Connect to the internet and try again.")
                    )
                default:
                    return WatchError(
                        title: String(localized: "Couldn't reach the add-on"),
                        detail: String(localized: "Check your internet connection and try again.")
                    )
                }
            }
        }
        return WatchError(
            title: String(localized: "Couldn't load this right now"),
            detail: error?.localizedDescription ?? "Try again in a moment."
        )
    }
}

/// Bridges a cancellable MacLCAddonRequest to CheckedContinuation, guaranteeing
/// the continuation is resumed exactly once even when cancellation races with completion.
private nonisolated final class PendingWatchRequest<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, any Error>?
    private var request: MacLCAddonRequest?
    private var cancelled = false

    init() {}

    func start(
        _ continuation: CheckedContinuation<Value, any Error>,
        makeRequest: () -> MacLCAddonRequest
    ) {
        let alreadyCancelled: Bool = lock.withLock {
            if cancelled { return true }
            self.continuation = continuation
            return false
        }
        if alreadyCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let req = makeRequest()
        let cancelNow: Bool = lock.withLock {
            if cancelled { return true }
            if self.continuation != nil { self.request = req }
            return false
        }
        if cancelNow {
            req.cancel()
        }
    }

    func finish(_ result: Result<Value, any Error>) {
        let cont: CheckedContinuation<Value, any Error>? = lock.withLock {
            let c = continuation
            continuation = nil
            request = nil
            return c
        }
        cont?.resume(with: result)
    }

    func cancel() {
        let (cont, req): (CheckedContinuation<Value, any Error>?, MacLCAddonRequest?) = lock.withLock {
            cancelled = true
            let c = continuation
            let r = request
            continuation = nil
            request = nil
            return (c, r)
        }
        req?.cancel()
        cont?.resume(throwing: CancellationError())
    }
}

/// Thread-safe holder for a MacLCAddonRequest cancelled from AsyncStream.onTermination.
private nonisolated final class WatchStreamRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: MacLCAddonRequest?
    private var cancelled = false

    init() {}

    func set(_ request: MacLCAddonRequest) {
        let cancelNow: Bool = lock.withLock {
            if cancelled { return true }
            self.request = request
            return false
        }
        if cancelNow {
            request.cancel()
        }
    }

    func clear() {
        lock.withLock {
            request = nil
        }
    }

    func cancel() {
        let req: MacLCAddonRequest? = lock.withLock {
            cancelled = true
            let r = request
            request = nil
            return r
        }
        req?.cancel()
    }
}
