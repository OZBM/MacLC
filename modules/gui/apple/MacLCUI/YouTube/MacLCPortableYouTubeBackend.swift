/*****************************************************************************
 * MacLCPortableYouTubeBackend.swift: YouTube over HTTP for iOS, iPadOS, visionOS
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
import OSLog

public final class MacLCPortableYouTubeBackend: YouTubeBackend, MacLCAppModelClient {
    private static let cacheTTL: TimeInterval = 5 * 60
    private static let logger = Logger(subsystem: "org.maclc", category: "YouTube")

    private struct CachedPage {
        var page: YouTubePage
        var date: Date
    }

    private struct CachedVideo {
        var video: YouTubeVideo
        var date: Date
    }

    private let session: URLSession
    private let cookieProvider: () -> [MacLCYouTubeCookie]
    private weak var app: MacLCAppModel?
    private weak var store: YouTubeStore?
    private var pageCache: [String: CachedPage] = [:]
    private var detailsCache: [String: CachedVideo] = [:]
    private var playTask: Task<Void, Never>?
    private var seekTask: Task<Void, Never>?
    private var avatarTask: Task<Void, Never>?
    private var accountTask: Task<Void, Never>?

    public convenience init() {
        self.init(session: .shared)
    }

    public init(session: URLSession) {
        self.session = session
        self.cookieProvider = MacLCYouTubeCookieStore.load
        observeAccountChanges()
    }

    init(session: URLSession, cookieProvider: @escaping () -> [MacLCYouTubeCookie]) {
        self.session = session
        self.cookieProvider = cookieProvider
        observeAccountChanges()
    }

    deinit {
        accountTask?.cancel()
        playTask?.cancel()
        seekTask?.cancel()
        avatarTask?.cancel()
    }

    private func observeAccountChanges() {
        accountTask?.cancel()
        let changes = MacLCYouTubeSignInController.shared.accountChanges()
        accountTask = Task { [weak self] in
            for await _ in changes {
                guard !Task.isCancelled, let self else { return }
                self.invalidateCache()
                self.refreshAccountState()
            }
        }
    }

    // MARK: - Connection & Account

    public func connect(_ app: MacLCAppModel) {
        self.app = app
    }

    public func attach(_ store: YouTubeStore) {
        self.store = store
        store.availableBrowsers = []
        store.unavailableReason = nil
        refreshAccountState()
    }

    private func refreshAccountState() {
        guard let store else { return }
        let cookies = cookieProvider()
        let signedIn = MacLCYouTubeCookieStore.hasSignedInSession(cookies)
        store.isSignedIn = signedIn
        store.availableBrowsers = []
        store.unavailableReason = nil

        if signedIn {
            store.accountDescription = "Signed in to YouTube"
            fetchAvatarIfNeeded(cookies: cookies)
        } else {
            avatarTask?.cancel()
            avatarTask = nil
            store.avatarURL = nil
            store.accountDescription = nil
        }
    }

    private func fetchAvatarIfNeeded(cookies: [MacLCYouTubeCookie]) {
        avatarTask?.cancel()
        avatarTask = Task { [weak self] in
            guard let self else { return }
            guard let request = try? MacLCInnerTube.buildRequest(
                endpoint: .accountMenu,
                payload: [:],
                client: .web,
                cookies: cookies
            ) else { return }
            guard let (data, response) = try? await session.data(for: request),
                  !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let url = MacLCInnerTube.parseAccountAvatarURL(from: data) else {
                return
            }
            if let store = self.store, store.isSignedIn {
                store.avatarURL = url
            }
        }
    }

    private func invalidateCache() {
        pageCache.removeAll()
        detailsCache.removeAll()
    }

    // MARK: - Categories

    public var categories: [YouTubeCategory] { Self.homeCategories }

    private static let homeCategories: [YouTubeCategory] = [
        YouTubeCategory(id: "", title: "All"),
        YouTubeCategory(id: "music", title: "Music"),
        YouTubeCategory(id: "gaming", title: "Gaming"),
        YouTubeCategory(id: "news", title: "News"),
        YouTubeCategory(id: "sports", title: "Sports"),
        YouTubeCategory(id: "movies", title: "Movies & Trailers"),
        YouTubeCategory(id: "learning", title: "Learning"),
        YouTubeCategory(id: "technology", title: "Technology"),
        YouTubeCategory(id: "cooking", title: "Cooking"),
        YouTubeCategory(id: "travel", title: "Travel"),
        YouTubeCategory(id: "podcasts", title: "Podcasts"),
        YouTubeCategory(id: "live", title: "Live"),
    ]

    private static let sortWeekViews = "CAMSBAgDEAE%3D"
    private static let sortLiveViews = "CAMSAkAB"
    private static let homeMixTopics = ["music", "gaming", "sports", "movies"]

    private static func homeQuery(for topicID: String, language: String) -> String? {
        let queries: [String: [String: String]] = [
            "en": [
                "music": "official music video",
                "gaming": "gaming",
                "news": "world news",
                "sports": "sports highlights",
                "movies": "official trailer",
                "learning": "tutorial",
                "technology": "tech review",
                "cooking": "recipe",
                "travel": "travel vlog",
                "podcasts": "full episode podcast",
                "live": "live",
            ],
            "fr": [
                "music": "clip officiel",
                "gaming": "jeux vidéo",
                "news": "actualités",
                "sports": "résumé match",
                "movies": "au cinéma",
                "learning": "documentaire",
                "technology": "avis smartphone",
                "cooking": "recette facile et rapide",
                "travel": "vlog voyage",
                "podcasts": "interview complète",
                "live": "en direct",
            ],
        ]
        let table = queries[language] ?? queries["en"]!
        return table[topicID]
    }

    // MARK: - Pages

    public func home(category: YouTubeCategory?, limit: Int) async throws -> YouTubePage {
        let id = category?.id ?? ""
        let isAll = id.isEmpty || id == "all"
        let signedIn = isSignedIn

        if isAll, signedIn {
            return try await feed(.recommended, limit: limit)
        }

        let cacheKey = "home|\(isAll ? "all" : id)|\(limit)|\(signedIn)"
        if let cached = cachedPage(forKey: cacheKey) {
            return cached
        }

        let language = MacLCInnerTube.languageCode
        if !isAll {
            guard let query = Self.homeQuery(for: id, language: language) else {
                throw YouTubeError(kind: .failed, title: "Unknown topic", detail: "That YouTube topic isn't available.")
            }
            let sp = id == "live" ? Self.sortLiveViews : Self.sortWeekViews
            let page = try await fetchPaginated(
                endpoint: .search,
                payload: ["query": query, "params": sp],
                title: category?.title ?? "",
                limit: limit
            )
            storeCachedPage(page, forKey: cacheKey)
            return page
        }

        let each = max(12, (limit + 3) / 4)
        let topics = Self.homeMixTopics
        var indexedPages: [Int: YouTubePage] = [:]
        var errors: [Error] = []

        await withTaskGroup(of: (Int, Result<YouTubePage, Error>).self) { group in
            for (index, topic) in topics.enumerated() {
                guard let query = Self.homeQuery(for: topic, language: language) else { continue }
                group.addTask {
                    do {
                        let page = try await self.fetchPaginated(
                            endpoint: .search,
                            payload: ["query": query, "params": Self.sortWeekViews],
                            title: "",
                            limit: each
                        )
                        return (index, .success(page))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }

            for await (index, result) in group {
                switch result {
                case .success(let page): indexedPages[index] = page
                case .failure(let error): errors.append(error)
                }
            }
        }

        let orderedPages = topics.indices.compactMap { indexedPages[$0] }
        if orderedPages.isEmpty {
            if let first = errors.first {
                throw first
            }
            throw YouTubeError(kind: .failed, title: "Couldn't load Home", detail: "Nothing to show.")
        }

        let merged = MacLCInnerTube.mergePages(title: "Home", pages: orderedPages, limit: limit)
        storeCachedPage(merged, forKey: cacheKey)
        return merged
    }

    public func feed(_ feed: YouTubeFeed, limit: Int) async throws -> YouTubePage {
        guard isSignedIn else {
            throw YouTubeError(
                kind: .signInRequired,
                title: "Sign in to see this",
                detail: "Sign in with your Google account to see your \(Self.displayName(for: feed))."
            )
        }

        let cacheKey = "feed|\(feed.rawValue)|\(limit)"
        if let cached = cachedPage(forKey: cacheKey) {
            return cached
        }

        let browseID: String = switch feed {
        case .recommended: "FEwhat_to_watch"
        case .subscriptions: "FEsubscriptions"
        case .history: "FEhistory"
        case .watchLater: "VLWL"
        case .liked: "VLLL"
        case .playlists: "FEplaylist_aggregation"
        }

        var page: YouTubePage
        if feed == .playlists {
            do {
                page = try await fetchPaginated(
                    endpoint: .browse,
                    payload: ["browseId": browseID],
                    title: Self.displayName(for: feed),
                    limit: limit
                )
                if page.results.isEmpty {
                    page = try await fetchPaginated(
                        endpoint: .browse,
                        payload: ["browseId": "FElibrary"],
                        title: Self.displayName(for: feed),
                        limit: limit
                    )
                }
            } catch let error as YouTubeError where error.kind != .signInRequired && error.kind != .network {
                page = try await fetchPaginated(
                    endpoint: .browse,
                    payload: ["browseId": "FElibrary"],
                    title: Self.displayName(for: feed),
                    limit: limit
                )
            }
        } else {
            page = try await fetchPaginated(
                endpoint: .browse,
                payload: ["browseId": browseID],
                title: Self.displayName(for: feed),
                limit: limit
            )
        }

        if feed == .recommended, page.results.isEmpty {
            throw YouTubeError(
                kind: .signInRequired,
                title: "Sign in again",
                detail: "Sign in again to see your recommendations."
            )
        }

        storeCachedPage(page, forKey: cacheKey)
        return page
    }

    public func search(_ query: String, filter: YouTubeSearchFilter, limit: Int) async throws -> YouTubePage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return YouTubePage(title: "Search")
        }

        let cacheKey = "search|\(filter.rawValue)|\(trimmed)|\(limit)|\(isSignedIn)"
        if let cached = cachedPage(forKey: cacheKey) {
            return cached
        }

        var payload: [String: Any] = ["query": trimmed]
        switch filter {
        case .all: break
        case .videos: payload["params"] = "EgIQAQ%3D%3D"
        case .channels: payload["params"] = "EgIQAg%3D%3D"
        case .playlists: payload["params"] = "EgIQAw%3D%3D"
        }

        let page = try await fetchPaginated(
            endpoint: .search,
            payload: payload,
            title: trimmed,
            limit: limit
        )
        storeCachedPage(page, forKey: cacheKey)
        return page
    }

    public func channel(_ url: URL, tab: YouTubeChannelTab, limit: Int) async throws -> YouTubePage {
        let cacheKey = "channel|\(url.absoluteString)|\(tab.rawValue)|\(limit)|\(isSignedIn)"
        if let cached = cachedPage(forKey: cacheKey) {
            return cached
        }

        let browseID: String
        if let direct = MacLCInnerTube.channelBrowseID(from: url) {
            browseID = direct
        } else {
            browseID = try await resolveChannelBrowseID(for: url)
        }

        let tabParams: String = switch tab {
        case .videos: "EgZ2aWRlb3PyBgQKAjoA"
        case .live: "EgdzdHJlYW1z8gYECgJ6AA%3D%3D"
        case .playlists: "EglwbGF5bGlzdHPyBgQKAkIA"
        }

        let page = try await fetchPaginated(
            endpoint: .browse,
            payload: ["browseId": browseID, "params": tabParams],
            title: "",
            limit: limit
        )
        storeCachedPage(page, forKey: cacheKey)
        return page
    }

    public func playlist(_ url: URL, limit: Int) async throws -> YouTubePage {
        let cacheKey = "playlist|\(url.absoluteString)|\(limit)|\(isSignedIn)"
        if let cached = cachedPage(forKey: cacheKey) {
            return cached
        }

        guard let rawID = MacLCInnerTube.playlistID(from: url) else {
            throw YouTubeError(
                kind: .failed,
                title: "Couldn't open playlist",
                detail: "That link doesn't point to a YouTube playlist."
            )
        }
        let browseID = rawID.hasPrefix("VL") ? rawID : "VL" + rawID
        let page = try await fetchPaginated(
            endpoint: .browse,
            payload: ["browseId": browseID],
            title: "",
            limit: limit
        )
        storeCachedPage(page, forKey: cacheKey)
        return page
    }

    public func details(for video: YouTubeVideo) async throws -> YouTubeVideo {
        let cacheKey = "details|\(video.id)|\(isSignedIn)"
        if let cached = detailsCache[cacheKey], Date().timeIntervalSince(cached.date) < Self.cacheTTL {
            return cached.video
        }

        let data = try await send(endpoint: .next, payload: ["videoId": video.id], client: .web)
        let detailed = try MacLCInnerTube.parseNextDetails(from: data, base: video)
        detailsCache[cacheKey] = CachedVideo(video: detailed, date: Date())
        return detailed
    }

    // MARK: - Playback

    public func play(_ video: YouTubeVideo, startTime: Double) {
        playTask?.cancel()
        seekTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            do {
                let item = try await resolvePlayableItem(for: video)
                guard !Task.isCancelled, let app = self.app else { return }
                app.play([item], startAt: 0)
                if startTime >= 1 {
                    self.scheduleSeek(itemID: item.id, toSeconds: startTime, in: app)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.reportPlaybackError(error)
            }
        }
    }

    public func play(_ videos: [YouTubeVideo], startingAt index: Int) {
        guard videos.indices.contains(index) else { return }
        playTask?.cancel()
        seekTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            let resolved = await resolveAll(videos: videos, maxConcurrent: 4)
            guard !Task.isCancelled else { return }

            let startResult = resolved[index]
            switch startResult {
            case .failure(let error):
                self.reportPlaybackError(error)
                return
            case .success:
                break
            }

            var items: [MediaItem] = []
            var targetStartIndex = 0
            for (offset, result) in resolved.enumerated() {
                if case .success(let item) = result {
                    if offset == index {
                        targetStartIndex = items.count
                    }
                    items.append(item)
                }
            }
            guard !items.isEmpty, let app = self.app else { return }
            app.play(items, startAt: targetStartIndex)
        }
    }

    private func resolveAll(videos: [YouTubeVideo], maxConcurrent: Int) async -> [Result<MediaItem, Error>] {
        var results: [Result<MediaItem, Error>] = Array(
            repeating: .failure(CancellationError()),
            count: videos.count
        )

        await withTaskGroup(of: (Int, Result<MediaItem, Error>).self) { group in
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < videos.count else { return }
                let idx = nextIndex
                let video = videos[idx]
                nextIndex += 1
                group.addTask {
                    do {
                        let item = try await self.resolvePlayableItem(for: video)
                        return (idx, .success(item))
                    } catch {
                        return (idx, .failure(error))
                    }
                }
            }

            for _ in 0..<min(maxConcurrent, videos.count) {
                enqueueNext()
            }

            for await (idx, outcome) in group {
                results[idx] = outcome
                if !Task.isCancelled {
                    enqueueNext()
                }
            }
        }

        return results
    }

    private func resolvePlayableItem(for video: YouTubeVideo) async throws -> MediaItem {
        let data = try await send(endpoint: .player, payload: ["videoId": video.id], client: .ios)
        let stream = try MacLCInnerTube.parsePlayer(from: data)
        let duration = video.duration > 0 ? video.duration : stream.duration
        return MediaItem(
            id: "youtube:\(video.id)",
            title: video.title.isEmpty ? (stream.title ?? video.id) : video.title,
            subtitle: video.channelName ?? stream.channelName,
            url: try playableURL(for: stream, videoID: video.id),
            kind: .video,
            duration: duration > 0 ? .seconds(duration) : nil,
            artworkURL: video.thumbnailURL
        )
    }

    /// The HLS address, or the DASH manifest written where libvlc can open it.
    private func playableURL(for stream: MacLCInnerTube.PlayerStream, videoID: String) throws -> URL? {
        if let url = stream.streamURL { return url }
        guard let manifest = stream.dashManifest else { return nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "youtube-\(videoID).mpd")
        try Data(manifest.utf8).write(to: file, options: .atomic)
        return file
    }

    private func scheduleSeek(itemID: String, toSeconds seconds: Double, in app: MacLCAppModel) {
        seekTask?.cancel()
        seekTask = Task {
            for _ in 0..<200 {
                if Task.isCancelled { return }
                let length = app.player.length.seconds
                if app.player.current?.id == itemID, length > 0, app.player.state == .playing {
                    let fraction = min(max(seconds / length, 0), 1)
                    app.player.seek(to: fraction)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func reportPlaybackError(_ error: Error) {
        let title: String
        let detail: String
        if let ytError = error as? YouTubeError {
            title = ytError.title
            detail = ytError.detail
        } else {
            title = "Can't play this video"
            detail = error.localizedDescription
        }
        Self.logger.error("YouTube playback failed: \(title, privacy: .public) — \(detail, privacy: .public)")
        app?.extras.errors.entries.insert(ErrorEntry(title: title, message: detail, severity: .error), at: 0)
    }

    // MARK: - Account Actions

    public func signIn() {
        MacLCYouTubeSignInController.shared.present()
    }

    public func useBrowserSession(_ browserName: String) {
        // Browser session import is macOS-only.
    }

    public func signOut() {
        MacLCYouTubeSignInController.shared.signOut()
        invalidateCache()
        refreshAccountState()
    }

    // MARK: - Networking & Pagination

    private var isSignedIn: Bool {
        MacLCYouTubeCookieStore.hasSignedInSession(cookieProvider())
    }

    private func resolveChannelBrowseID(for url: URL) async throws -> String {
        let data = try await send(endpoint: .resolveURL, payload: ["url": url.absoluteString], client: .web)
        guard let browseID = MacLCInnerTube.parseResolveURL(from: data) else {
            throw YouTubeError(
                kind: .failed,
                title: "Couldn't open channel",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }
        return browseID
    }

    private func fetchPaginated(
        endpoint: MacLCInnerTube.Endpoint,
        payload: [String: Any],
        title: String,
        limit: Int
    ) async throws -> YouTubePage {
        let initialData = try await send(endpoint: endpoint, payload: payload, client: .web)
        let first = try MacLCInnerTube.parsePage(from: initialData, title: title, limit: limit)

        var results = first.page.results
        var seen = Set(results.map(\.id))
        var token = first.continuationToken
        let fallbackChannel = first.page.channel

        while (limit <= 0 || results.count < limit), let continuation = token {
            try Task.checkCancellation()
            let remaining = limit > 0 ? (limit - results.count) : 0
            let nextData = try await send(
                endpoint: endpoint,
                payload: ["continuation": continuation],
                client: .web
            )
            let nextParsed = try MacLCInnerTube.parsePage(
                from: nextData,
                title: title,
                fallbackChannel: fallbackChannel,
                limit: remaining
            )
            var added = 0
            for result in nextParsed.page.results where seen.insert(result.id).inserted {
                results.append(result)
                added += 1
            }
            if added == 0 {
                token = nil
                break
            }
            token = nextParsed.continuationToken
        }

        var finalResults = results
        var mayHaveMore = token != nil || first.page.mayHaveMore
        if limit > 0, finalResults.count > limit {
            finalResults = Array(finalResults.prefix(limit))
            mayHaveMore = true
        }
        if let playlist = first.page.playlist, playlist.videoCount >= 0, finalResults.count >= playlist.videoCount, token == nil {
            mayHaveMore = false
        }

        return YouTubePage(
            title: first.page.title.isEmpty ? title : first.page.title,
            channel: first.page.channel,
            playlist: first.page.playlist,
            results: finalResults,
            mayHaveMore: mayHaveMore
        )
    }

    private func send(
        endpoint: MacLCInnerTube.Endpoint,
        payload: [String: Any],
        client: MacLCInnerTube.ClientProfile
    ) async throws -> Data {
        let cookies = cookieProvider()
        let request = try MacLCInnerTube.buildRequest(
            endpoint: endpoint,
            payload: payload,
            client: client,
            cookies: cookies
        )

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled {
                throw CancellationError()
            }
            if error.code == .notConnectedToInternet {
                throw YouTubeError(
                    kind: .network,
                    title: "You're offline",
                    detail: "Check your internet connection and try again."
                )
            }
            throw YouTubeError(
                kind: .network,
                title: "Couldn't reach YouTube",
                detail: error.localizedDescription
            )
        } catch {
            throw YouTubeError(
                kind: .network,
                title: "Couldn't reach YouTube",
                detail: error.localizedDescription
            )
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw YouTubeError(
                    kind: .signInRequired,
                    title: "Sign in to see this",
                    detail: "Sign in with your Google account to continue."
                )
            }
            throw YouTubeError(
                kind: .failed,
                title: "Couldn't load from YouTube",
                detail: "YouTube answered with error \(http.statusCode)."
            )
        }

        return data
    }

    // MARK: - Cache Helpers

    private func cachedPage(forKey key: String) -> YouTubePage? {
        guard let entry = pageCache[key], Date().timeIntervalSince(entry.date) < Self.cacheTTL else {
            return nil
        }
        return entry.page
    }

    private func storeCachedPage(_ page: YouTubePage, forKey key: String) {
        pageCache[key] = CachedPage(page: page, date: Date())
    }

    private static func displayName(for feed: YouTubeFeed) -> String {
        switch feed {
        case .recommended: "Home"
        case .subscriptions: "Subscriptions"
        case .history: "History"
        case .watchLater: "Watch Later"
        case .liked: "Liked Videos"
        case .playlists: "Playlists"
        }
    }
}
