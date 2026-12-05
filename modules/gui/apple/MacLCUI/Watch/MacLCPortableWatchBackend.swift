/*****************************************************************************
 * MacLCPortableWatchBackend.swift: Watch over HTTP for iOS, iPadOS, visionOS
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

import Foundation

public final class MacLCPortableWatchBackend: WatchBackend, MacLCAppModelClient {
    #if os(macOS)
    public static var canPlayTorrents = true
    #else
    public static var canPlayTorrents = false
    #endif

    private static let cinemetaBaseURL = "https://v3-cinemeta.strem.io"
    nonisolated private static let requestTimeout: TimeInterval = 20.0
    private static let saveInterval: TimeInterval = 5.0
    private static let seekDeviation: TimeInterval = 3.0
    private static let seekSettle: TimeInterval = 10.0
    private static let seekWindow: TimeInterval = 10.0
    private static let seekGrace: TimeInterval = 20.0

    private static let defaultTrackers = [
        "udp://tracker.opentrackr.org:1337/announce",
        "udp://open.stealth.si:80/announce",
        "udp://tracker.torrent.eu.org:451/announce",
        "udp://exodus.desync.com:6969/announce",
        "udp://open.demonii.com:1337/announce",
    ]

    private let defaults: UserDefaults
    private let session: URLSession
    public let library: MacLCWatchLibraryFile

    private weak var store: WatchStore?
    private weak var app: MacLCAppModel?
    private var addons: [ParsedAddon] = []
    private var rawMetaCache: [String: [String: Any]] = [:]
    private var collectionCache: [String: [WatchTitle]] = [:]
    private var didRefreshManifests = false
    private var playbackTask: Task<Void, Never>?
    private var servicesTask: Task<Void, Never>?
    private nonisolated(unsafe) var addonsObserver: (any NSObjectProtocol)?

    public convenience init() {
        self.init(defaults: .standard, session: .shared, libraryURL: MacLCWatchLibraryFile.defaultFileURL)
    }

    public init(defaults: UserDefaults, session: URLSession, libraryURL: URL) {
        self.defaults = defaults
        self.session = session
        self.library = MacLCWatchLibraryFile(fileURL: libraryURL)
        self.library.onChange = { [weak self] in
            self?.syncLibrary()
        }
        loadAddons()
    }

    deinit {
        if let addonsObserver {
            NotificationCenter.default.removeObserver(addonsObserver)
        }
        playbackTask?.cancel()
        servicesTask?.cancel()
    }

    // MARK: - Connection & Attachment

    public func connect(_ app: MacLCAppModel) {
        self.app = app
    }

    public func attach(_ store: WatchStore) {
        self.store = store
        if let addonsObserver {
            NotificationCenter.default.removeObserver(addonsObserver)
        }
        addonsObserver = NotificationCenter.default.addObserver(
            forName: MacLCPortableAddonsBackend.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadAddons()
            }
        }

        store.knownServices = MacLCWatchDiscoveryData.knownServices
        syncAddons()
        syncLibrary()

        if !didRefreshManifests {
            didRefreshManifests = true
            Task { [weak self] in
                await self?.refreshManifests()
            }
        }
    }

    private func reloadAddons() {
        loadAddons()
        collectionCache.removeAll()
        syncAddons()
    }

    private func syncAddons() {
        guard let store else { return }

        let primaryIndex = addons.firstIndex {
            $0.id != MacLCWatchDiscoveryData.servicesAddonID && !$0.titleCatalogs.isEmpty
        }

        var catalogs: [WatchCatalog] = []
        for (index, addon) in addons.enumerated() {
            let isService = addon.id == MacLCWatchDiscoveryData.servicesAddonID
            let isPrimary = (index == primaryIndex)
            for cat in addon.titleCatalogs {
                catalogs.append(WatchCatalog(
                    id: "\(addon.transportURL)|\(cat.type)|\(cat.id)",
                    catalogID: cat.id,
                    type: cat.type,
                    name: cat.name,
                    addonName: addon.name,
                    isPrimaryAddon: isPrimary,
                    isServiceCatalog: isService,
                    genres: cat.genres,
                    requiresGenre: cat.requiresGenre,
                    supportsSkip: cat.supportsSkip
                ))
            }
        }

        store.catalogs = catalogs
        store.hasStreamSource = addons.contains { $0.providesStreams }

        if let servicesAddon = addons.first(where: { $0.id == MacLCWatchDiscoveryData.servicesAddonID }) {
            let codes = Set(servicesAddon.titleCatalogs.map(\.id))
            store.activeServices = MacLCWatchDiscoveryData.knownServices.filter { codes.contains($0.code) }
            store.servicesCountry = MacLCWatchDiscoveryData.decodedServicesConfiguration(
                fromTransportURL: servicesAddon.transportURL
            )?.country ?? "US"
        } else {
            store.activeServices = []
            store.servicesCountry = "US"
        }
    }

    private func syncLibrary() {
        guard let store else { return }
        store.entries = library.allEntries()
        store.continueWatching = library.continueWatchingEntries
        store.favorites = library.favoriteEntries
        store.history = library.historyEntries
    }

    // MARK: - Browsing

    public func titles(in catalog: WatchCatalog, genre: String?, skip: Int) async throws -> [WatchTitle] {
        let transportURL = Self.transportURL(fromCatalog: catalog)
        let baseURL = addons.first(where: { $0.transportURL == transportURL })?.baseURLString
            ?? Self.baseURLString(for: transportURL)

        guard let url = Self.catalogURL(
            baseURL: baseURL,
            type: catalog.type,
            catalogID: catalog.catalogID,
            genres: catalog.genres,
            requiresGenre: catalog.requiresGenre,
            supportsSkip: catalog.supportsSkip,
            genre: genre,
            skip: skip
        ) else {
            throw WatchError(title: "Invalid catalog address", detail: "The add-on returned an unreadable address.")
        }

        let data = try await fetchData(from: url)
        let parsed = try Self.titlesWithRawMeta(fromCatalogData: data, addonTransportURL: transportURL, defaultType: catalog.type)
        for (title, raw) in parsed {
            rawMetaCache[Self.rawMetaKey(transportURL: transportURL, id: title.id)] = raw
        }
        return parsed.map(\.0)
    }

    public func search(_ query: String) async -> [WatchSearchSection] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        struct SearchTarget: Sendable {
            let index: Int
            let id: String
            let name: String
            let type: String
            let transportURL: String
            let url: URL
        }

        let extra = "search=" + Self.percentEncodeQueryComponent(trimmed)
        var targets: [SearchTarget] = []
        for addon in addons {
            for cat in addon.searchableCatalogs {
                guard let url = Self.resourceURL(
                    baseURL: addon.baseURLString,
                    resource: "catalog",
                    type: cat.type,
                    identifier: cat.id,
                    extra: extra
                ) else { continue }
                targets.append(SearchTarget(
                    index: targets.count,
                    id: "\(addon.transportURL)|\(cat.type)|\(cat.id)",
                    name: cat.name,
                    type: cat.type,
                    transportURL: addon.transportURL,
                    url: url
                ))
            }
        }

        guard !targets.isEmpty else { return [] }

        let session = self.session
        let targetsByIndex = targets
        let indexedResults = await withTaskGroup(of: (Int, Data)?.self) { group in
            for target in targetsByIndex {
                group.addTask {
                    guard let data = try? await Self.fetchRawData(from: target.url, using: session) else {
                        return nil
                    }
                    return (target.index, data)
                }
            }

            var collected: [(Int, WatchSearchSection)] = []
            for await item in group {
                guard let (idx, data) = item else { continue }
                let target = targetsByIndex[idx]
                guard let parsed = try? Self.titlesWithRawMeta(
                    fromCatalogData: data,
                    addonTransportURL: target.transportURL,
                    defaultType: target.type
                ), !parsed.isEmpty else {
                    continue
                }
                for (title, raw) in parsed {
                    rawMetaCache[Self.rawMetaKey(transportURL: target.transportURL, id: title.id)] = raw
                }
                let section = WatchSearchSection(
                    id: target.id,
                    name: target.name,
                    type: target.type,
                    titles: parsed.map(\.0)
                )
                collected.append((idx, section))
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return indexedResults
    }

    public func meta(for title: WatchTitle) async throws -> WatchMeta {
        let selectedAddon: ParsedAddon? = if !title.addonTransportURL.isEmpty,
           let direct = addons.first(where: { $0.transportURL == title.addonTransportURL }),
           direct.providesResource("meta", forType: title.type, identifier: title.id) {
            direct
        } else {
            addons.first { $0.providesResource("meta", forType: title.type, identifier: title.id) }
        }

        let baseURL: String
        if let selectedAddon {
            baseURL = selectedAddon.baseURLString
        } else if title.id.hasPrefix("tt") {
            baseURL = Self.cinemetaBaseURL
        } else {
            return WatchMeta(title: title)
        }

        guard let url = Self.resourceURL(
            baseURL: baseURL,
            resource: "meta",
            type: title.type,
            identifier: title.id,
            extra: nil
        ) else {
            return WatchMeta(title: title)
        }

        let data = try await fetchData(from: url)
        let result = try Self.meta(fromData: data, title: title)
        if !result.episodes.isEmpty {
            library.updateEpisodes(result.episodes, for: result.title)
        }
        return result
    }

    public func related(to title: WatchTitle) async -> [WatchTitle] {
        guard let firstGenre = title.genres.first, !firstGenre.isEmpty,
              let catalog = store?.topCatalog(for: title.type) else {
            return []
        }
        let fetched = (try? await titles(in: catalog, genre: firstGenre, skip: 0)) ?? []
        return Array(fetched.filter { $0.id != title.id }.prefix(20))
    }

    // MARK: - Playing

    public func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup> {
        let videoID = episode?.id ?? title.id
        let targets: [(addonName: String, url: URL?)] = addons
            .filter { $0.providesResource("stream", forType: title.type, identifier: videoID) }
            .map { addon in
                let url = Self.resourceURL(
                    baseURL: addon.baseURLString,
                    resource: "stream",
                    type: title.type,
                    identifier: videoID,
                    extra: nil
                )
                return (addon.name, url)
            }
        let session = self.session
        let canPlayTorrents = Self.canPlayTorrents

        return AsyncStream { continuation in
            guard !targets.isEmpty else {
                continuation.finish()
                return
            }

            let task = Task { @MainActor in
                await withTaskGroup(of: (String, URL?, Result<Data, any Error>).self) { group in
                    for target in targets {
                        group.addTask {
                            guard let url = target.url else {
                                return (target.addonName, nil, .failure(URLError(.badURL)))
                            }
                            do {
                                let data = try await Self.fetchRawData(from: url, using: session)
                                return (target.addonName, url, .success(data))
                            } catch {
                                return (target.addonName, url, .failure(error))
                            }
                        }
                    }

                    for await (addonName, url, result) in group {
                        if Task.isCancelled { break }
                        let groupResult: WatchStreamGroup
                        switch result {
                        case .success(let data):
                            if url == nil {
                                groupResult = WatchStreamGroup(addonName: addonName, streams: [], error: "Invalid stream address")
                            } else {
                                do {
                                    let parsed = try Self.streams(
                                        fromData: data,
                                        addonName: addonName,
                                        canPlayTorrents: canPlayTorrents
                                    )
                                    groupResult = WatchStreamGroup(addonName: addonName, streams: parsed, error: nil)
                                } catch {
                                    let watchErr = Self.watchError(for: error, url: url)
                                    groupResult = WatchStreamGroup(addonName: addonName, streams: [], error: watchErr.title)
                                }
                            }
                        case .failure(let error):
                            if url == nil {
                                groupResult = WatchStreamGroup(addonName: addonName, streams: [], error: "Invalid stream address")
                            } else {
                                let watchErr = Self.watchError(for: error, url: url)
                                groupResult = WatchStreamGroup(addonName: addonName, streams: [], error: watchErr.title)
                            }
                        }
                        continuation.yield(groupResult)
                    }
                }
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double?) {
        let resolution = stream.facts.resolution
        let label: String = if let resolution, !resolution.isEmpty, resolution != "Unknown" {
            stream.addonName.isEmpty ? resolution : "\(resolution) · \(stream.addonName)"
        } else {
            stream.addonName
        }
        startPlayback(
            mrl: stream.mrl,
            streamLabel: label.isEmpty ? nil : label,
            title: title,
            episode: episode,
            resumeAt: resumeAt
        )
    }

    public func resume(_ entry: WatchEntry) -> Bool {
        if entry.resume?.kind == .nextUp {
            return false
        }
        guard let progress = entry.resume?.progress ?? entry.progress.first,
              let info = library.streamInfo(forTitle: entry.id, videoID: progress.videoID),
              !info.mrl.isEmpty else {
            return false
        }
        if info.mrl.lowercased().hasPrefix("magnet:") && !Self.canPlayTorrents {
            return false
        }

        let episode: WatchEpisode? = (entry.title.isSeries || progress.videoID != entry.id)
            ? WatchEpisode(id: progress.videoID, season: progress.season, episode: progress.episode, name: progress.episodeName)
            : nil
        let resumeAt: Double? = library.canResume(progress) ? progress.position : nil

        startPlayback(
            mrl: info.mrl,
            streamLabel: info.label,
            title: entry.title,
            episode: episode,
            resumeAt: resumeAt
        )
        return true
    }

    public func playTrailer(youTubeID: String, title: WatchTitle) {
        guard !youTubeID.isEmpty else { return }
        app?.youtube.play(YouTubeVideo(id: youTubeID, title: "\(title.name) Trailer"))
    }

    private func startPlayback(
        mrl: String,
        streamLabel: String?,
        title: WatchTitle,
        episode: WatchEpisode?,
        resumeAt: Double?
    ) {
        guard let app, let url = URL(string: mrl) else { return }
        playbackTask?.cancel()

        let videoID = episode?.id ?? title.id
        let itemID = "watch:\(videoID)"
        let itemTitle: String = if let episode, episode.season > 0 || episode.episode > 0 {
            if let epName = episode.name, !epName.isEmpty {
                "\(title.name) · \(episode.shortLabel) · \(epName)"
            } else {
                "\(title.name) · \(episode.shortLabel)"
            }
        } else if let episode, let epName = episode.name, !epName.isEmpty {
            "\(title.name) · \(epName)"
        } else {
            title.name
        }

        let item = MediaItem(
            id: itemID,
            title: itemTitle,
            subtitle: title.isSeries ? title.name : "Movie",
            url: url,
            kind: .video,
            artworkURL: title.backgroundURL ?? title.posterURL
        )

        let rawMeta = rawMetaCache[Self.rawMetaKey(transportURL: title.addonTransportURL, id: title.id)]
        app.play([item])

        let startPos = (resumeAt ?? 0) > 0 ? resumeAt! : 0
        playbackTask = Task { [weak self, weak app] in
            guard let self, let app else { return }
            var hasSeeked = startPos <= 0
            var armed = false
            let armThreshold = startPos > 0
                ? max(0.0, startPos - Self.seekWindow)
                : MacLCWatchLibraryFile.minimumPosition
            var firstTime: TimeInterval?
            var lastSampleWall: Date?
            var lastSampleWasPlaying = false
            var lastTime: TimeInterval = 0
            var lastDuration: TimeInterval = 0
            var lastSavedTime: TimeInterval = -1000.0
            var seekTime: TimeInterval = 0
            var afterSeek = false

            while !Task.isCancelled && app.queue.current?.id == itemID {
                let state = app.player.state
                let duration = app.player.length.seconds
                var time = app.player.time.seconds
                if duration > 0 && time <= 0 && app.player.position > 0 {
                    time = app.player.position * duration
                }

                if !hasSeeked, startPos > 0, duration > 0, state == .playing || state == .paused {
                    app.player.seek(to: min(max(startPos / duration, 0), 1))
                    hasSeeked = true
                    time = startPos
                    lastSampleWall = Date.now
                    lastSampleWasPlaying = (state == .playing)
                    lastTime = time
                    lastDuration = duration
                }

                if state == .playing || state == .paused, duration > 0 {
                    if firstTime == nil {
                        firstTime = time
                    }
                    let now = Date.now
                    if let prevWall = lastSampleWall {
                        let elapsed = lastSampleWasPlaying
                            ? now.timeIntervalSince(prevWall) * max(app.player.rate, 0.0)
                            : 0.0
                        if abs(time - (lastTime + elapsed)) > Self.seekDeviation {
                            seekTime = time
                            afterSeek = true
                        }
                    }
                    if afterSeek && time - seekTime >= Self.seekSettle {
                        afterSeek = false
                    }
                    lastSampleWall = now
                    lastSampleWasPlaying = (state == .playing)
                    lastTime = time
                    lastDuration = duration

                    if !armed && (lastTime >= armThreshold || (startPos > 0 && (lastTime - (firstTime ?? lastTime)) >= Self.seekGrace)) {
                        armed = true
                    }

                    if armed && abs(lastTime - lastSavedTime) >= Self.saveInterval {
                        lastSavedTime = lastTime
                        let pos = min(lastTime, lastDuration)
                        if !(afterSeek && pos >= MacLCWatchLibraryFile.watchedFraction * lastDuration) {
                            self.library.recordPosition(
                                pos,
                                duration: lastDuration,
                                for: title,
                                episode: episode,
                                streamMRL: mrl,
                                streamLabel: streamLabel,
                                rawMeta: rawMeta
                            )
                        }
                    }
                } else if state == .stopped {
                    break
                }

                try? await Task.sleep(for: hasSeeked ? .seconds(1) : .milliseconds(250))
            }

            if armed && lastDuration > 0 && lastTime != lastSavedTime {
                let pos = min(lastTime, lastDuration)
                if !(afterSeek && pos >= MacLCWatchLibraryFile.watchedFraction * lastDuration) {
                    self.library.recordPosition(
                        pos,
                        duration: lastDuration,
                        for: title,
                        episode: episode,
                        streamMRL: mrl,
                        streamLabel: streamLabel,
                        rawMeta: rawMeta
                    )
                }
            }
            self.library.flush()
        }
    }

    // MARK: - Library

    public func setFavorite(_ title: WatchTitle, _ favorite: Bool) {
        let rawMeta = rawMetaCache[Self.rawMetaKey(transportURL: title.addonTransportURL, id: title.id)]
        library.setFavorite(favorite, for: title, rawMeta: rawMeta)
        library.flush()
    }

    public func markWatched(_ title: WatchTitle, episodes: [WatchEpisode], _ watched: Bool) {
        let rawMeta = rawMetaCache[Self.rawMetaKey(transportURL: title.addonTransportURL, id: title.id)]
        if episodes.isEmpty && title.isSeries && watched && library.storedEpisodes(forTitle: title.id).isEmpty {
            Task { [weak self] in
                guard let self else { return }
                let meta = try? await self.meta(for: title)
                let resolvedEpisodes = meta?.episodes ?? []
                self.library.markWatched(true, for: meta?.title ?? title, episodes: resolvedEpisodes, rawMeta: rawMeta)
                self.library.flush()
            }
            return
        }
        library.markWatched(watched, for: title, episodes: episodes, rawMeta: rawMeta)
        library.flush()
    }

    public func removeFromHistory(_ title: WatchTitle) {
        library.removeFromHistory(title.id)
        library.flush()
    }

    public func clearHistory() {
        library.clearHistory()
        library.flush()
    }

    // MARK: - Discovery

    public func edit(for type: WatchMediaType?, date: Date) -> [WatchCollection] {
        MacLCWatchDiscoveryData.edit(for: type, date: date, count: 3)
    }

    public func nextEditDate(after date: Date) -> Date {
        MacLCWatchDiscoveryData.nextEditDate(after: date)
    }

    public func titles(in collection: WatchCollection) async -> [WatchTitle] {
        if let cached = collectionCache[collection.id] {
            return cached
        }
        let entries = MacLCWatchDiscoveryData.entries(forCollectionID: collection.id)
        guard !entries.isEmpty else { return [] }

        let searchEndpoints = cinemetaSearchCatalogs()
        let session = self.session
        let requestsPerEntry: [[SearchRequest]] = entries.map { entry in
            let extra = "search=" + Self.percentEncodeQueryComponent(entry.title)
            let matching = searchEndpoints.filter { $0.type == entry.type }
            let endpoints = matching.isEmpty ? searchEndpoints : matching
            return endpoints.compactMap { ep in
                guard let url = Self.resourceURL(
                    baseURL: ep.baseURL,
                    resource: "catalog",
                    type: ep.type,
                    identifier: ep.catalogID,
                    extra: extra
                ) else { return nil }
                return SearchRequest(transportURL: ep.transportURL, type: ep.type, url: url)
            }
        }

        var results = Array<WatchTitle?>(repeating: nil, count: entries.count)
        var nextIndex = 0

        await withTaskGroup(of: (Int, [(String, String, Data)]).self) { group in
            func enqueueNext() {
                guard nextIndex < entries.count else { return }
                let idx = nextIndex
                let reqs = requestsPerEntry[idx]
                nextIndex += 1
                group.addTask {
                    var responses: [(String, String, Data)] = []
                    for req in reqs {
                        if let data = try? await Self.fetchRawData(from: req.url, using: session) {
                            responses.append((req.transportURL, req.type, data))
                        }
                    }
                    return (idx, responses)
                }
            }

            for _ in 0..<min(4, entries.count) {
                enqueueNext()
            }

            for await (idx, responses) in group {
                if Task.isCancelled { break }
                let entry = entries[idx]
                var candidates: [(WatchTitle, [String: Any])] = []
                for (transportURL, type, data) in responses {
                    if let parsed = try? Self.titlesWithRawMeta(
                        fromCatalogData: data,
                        addonTransportURL: transportURL,
                        defaultType: type
                    ) {
                        candidates.append(contentsOf: parsed)
                    }
                }
                if let matched = MacLCWatchDiscoveryData.matchEntry(entry, in: candidates.map(\.0)) {
                    results[idx] = matched
                    if let raw = candidates.first(where: { $0.0.id == matched.id && $0.0.type == matched.type })?.1 {
                        rawMetaCache[Self.rawMetaKey(transportURL: matched.addonTransportURL, id: matched.id)] = raw
                    }
                }
                enqueueNext()
            }
        }

        let matchedTitles = results.compactMap { $0 }
        if !matchedTitles.isEmpty {
            collectionCache[collection.id] = matchedTitles
        }
        return matchedTitles
    }

    public func genres(for type: WatchMediaType?) -> [String] {
        MacLCWatchDiscoveryData.genres(for: type, in: store?.catalogs ?? [])
    }

    public func symbolName(forGenre genre: String) -> String {
        MacLCWatchDiscoveryData.symbolName(forGenre: genre)
    }

    public func catalog(for service: WatchService, type: WatchMediaType) -> WatchCatalog? {
        store?.catalogs.first {
            $0.isServiceCatalog && $0.catalogID == service.code && $0.type == type
        }
    }

    public func setServices(_ codes: [String], country: String) {
        servicesTask?.cancel()

        if codes.isEmpty {
            removeServicesAddon()
            return
        }

        let address = MacLCWatchDiscoveryData.servicesAddonAddress(forCodes: codes, country: country)
        guard let url = Self.urlWithPipeSupport(address) else { return }

        servicesTask = Task { [weak self] in
            guard let self else { return }
            guard let data = try? await Self.fetchRawData(from: url, using: self.session),
                  !Task.isCancelled,
                  let parsed = Self.parseAddon(transportURL: address, manifestData: data),
                  parsed.id == MacLCWatchDiscoveryData.servicesAddonID else {
                return
            }
            self.installOrReplaceServicesAddon(transportURL: address, manifestData: data)
        }
    }

    // MARK: - Pure Static Helpers (Parsing & URL Building)

    public static func catalogURL(
        baseURL: String,
        type: String,
        catalogID: String,
        genres: [String],
        requiresGenre: Bool,
        supportsSkip: Bool,
        genre: String?,
        skip: Int
    ) -> URL? {
        let extra = extraForTitleCatalog(
            genres: genres,
            requiresGenre: requiresGenre,
            supportsSkip: supportsSkip,
            genre: genre,
            skip: skip
        )
        return resourceURL(baseURL: baseURL, resource: "catalog", type: type, identifier: catalogID, extra: extra)
    }

    public static func extraForTitleCatalog(
        genres: [String],
        requiresGenre: Bool,
        supportsSkip: Bool,
        genre: String?,
        skip: Int
    ) -> String? {
        let effectiveGenre: String? = if let genre, !genre.isEmpty {
            genre
        } else if requiresGenre {
            genres.first
        } else {
            nil
        }

        var parts: [String] = []
        if let effectiveGenre, !effectiveGenre.isEmpty {
            parts.append("genre=\(percentEncodeQueryComponent(effectiveGenre))")
        }
        if skip > 0 && supportsSkip {
            parts.append("skip=\(skip)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "&")
    }

    public static func resourceURL(
        baseURL: String,
        resource: String,
        type: String,
        identifier: String,
        extra: String?
    ) -> URL? {
        var base = baseURL
        while base.hasSuffix("/") {
            base.removeLast()
        }
        let encType = percentEncodePathSegment(type)
        let encID = percentEncodePathSegment(identifier)
        let urlString: String
        if let extra, !extra.isEmpty {
            urlString = "\(base)/\(resource)/\(encType)/\(encID)/\(extra).json"
        } else {
            urlString = "\(base)/\(resource)/\(encType)/\(encID).json"
        }
        return urlWithPipeSupport(urlString)
    }

    public static func titles(
        fromCatalogData data: Data,
        addonTransportURL: String,
        defaultType: String = ""
    ) throws -> [WatchTitle] {
        try titlesWithRawMeta(fromCatalogData: data, addonTransportURL: addonTransportURL, defaultType: defaultType).map(\.0)
    }

    private static func titlesWithRawMeta(
        fromCatalogData data: Data,
        addonTransportURL: String,
        defaultType: String
    ) throws -> [(WatchTitle, [String: Any])] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metas = root["metas"] as? [Any] else {
            throw WatchError(title: "Not a valid response", detail: "The catalog did not return valid JSON.")
        }

        var results: [(WatchTitle, [String: Any])] = []
        for raw in metas {
            guard var dict = raw as? [String: Any] else { continue }
            if (dict["type"] as? String)?.isEmpty != false && !defaultType.isEmpty {
                dict["type"] = defaultType
            }
            guard let title = MacLCWatchLibraryFile.title(fromRawMeta: dict, addonTransportURL: addonTransportURL) else {
                continue
            }
            results.append((title, dict))
        }
        return results
    }

    public static func meta(fromData data: Data, title: WatchTitle) throws -> WatchMeta {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metaDict = root["meta"] as? [String: Any] else {
            throw WatchError(title: "Not a valid response", detail: "The server did not return valid title details.")
        }

        var episodes: [WatchEpisode] = []
        if let videos = metaDict["videos"] as? [Any] {
            for raw in videos {
                guard let vDict = raw as? [String: Any],
                      let vidID = vDict["id"] as? String, !vidID.isEmpty else {
                    continue
                }
                let season = parseInt(vDict["season"]) ?? 0
                let episode = parseInt(vDict["episode"]) ?? parseInt(vDict["number"]) ?? 0
                let name = nonEmptyString(vDict["name"]) ?? nonEmptyString(vDict["title"])
                let released = nonEmptyString(vDict["released"]).flatMap { parseDate($0) }
                let thumbnailURL = parseHTTPOrAnyURL(vDict["thumbnail"])
                let overview = nonEmptyString(vDict["overview"]) ?? nonEmptyString(vDict["description"])
                episodes.append(WatchEpisode(
                    id: vidID,
                    season: season,
                    episode: episode,
                    name: name,
                    released: released,
                    thumbnailURL: thumbnailURL,
                    overview: overview
                ))
            }
            episodes.sort {
                if $0.season != $1.season { return $0.season < $1.season }
                return $0.episode < $1.episode
            }
        }

        var mergedTitle = title
        if let parsedTitle = MacLCWatchLibraryFile.title(
            fromRawMeta: metaDict.merging(["id": title.id, "type": title.type]) { old, _ in old },
            addonTransportURL: title.addonTransportURL
        ) {
            if !parsedTitle.name.isEmpty { mergedTitle.name = parsedTitle.name }
            if let rel = parsedTitle.releaseInfo { mergedTitle.releaseInfo = rel }
            if let poster = parsedTitle.posterURL { mergedTitle.posterURL = poster }
            if let bg = parsedTitle.backgroundURL { mergedTitle.backgroundURL = bg }
            if let logo = parsedTitle.logoURL { mergedTitle.logoURL = logo }
            if let summary = parsedTitle.summary { mergedTitle.summary = summary }
            if !parsedTitle.genres.isEmpty { mergedTitle.genres = parsedTitle.genres }
            if let rating = parsedTitle.imdbRating { mergedTitle.imdbRating = rating }
            if let runtime = parsedTitle.runtime { mergedTitle.runtime = runtime }
        }

        let trailerIDs = parseTrailers(metaDict)
        let released = nonEmptyString(metaDict["released"]).flatMap { parseDate($0) }

        return WatchMeta(
            title: mergedTitle,
            episodes: episodes,
            cast: parseCast(metaDict),
            directors: parseDirectors(metaDict),
            writers: parseWriters(metaDict),
            trailerYouTubeID: trailerIDs.first,
            trailerYouTubeIDs: trailerIDs,
            country: parseCountry(metaDict),
            awards: nonEmptyTrimmedString(metaDict["awards"]),
            released: released
        )
    }

    public static func streams(
        fromData data: Data,
        addonName: String,
        canPlayTorrents: Bool = MacLCPortableWatchBackend.canPlayTorrents
    ) throws -> [WatchStream] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawStreams = root["streams"] as? [Any] else {
            throw WatchError(title: "Not a valid response", detail: "The stream add-on did not return valid JSON.")
        }

        var results: [WatchStream] = []
        for (index, raw) in rawStreams.enumerated() {
            guard let dict = raw as? [String: Any] else { continue }

            let rawName = dict["name"] as? String
            let nameLines = cleanLines(rawName)
            let label = nameLines.first ?? addonName

            let textStr = nonEmptyString(dict["title"]) ?? nonEmptyString(dict["description"])
            let textLines = cleanLines(textStr)

            let hints = dict["behaviorHints"] as? [String: Any]
            let filename = nonEmptyString(hints?["filename"])

            let headline = textLines.first ?? filename ?? label
            let details: String? = textLines.count > 1
                ? textLines.dropFirst().joined(separator: " · ")
                : nil

            var trackers: [String] = []
            var seenTrackers: Set<String> = []
            if let sources = dict["sources"] as? [Any] {
                for s in sources {
                    guard let src = s as? String, src.hasPrefix("tracker:") else { continue }
                    let tr = String(src.dropFirst("tracker:".count))
                    if !tr.isEmpty && seenTrackers.insert(tr).inserted {
                        trackers.append(tr)
                        if trackers.count == 20 { break }
                    }
                }
            }

            var isTorrent = false
            var isPlayable = true
            var mrl: String?

            if let urlStr = nonEmptyString(dict["url"]),
               !urlStr.lowercased().hasPrefix("javascript:") {
                mrl = urlStr
            }

            if mrl == nil, let infoHash = nonEmptyString(dict["infoHash"]) {
                isTorrent = true
                isPlayable = canPlayTorrents
                var magnet = "magnet:?xt=urn:btih:\(infoHash)&dn=\(percentEncodeQueryComponent(headline))"
                let effectiveTrackers = trackers.isEmpty ? defaultTrackers : trackers
                for tr in effectiveTrackers {
                    magnet += "&tr=\(percentEncodeQueryComponent(tr))"
                }
                if let filename, !filename.isEmpty {
                    magnet += "#!/\(escapeMRLFragment(filename))"
                }
                mrl = magnet
            }

            if mrl == nil, let ytID = nonEmptyString(dict["ytId"]) {
                isPlayable = false
                mrl = "https://www.youtube.com/watch?v=\(ytID)"
            }

            guard let resolvedMRL = mrl else { continue }

            let facts = MacLCWatchStreamFactsParser.facts(
                name: rawName,
                description: textStr,
                filename: filename
            )

            results.append(WatchStream(
                id: "\(addonName)|\(index)|\(resolvedMRL)",
                addonName: addonName,
                headline: headline,
                details: details,
                filename: filename,
                isTorrent: isTorrent,
                isPlayable: isPlayable,
                facts: facts,
                mrl: resolvedMRL
            ))
        }
        return results
    }

    public static func watchError(for error: any Error, url: URL?) -> WatchError {
        if let watchError = error as? WatchError {
            return watchError
        }
        if let httpError = error as? HTTPStatusError {
            return WatchError(
                title: "The add-on answered with an error (HTTP \(httpError.statusCode))",
                detail: "Try again in a moment."
            )
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return WatchError(
                    title: "You're offline",
                    detail: "Check your internet connection and try again."
                )
            case .timedOut:
                return WatchError(
                    title: "The server took too long to respond",
                    detail: "Check your internet connection and try again."
                )
            default:
                let host = urlError.failingURL?.host() ?? url?.host() ?? "the server"
                return WatchError(
                    title: "Couldn't reach \(host)",
                    detail: "Check the address, or your internet connection."
                )
            }
        }
        let host = url?.host() ?? "the server"
        return WatchError(title: "Couldn't reach \(host)", detail: error.localizedDescription)
    }

    // MARK: - Private Networking

    private nonisolated struct HTTPStatusError: Error, Sendable {
        let statusCode: Int
    }

    private func fetchData(from url: URL) async throws -> Data {
        do {
            return try await Self.fetchRawData(from: url, using: session)
        } catch {
            throw Self.watchError(for: error, url: url)
        }
    }

    private nonisolated static func fetchRawData(from url: URL, using session: URLSession) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw HTTPStatusError(statusCode: http.statusCode)
        }
        return data
    }

    private func refreshManifests() async {
        let current = addons
        guard !current.isEmpty else { return }
        let session = self.session

        let updates = await withTaskGroup(of: (String, String, Data)?.self) { group in
            for addon in current {
                guard let url = Self.urlWithPipeSupport(addon.transportURL) else { continue }
                group.addTask {
                    guard let data = try? await Self.fetchRawData(from: url, using: session) else { return nil }
                    return (addon.id, addon.transportURL, data)
                }
            }

            var changed: [String: Data] = [:]
            for await item in group {
                guard let (id, transportURL, data) = item,
                      let parsed = Self.parseAddon(transportURL: transportURL, manifestData: data),
                      parsed.id == id,
                      let old = current.first(where: { $0.id == id && $0.transportURL == transportURL }),
                      old.manifestData != data else {
                    continue
                }
                changed["\(id)|\(transportURL)"] = data
            }
            return changed
        }

        guard !updates.isEmpty else { return }
        var stored = loadStoredDictionaries()
        var didModify = false
        for i in stored.indices {
            guard let transport = stored[i]["transportUrl"] as? String,
                  let manifest = stored[i]["manifest"] as? Data,
                  let parsed = Self.parseAddon(transportURL: transport, manifestData: manifest),
                  let fresh = updates["\(parsed.id)|\(transport)"] else {
                continue
            }
            stored[i]["manifest"] = fresh
            didModify = true
        }
        if didModify {
            defaults.set(stored, forKey: MacLCPortableAddonsBackend.defaultsKey)
            reloadAddons()
            NotificationCenter.default.post(name: MacLCPortableAddonsBackend.didChangeNotification, object: self)
        }
    }

    // MARK: - Private Services & Defaults Storage

    private func loadStoredDictionaries() -> [[String: Any]] {
        if let stored = defaults.array(forKey: MacLCPortableAddonsBackend.defaultsKey) as? [[String: Any]] {
            return stored
        }
        return [
            [
                "transportUrl": MacLCPortableAddonsBackend.cinemetaTransportURL,
                "manifest": Data(MacLCPortableAddonsBackend.cinemetaManifestJSON.utf8),
            ],
            [
                "transportUrl": MacLCPortableAddonsBackend.torrentioTransportURL,
                "manifest": Data(MacLCPortableAddonsBackend.torrentioManifestJSON.utf8),
            ],
        ]
    }

    private func removeServicesAddon() {
        var stored = loadStoredDictionaries()
        let before = stored.count
        stored.removeAll { dict in
            guard let transport = dict["transportUrl"] as? String,
                  let manifest = dict["manifest"] as? Data,
                  let parsed = Self.parseAddon(transportURL: transport, manifestData: manifest) else {
                return false
            }
            return parsed.id == MacLCWatchDiscoveryData.servicesAddonID
        }
        guard stored.count != before else { return }
        defaults.set(stored, forKey: MacLCPortableAddonsBackend.defaultsKey)
        reloadAddons()
        NotificationCenter.default.post(name: MacLCPortableAddonsBackend.didChangeNotification, object: self)
    }

    private func installOrReplaceServicesAddon(transportURL: String, manifestData: Data) {
        var stored = loadStoredDictionaries()
        let entry: [String: Any] = ["transportUrl": transportURL, "manifest": manifestData]
        if let existingIdx = stored.firstIndex(where: { dict in
            guard let t = dict["transportUrl"] as? String,
                  let m = dict["manifest"] as? Data,
                  let parsed = Self.parseAddon(transportURL: t, manifestData: m) else {
                return false
            }
            return parsed.id == MacLCWatchDiscoveryData.servicesAddonID
        }) {
            stored[existingIdx] = entry
        } else {
            stored.append(entry)
        }
        defaults.set(stored, forKey: MacLCPortableAddonsBackend.defaultsKey)
        reloadAddons()
        NotificationCenter.default.post(name: MacLCPortableAddonsBackend.didChangeNotification, object: self)
    }

    private func loadAddons() {
        guard let stored = defaults.array(forKey: MacLCPortableAddonsBackend.defaultsKey) else {
            addons = Self.defaultAddons()
            return
        }

        var parsed: [ParsedAddon] = []
        for item in stored {
            guard let dict = item as? [String: Any],
                  let transport = dict["transportUrl"] as? String,
                  let manifest = dict["manifest"] as? Data,
                  let addon = Self.parseAddon(transportURL: transport, manifestData: manifest) else {
                continue
            }
            parsed.append(addon)
        }

        if !parsed.contains(where: { $0.id == MacLCPortableAddonsBackend.cinemetaID }),
           let cinemeta = Self.parseAddon(
            transportURL: MacLCPortableAddonsBackend.cinemetaTransportURL,
            manifestData: Data(MacLCPortableAddonsBackend.cinemetaManifestJSON.utf8)
           ) {
            parsed.insert(cinemeta, at: 0)
        }
        addons = parsed
    }

    private static func defaultAddons() -> [ParsedAddon] {
        [
            parseAddon(
                transportURL: MacLCPortableAddonsBackend.cinemetaTransportURL,
                manifestData: Data(MacLCPortableAddonsBackend.cinemetaManifestJSON.utf8)
            ),
            parseAddon(
                transportURL: MacLCPortableAddonsBackend.torrentioTransportURL,
                manifestData: Data(MacLCPortableAddonsBackend.torrentioManifestJSON.utf8)
            ),
        ].compactMap { $0 }
    }

    // MARK: - Edit Resolution

    private struct SearchEndpoint: Sendable {
        let transportURL: String
        let baseURL: String
        let type: String
        let catalogID: String
    }

    private struct SearchRequest: Sendable {
        let transportURL: String
        let type: String
        let url: URL
    }

    private func cinemetaSearchCatalogs() -> [SearchEndpoint] {
        if let cinemeta = addons.first(where: { $0.id == MacLCPortableAddonsBackend.cinemetaID }) {
            let endpoints = cinemeta.searchableCatalogs.map {
                SearchEndpoint(transportURL: cinemeta.transportURL, baseURL: cinemeta.baseURLString, type: $0.type, catalogID: $0.id)
            }
            if !endpoints.isEmpty { return endpoints }
        }
        return [
            SearchEndpoint(
                transportURL: MacLCPortableAddonsBackend.cinemetaTransportURL,
                baseURL: Self.cinemetaBaseURL,
                type: "movie",
                catalogID: "top"
            ),
            SearchEndpoint(
                transportURL: MacLCPortableAddonsBackend.cinemetaTransportURL,
                baseURL: Self.cinemetaBaseURL,
                type: "series",
                catalogID: "top"
            ),
        ]
    }

    // MARK: - Manifest & Helpers

    private struct ResourceRule {
        let name: String
        let types: [String]
        let idPrefixes: [String]
        let hasExplicitIDPrefixes: Bool
    }

    private struct CatalogDefinition {
        let id: String
        let type: String
        let name: String
        let genres: [String]
        let requiresGenre: Bool
        let supportsSkip: Bool
        let supportsSearch: Bool
    }

    private struct ParsedAddon {
        let id: String
        let name: String
        let transportURL: String
        let baseURLString: String
        let types: [String]
        let resources: [ResourceRule]
        let titleCatalogs: [CatalogDefinition]
        let searchableCatalogs: [CatalogDefinition]
        let manifestData: Data

        var providesStreams: Bool {
            resources.contains { $0.name == "stream" }
        }

        func providesResource(_ resource: String, forType type: String, identifier: String?) -> Bool {
            guard !resource.isEmpty, !type.isEmpty else { return false }
            for rule in resources where rule.name == resource {
                if !rule.types.isEmpty && !rule.types.contains(type) {
                    continue
                }
                if let identifier, rule.hasExplicitIDPrefixes, !rule.idPrefixes.isEmpty {
                    if !rule.idPrefixes.contains(where: { identifier.hasPrefix($0) }) {
                        continue
                    }
                }
                return true
            }
            return false
        }
    }

    private static func parseAddon(transportURL: String, manifestData: Data) -> ParsedAddon? {
        guard let dict = try? JSONSerialization.jsonObject(with: manifestData, options: .fragmentsAllowed) as? [String: Any],
              let id = dict["id"] as? String, !id.isEmpty,
              let name = dict["name"] as? String, !name.isEmpty,
              let version = dict["version"] as? String, !version.isEmpty,
              let rawResources = dict["resources"] as? [Any], !rawResources.isEmpty else {
            return nil
        }

        let types = (dict["types"] as? [Any])?.compactMap { $0 as? String } ?? []
        let manifestPrefixes = (dict["idPrefixes"] as? [Any])?.compactMap { $0 as? String } ?? []
        let manifestGenres = (dict["genres"] as? [Any])?.compactMap { $0 as? String }.filter { !$0.isEmpty } ?? []

        var rules: [ResourceRule] = []
        for entry in rawResources {
            if let str = entry as? String, !str.isEmpty {
                rules.append(ResourceRule(
                    name: str,
                    types: types,
                    idPrefixes: manifestPrefixes,
                    hasExplicitIDPrefixes: !manifestPrefixes.isEmpty
                ))
            } else if let obj = entry as? [String: Any],
                      let resName = obj["name"] as? String, !resName.isEmpty {
                let resTypes = (obj["types"] as? [Any])?.compactMap { $0 as? String } ?? types
                let explicitPrefixes = obj["idPrefixes"] as? [Any]
                let resPrefixes = explicitPrefixes?.compactMap { $0 as? String } ?? manifestPrefixes
                let hasExplicit = explicitPrefixes != nil || !manifestPrefixes.isEmpty
                rules.append(ResourceRule(
                    name: resName,
                    types: resTypes,
                    idPrefixes: resPrefixes,
                    hasExplicitIDPrefixes: hasExplicit
                ))
            } else {
                return nil
            }
        }

        let rawCatalogs = (dict["catalogs"] as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
        var titleCatalogs: [CatalogDefinition] = []
        var searchableCatalogs: [CatalogDefinition] = []

        for catDict in rawCatalogs {
            guard let catType = catDict["type"] as? String, !catType.isEmpty,
                  let catID = catDict["id"] as? String, !catID.isEmpty else {
                continue
            }
            let catName = nonEmptyString(catDict["name"]) ?? catID

            var requiresExtraOtherThanGenre = false
            var requiresGenre = false
            if let extraReq = catDict["extraRequired"] as? [Any] {
                for req in extraReq {
                    guard let reqStr = req as? String else { continue }
                    if reqStr == "genre" {
                        requiresGenre = true
                    } else {
                        requiresExtraOtherThanGenre = true
                    }
                }
            }

            var supportsSkip = false
            var supportsSearch = false
            var genreOptions: [String] = []

            if let extraArr = catDict["extra"] as? [Any] {
                for extraItem in extraArr {
                    if let extraName = extraItem as? String {
                        if extraName == "skip" { supportsSkip = true }
                        if extraName == "search" { supportsSearch = true }
                    } else if let eDict = extraItem as? [String: Any],
                              let extraName = eDict["name"] as? String {
                        let isRequired = (eDict["isRequired"] as? Bool) ?? false
                        if extraName == "genre" {
                            if isRequired { requiresGenre = true }
                            if let opts = eDict["options"] as? [Any] {
                                genreOptions.append(contentsOf: opts.compactMap { $0 as? String }.filter { !$0.isEmpty })
                            }
                        } else {
                            if isRequired { requiresExtraOtherThanGenre = true }
                            if extraName == "skip" { supportsSkip = true }
                            if extraName == "search" { supportsSearch = true }
                        }
                    }
                }
            }

            if let extraSupp = catDict["extraSupported"] as? [Any] {
                for s in extraSupp {
                    guard let sStr = s as? String else { continue }
                    if sStr == "skip" { supportsSkip = true }
                    if sStr == "search" { supportsSearch = true }
                }
            }

            if supportsSearch {
                searchableCatalogs.append(CatalogDefinition(
                    id: catID,
                    type: catType,
                    name: catName,
                    genres: [],
                    requiresGenre: false,
                    supportsSkip: false,
                    supportsSearch: true
                ))
            }

            guard !requiresExtraOtherThanGenre else { continue }

            if genreOptions.isEmpty, let catGenres = catDict["genres"] as? [Any] {
                genreOptions.append(contentsOf: catGenres.compactMap { $0 as? String }.filter { !$0.isEmpty })
            }
            if genreOptions.isEmpty {
                genreOptions = manifestGenres
            }
            if requiresGenre && genreOptions.isEmpty {
                continue
            }

            titleCatalogs.append(CatalogDefinition(
                id: catID,
                type: catType,
                name: catName,
                genres: genreOptions,
                requiresGenre: requiresGenre,
                supportsSkip: supportsSkip,
                supportsSearch: supportsSearch
            ))
        }

        return ParsedAddon(
            id: id,
            name: name,
            transportURL: transportURL,
            baseURLString: baseURLString(for: transportURL),
            types: types,
            resources: rules,
            titleCatalogs: titleCatalogs,
            searchableCatalogs: searchableCatalogs,
            manifestData: manifestData
        )
    }

    private static func transportURL(fromCatalog catalog: WatchCatalog) -> String {
        let suffix = "|\(catalog.type)|\(catalog.catalogID)"
        if catalog.id.hasSuffix(suffix) {
            return String(catalog.id.dropLast(suffix.count))
        }
        return String(catalog.id.split(separator: "|", maxSplits: 1).first ?? "")
    }

    private func targetTransportURL(for catalogID: String) -> String {
        for addon in addons where catalogID.hasPrefix("\(addon.transportURL)|") {
            return addon.transportURL
        }
        return ""
    }

    private static func rawMetaKey(transportURL: String, id: String) -> String {
        "\(transportURL)|\(id)"
    }

    nonisolated private static func baseURLString(for transportURL: String) -> String {
        var base = transportURL
        if base.hasSuffix("/manifest.json") {
            base.removeLast("/manifest.json".count)
        } else if base.hasSuffix("manifest.json") {
            base.removeLast("manifest.json".count)
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        return base
    }

    nonisolated private static func urlWithPipeSupport(_ string: String) -> URL? {
        guard !string.isEmpty else { return nil }
        if let url = URL(string: string) { return url }
        if string.contains("|") {
            return URL(string: string.replacingOccurrences(of: "|", with: "%7C"))
        }
        return nil
    }

    private static func percentEncodeQueryComponent(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        var result = ""
        result.reserveCapacity(string.utf8.count * 2)
        for byte in string.utf8 {
            if isUnreserved(byte) {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result.append(String(format: "%%%02X", byte))
            }
        }
        return result
    }

    private static func percentEncodePathSegment(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        var result = ""
        result.reserveCapacity(string.utf8.count * 2)
        for byte in string.utf8 {
            if isUnreserved(byte) || byte == UInt8(ascii: ":") {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result.append(String(format: "%%%02X", byte))
            }
        }
        return result
    }

    private static func escapeMRLFragment(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        let allowedExtra: Set<UInt8> = Set("$&'()*+,;=:@/".utf8)
        var result = ""
        result.reserveCapacity(string.utf8.count * 2)
        for byte in string.utf8 {
            if isUnreserved(byte) || allowedExtra.contains(byte) {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result.append(String(format: "%%%02X", byte))
            }
        }
        return result
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
            || byte == UInt8(ascii: "-")
            || byte == UInt8(ascii: ".")
            || byte == UInt8(ascii: "_")
            || byte == UInt8(ascii: "~")
    }

    private static func cleanLines(_ string: String?) -> [String] {
        guard let string, !string.isEmpty else { return [] }
        let clean = string
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return clean
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let str = value as? String, !str.isEmpty else { return nil }
        return str
    }

    private static func parseInt(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static func parseHTTPOrAnyURL(_ value: Any?) -> URL? {
        guard let str = value as? String, !str.isEmpty else { return nil }
        return urlWithPipeSupport(str)
    }

    private static let isoWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func parseDate(_ string: String) -> Date? {
        if let d = isoWithFractional.date(from: string) { return d }
        if let d = isoBasic.date(from: string) { return d }
        if string.count >= 10 {
            return dayFormatter.date(from: String(string.prefix(10)))
        }
        return nil
    }

    private static func nonEmptyTrimmedString(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseCast(_ dict: [String: Any]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        func add(_ name: String) {
            if !name.isEmpty && seen.insert(name).inserted {
                result.append(name)
            }
        }
        if let arr = dict["cast"] as? [Any] {
            for item in arr {
                if let name = item as? String { add(name) }
            }
        } else if let str = dict["cast"] as? String {
            add(str)
        }
        if result.isEmpty, let links = dict["links"] as? [Any] {
            for item in links {
                guard let link = item as? [String: Any],
                      (link["category"] as? String) == "Cast",
                      let name = link["name"] as? String else {
                    continue
                }
                add(name)
            }
        }
        return Array(result.prefix(15))
    }

    private static func parseDirectors(_ dict: [String: Any]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        func add(_ name: String) {
            if !name.isEmpty && seen.insert(name).inserted {
                result.append(name)
            }
        }
        let dirObj = dict["director"] ?? dict["directors"]
        if let arr = dirObj as? [Any] {
            for item in arr {
                if let name = item as? String { add(name) }
            }
        } else if let str = dirObj as? String {
            add(str)
        }
        if result.isEmpty, let links = dict["links"] as? [Any] {
            for item in links {
                guard let link = item as? [String: Any],
                      let cat = link["category"] as? String,
                      cat == "Directors" || cat == "Director",
                      let name = link["name"] as? String else {
                    continue
                }
                add(name)
            }
        }
        return result
    }

    private static func parseWriters(_ dict: [String: Any]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        func add(_ name: String) {
            if !name.isEmpty && seen.insert(name).inserted {
                result.append(name)
            }
        }
        let writerObj = dict["writer"] ?? dict["writers"]
        if let arr = writerObj as? [Any] {
            for item in arr {
                if let name = item as? String { add(name) }
            }
        } else if let str = writerObj as? String {
            add(str)
        }
        if result.isEmpty, let links = dict["links"] as? [Any] {
            for item in links {
                guard let link = item as? [String: Any],
                      let cat = link["category"] as? String,
                      cat == "Writers" || cat == "Writer",
                      let name = link["name"] as? String else {
                    continue
                }
                add(name)
            }
        }
        return result
    }

    private static func parseTrailers(_ dict: [String: Any]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        if let streams = dict["trailerStreams"] as? [Any] {
            for item in streams {
                if let s = item as? [String: Any],
                   let ytID = s["ytId"] as? String, !ytID.isEmpty,
                   seen.insert(ytID).inserted {
                    result.append(ytID)
                }
            }
        }
        if result.isEmpty, let trailers = dict["trailers"] as? [Any] {
            for item in trailers {
                if let t = item as? [String: Any],
                   let source = t["source"] as? String, !source.isEmpty,
                   seen.insert(source).inserted {
                    result.append(source)
                }
            }
        }
        return result
    }

    private static func parseCountry(_ dict: [String: Any]) -> String? {
        if let str = nonEmptyTrimmedString(dict["country"]) {
            return str
        }
        if let arr = dict["country"] as? [Any] {
            let parts = arr.compactMap { nonEmptyTrimmedString($0) }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        return nil
    }
}
