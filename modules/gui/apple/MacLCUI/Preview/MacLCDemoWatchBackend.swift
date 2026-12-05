/*****************************************************************************
 * MacLCDemoWatchBackend.swift: engine-free Watch backend for previews & tests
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

public final class MacLCDemoWatchBackend: WatchBackend, MacLCAppModelClient {
    private static let cinemetaTransportURL = "https://v3-cinemeta.strem.io/manifest.json"
    private static let servicesTransportURL = "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club/bmZ4LGF0cCxkbnAsYW1wOjpVUw==/manifest.json"

    private weak var store: WatchStore?
    private weak var app: MacLCAppModel?

    private var activeServiceCodes = ["nfx", "atp", "dnp", "amp"]
    private var servicesCountry = "US"
    private var entriesByID: [String: WatchEntry] = [:]

    public init() {
        seedLibrary()
    }

    public func connect(_ app: MacLCAppModel) {
        self.app = app
    }

    public func attach(_ store: WatchStore) {
        self.store = store
        syncStore()
    }

    // MARK: - Sample Data

    private static let movieGenres = [
        "Action", "Adventure", "Animation", "Biography", "Comedy", "Crime",
        "Documentary", "Drama", "Family", "Fantasy", "History", "Horror",
        "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western",
    ]

    private static let seriesGenres = [
        "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary",
        "Drama", "Family", "Fantasy", "Horror", "Mystery", "Romance",
        "Sci-Fi", "Thriller", "Western",
    ]

    public static let sampleMovies: [WatchTitle] = [
        movie("tt0032599", "His Girl Friday", "1940", ["Comedy", "Drama", "Romance"], "7.8", "92 min",
              "A newspaper editor uses every trick in the book to keep his ace reporter ex-wife from remarrying."),
        movie("tt0063350", "Night of the Living Dead", "1968", ["Horror", "Thriller"], "7.8", "96 min",
              "A ragtag group of Pennsylvanians barricade themselves in an old farmhouse to remain safe from flesh-eating ghouls."),
        movie("tt0056923", "Charade", "1963", ["Comedy", "Mystery", "Romance", "Thriller"], "7.9", "113 min",
              "Romance and suspense ensue in Paris as a woman is pursued by several men who want a fortune her murdered husband had stolen."),
        movie("tt0017136", "Metropolis", "1927", ["Drama", "Sci-Fi"], "8.3", "153 min",
              "In a futuristic city sharply divided between the working class and the city planners, the son of the mastermind falls for a prophet."),
        movie("tt0013442", "Nosferatu", "1922", ["Fantasy", "Horror"], "7.9", "94 min",
              "Vampire Count Orlok expresses interest in a new residence and real estate agent Hutter's wife."),
        movie("tt0017925", "The General", "1926", ["Action", "Adventure", "Comedy", "War"], "8.1", "78 min",
              "After being rejected by the Confederate military, not realizing it was due to his crucial civilian role, an engineer must rescue his stolen locomotive."),
        movie("tt0010323", "The Cabinet of Dr. Caligari", "1920", ["Horror", "Mystery", "Thriller"], "8.0", "76 min",
              "Hypnotist Dr. Caligari uses a somnambulist to commit murders in a shadowy German town."),
        movie("tt0012349", "The Kid", "1921", ["Comedy", "Drama", "Family"], "8.2", "68 min",
              "The Tramp cares for an abandoned child, but events put their relationship in jeopardy."),
        movie("tt0015324", "Sherlock Jr.", "1924", ["Action", "Comedy", "Romance"], "8.2", "45 min",
              "A film projectionist longs to be a detective, and puts his meagre skills to work when he is framed by a rival."),
        movie("tt0015864", "The Gold Rush", "1925", ["Adventure", "Comedy", "Drama"], "8.1", "95 min",
              "A prospector goes to the Klondike during the 1890s gold rush in hopes of making his fortune."),
        movie("tt0016220", "The Phantom of the Opera", "1925", ["Drama", "Horror"], "7.5", "93 min",
              "A mad, disfigured composer seeks love with a lovely young opera singer in the Paris Opera House."),
        movie("tt0029606", "A Star Is Born", "1937", ["Drama", "Romance"], "7.3", "111 min",
              "A young woman comes to Hollywood with dreams of stardom, and achieves them only with the help of an alcoholic leading man."),
    ]

    public static let sampleSeries: [WatchTitle] = [
        series("tt0043194", "Dragnet", "1951–1959", ["Crime", "Drama", "Mystery"], "8.0", "25 min",
               "Los Angeles Police Detective Sergeant Joe Friday investigates crimes with calm, methodical precision."),
        series("tt0055662", "The Beverly Hillbillies", "1962–1971", ["Comedy", "Family"], "7.2", "25 min",
               "A newly rich hillbilly family moves to Beverly Hills and shakes up the gilded neighborhood."),
        series("tt0027623", "Flash Gordon", "1936", ["Action", "Adventure", "Sci-Fi"], "7.1", "20 min",
               "Flash Gordon, Dale Arden, and Dr. Zarkov travel to the planet Mongo to stop Emperor Ming the Merciless."),
        series("tt0052451", "Bonanza", "1959–1973", ["Action", "Drama", "Western"], "7.4", "50 min",
               "The wild adventures of the Cartwright family on their Ponderosa Ranch in Nevada."),
        series("tt0046643", "Sherlock Holmes", "1954–1955", ["Crime", "Drama", "Mystery"], "7.5", "30 min",
               "Consulting detective Sherlock Holmes and Dr. John Watson solve baffling mysteries across London."),
        series("tt0055686", "The Lucy Show", "1962–1968", ["Comedy", "Family"], "7.4", "25 min",
               "Widow Lucy Carmichael shares a house with her friend Viv and constantly gets into comical trouble."),
        series("tt0042116", "The Jack Benny Program", "1950–1965", ["Comedy"], "8.2", "30 min",
               "Comedian Jack Benny hosts musical guests and sketches built around his famously thrifty persona."),
        series("tt0052442", "One Step Beyond", "1959–1961", ["Drama", "Horror", "Mystery", "Sci-Fi"], "7.9", "25 min",
               "An anthology series dramatizing uncanny real-life paranormal occurrences."),
        series("tt0054534", "The Dick Tracy Show", "1961–1962", ["Action", "Animation", "Crime"], "7.1", "5 min",
               "Detective Dick Tracy dispatches his eccentric squad of crimefighters to stop colorful villains."),
        series("tt0023827", "Popeye the Sailor", "1933–1957", ["Animation", "Comedy", "Family"], "7.1", "7 min",
               "The spinach-powered sailor defends Olive Oyl from the hulking Bluto."),
        series("tt0041038", "The Lone Ranger", "1949–1957", ["Action", "Adventure", "Western"], "7.8", "30 min",
               "A masked former Texas Ranger and his companion Tonto fight for justice across the Old West."),
        series("tt0041955", "The Three Stooges", "1934–1959", ["Comedy", "Family"], "8.5", "18 min",
               "Three bumbling friends stumble through odd jobs and slapstick misadventures."),
    ]

    public static let sampleShowEpisodes: [WatchEpisode] = {
        let baseDate = Date(timeIntervalSince1970: -500_000_000)
        var list: [WatchEpisode] = []
        let season1Names = [
            "The Human Bomb",
            "The Big Actor",
            "The Big September Man",
            "The Big Phone Call",
            "The Big Casing",
            "The Big Break",
        ]
        let season2Names = [
            "The Big Sorrow",
            "The Big Frame",
            "The Big Fourth",
            "The Big Girl",
            "The Big Kid",
            "The Big Light",
        ]
        for (i, name) in season1Names.enumerated() {
            list.append(WatchEpisode(
                id: "tt0043194:1:\(i + 1)",
                season: 1,
                episode: i + 1,
                name: name,
                released: baseDate.addingTimeInterval(Double(i) * 7 * 86_400),
                thumbnailURL: URL(string: "https://images.metahub.space/background/medium/tt0043194/img"),
                overview: "Sergeant Joe Friday and Officer Frank Smith follow leads across Los Angeles in \"\(name)\"."
            ))
        }
        for (i, name) in season2Names.enumerated() {
            list.append(WatchEpisode(
                id: "tt0043194:2:\(i + 1)",
                season: 2,
                episode: i + 1,
                name: name,
                released: baseDate.addingTimeInterval(Double(i + 12) * 7 * 86_400),
                thumbnailURL: URL(string: "https://images.metahub.space/background/medium/tt0043194/img"),
                overview: "A new case puts the Robbery-Homicide division on the trail in \"\(name)\"."
            ))
        }
        return list
    }()

    public static let sampleStreams: [WatchStream] = {
        let specs: [(addon: String, name: String, desc: String, filename: String, isTorrent: Bool, mrl: String, fallback: WatchStreamFacts)] = [
            (
                "Public Domain Archive",
                "Archive · 4K HDR",
                "His.Girl.Friday.1940.2160p.WEB-DL.HDR10.HEVC.AAC2.0\n4.2 GB · English",
                "His.Girl.Friday.1940.2160p.WEB-DL.mp4",
                false,
                "https://archive.org/download/his-girl-friday-1940/his-girl-friday-2160p.mp4",
                WatchStreamFacts(
                    resolution: "4K",
                    dynamicRange: "HDR10",
                    videoCodec: "HEVC",
                    source: "WEB-DL",
                    audio: ["AAC 2.0"],
                    languages: ["English"],
                    sizeBytes: 4_509_715_660,
                    seeders: -1,
                    provider: "Internet Archive",
                    verdict: .great,
                    health: .unknown,
                    summary: "Great picture, plays smoothly."
                )
            ),
            (
                "Torrentio",
                "Torrentio\n1080p",
                "His Girl Friday 1940 1080p BluRay\n👤 63 💾 1.44 GB ⚙️ YTS",
                "His.Girl.Friday.1940.1080p.BluRay.x264-[YTS.AM].mp4",
                true,
                "magnet:?xt=urn:btih:5d1cd67d7de2c2da4850203aa9e0bbcf8388e2d6&dn=His%20Girl%20Friday%201940%201080p%20BluRay#!/His.Girl.Friday.1940.1080p.BluRay.x264-%5BYTS.AM%5D.mp4",
                WatchStreamFacts(
                    resolution: "1080p",
                    videoCodec: "AVC",
                    source: "Blu-ray",
                    languages: ["English"],
                    sizeBytes: 1_546_188_226,
                    seeders: 63,
                    provider: "YTS",
                    verdict: .good,
                    health: .excellent,
                    summary: "Sharp HD picture with strong peer availability."
                )
            ),
            (
                "Public Domain Archive",
                "Archive · 720p",
                "His.Girl.Friday.1940.720p.WEB-DL.AVC.AAC2.0\n690 MB · English",
                "His.Girl.Friday.1940.720p.mp4",
                false,
                "https://archive.org/download/his-girl-friday-1940/his-girl-friday-720p.mp4",
                WatchStreamFacts(
                    resolution: "720p",
                    videoCodec: "AVC",
                    source: "WEB-DL",
                    audio: ["AAC 2.0"],
                    languages: ["English"],
                    sizeBytes: 723_517_440,
                    seeders: -1,
                    provider: "Internet Archive",
                    verdict: .okay,
                    health: .unknown,
                    summary: "Lightweight stream that starts quickly."
                )
            ),
        ]

        return specs.enumerated().map { idx, spec in
            let parsed = MacLCWatchStreamFactsParser.facts(
                name: spec.name,
                description: spec.desc,
                filename: spec.filename
            )
            let facts = parsed.resolution != nil ? parsed : spec.fallback
            let lines = spec.desc.components(separatedBy: "\n")
            return WatchStream(
                id: "demo-stream-\(idx)",
                addonName: spec.addon,
                headline: lines.first ?? spec.filename,
                details: lines.count > 1 ? lines.dropFirst().joined(separator: " · ") : nil,
                filename: spec.filename,
                isTorrent: spec.isTorrent,
                isPlayable: !spec.isTorrent || MacLCPortableWatchBackend.canPlayTorrents,
                facts: facts,
                mrl: spec.mrl
            )
        }
    }()

    public static let sampleCollections: [WatchCollection] = [
        MacLCWatchDiscoveryData.pool.first { $0.collection.id == "public-domain-classics" }?.collection
            ?? WatchCollection(
                id: "public-domain-classics",
                title: "Public Domain Classics",
                subtitle: "Enduring cinema landmarks now freely available in the US public domain.",
                kind: "theme",
                symbolName: "books.vertical.fill",
                tintName: "brown",
                mediaType: "movie",
                entryCount: 12
            ),
        MacLCWatchDiscoveryData.pool.first { $0.collection.id == "best-picture-winners" }?.collection
            ?? WatchCollection(
                id: "best-picture-winners",
                title: "Best Picture Winners",
                subtitle: "Sixteen winners of the Academy Award for Best Picture since 2000.",
                kind: "award",
                symbolName: "trophy.fill",
                tintName: "yellow",
                mediaType: "movie",
                entryCount: 16
            ),
        MacLCWatchDiscoveryData.pool.first { $0.collection.id == "prestige-tv-miniseries" }?.collection
            ?? WatchCollection(
                id: "prestige-tv-miniseries",
                title: "Prestige TV Miniseries",
                subtitle: "Limited television series that deliver ambitious, cinematic stories.",
                kind: "theme",
                symbolName: "tv.fill",
                tintName: "purple",
                mediaType: "series",
                entryCount: 15
            ),
    ]

    // MARK: - Browsing

    public func titles(in catalog: WatchCatalog, genre: String?, skip: Int) async throws -> [WatchTitle] {
        var pool = catalog.type == "series" ? Self.sampleSeries : Self.sampleMovies
        if catalog.catalogID == "imdbRating" {
            pool = pool.sorted { ($0.imdbRating ?? "0") > ($1.imdbRating ?? "0") }
        }
        if let genre, !genre.isEmpty {
            let filtered = pool.filter { title in
                title.genres.contains { $0.caseInsensitiveCompare(genre) == .orderedSame }
            }
            if !filtered.isEmpty {
                pool = filtered
            }
        }
        guard skip < pool.count else { return [] }
        return Array(pool.dropFirst(skip))
    }

    public func search(_ query: String) async -> [WatchSearchSection] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        let movies = Self.sampleMovies.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        let series = Self.sampleSeries.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        var sections: [WatchSearchSection] = []
        if !movies.isEmpty {
            sections.append(WatchSearchSection(id: "demo-movie", name: "Movies", type: "movie", titles: movies))
        }
        if !series.isEmpty {
            sections.append(WatchSearchSection(id: "demo-series", name: "TV Shows", type: "series", titles: series))
        }
        return sections
    }

    public func meta(for title: WatchTitle) async throws -> WatchMeta {
        let all = Self.sampleMovies + Self.sampleSeries
        let resolved = all.first { $0.id == title.id } ?? title
        if resolved.isSeries {
            return WatchMeta(
                title: resolved,
                episodes: Self.sampleShowEpisodes,
                cast: ["Jack Webb", "Ben Alexander", "Barton Yarborough"],
                directors: ["Jack Webb"],
                trailerYouTubeID: nil
            )
        }
        return WatchMeta(
            title: resolved,
            episodes: [],
            cast: ["Cary Grant", "Rosalind Russell", "Ralph Bellamy"],
            directors: ["Howard Hawks"],
            trailerYouTubeID: "dQw4w9WgXcQ"
        )
    }

    public func related(to title: WatchTitle) async -> [WatchTitle] {
        let pool = title.isSeries ? Self.sampleSeries : Self.sampleMovies
        return pool.filter { $0.id != title.id }
    }

    // MARK: - Playing

    public func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup> {
        AsyncStream { continuation in
            continuation.yield(WatchStreamGroup(addonName: "Public Domain Archive", streams: Self.sampleStreams))
            continuation.finish()
        }
    }

    public func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double?) {
        let videoID = episode?.id ?? title.id
        let itemTitle = episode.map { "\(title.name) · \($0.shortLabel)" } ?? title.name
        let item = MediaItem(
            id: "watch:\(videoID)",
            title: itemTitle,
            subtitle: title.isSeries ? title.name : "Movie",
            url: URL(string: stream.mrl),
            kind: .video,
            duration: .seconds(5_400),
            artworkURL: title.backgroundURL ?? title.posterURL
        )
        app?.play([item])
    }

    public func resume(_ entry: WatchEntry) -> Bool {
        guard entry.resume?.kind == .resume, let progress = entry.resume?.progress else {
            return false
        }
        let episode: WatchEpisode? = entry.title.isSeries
            ? WatchEpisode(id: progress.videoID, season: progress.season, episode: progress.episode, name: progress.episodeName)
            : nil
        play(Self.sampleStreams[0], title: entry.title, episode: episode, resumeAt: progress.position)
        return true
    }

    public func playTrailer(youTubeID: String, title: WatchTitle) {
        app?.youtube.play(YouTubeVideo(id: youTubeID, title: "\(title.name) Trailer"))
    }

    // MARK: - Library

    public func setFavorite(_ title: WatchTitle, _ favorite: Bool) {
        var entry = entriesByID[title.id] ?? WatchEntry(title: title)
        entry.isFavorite = favorite
        entry.favoriteDate = favorite ? .now : nil
        if !entry.isFavorite && entry.progress.isEmpty {
            entriesByID.removeValue(forKey: title.id)
        } else {
            entriesByID[title.id] = entry
        }
        syncStore()
    }

    public func markWatched(_ title: WatchTitle, episodes: [WatchEpisode], _ watched: Bool) {
        var entry = entriesByID[title.id] ?? WatchEntry(title: title)
        if watched {
            let targets = episodes.isEmpty ? [WatchEpisode(id: title.id)] : episodes
            for ep in targets {
                let prog = WatchProgress(
                    videoID: ep.id,
                    season: ep.season,
                    episode: ep.episode,
                    episodeName: ep.name,
                    position: 5_400,
                    duration: 5_400,
                    isWatched: true,
                    lastPlayed: .now
                )
                entry.progress.removeAll { $0.videoID == ep.id }
                entry.progress.insert(prog, at: 0)
            }
            entry.lastPlayed = .now
            entry.isWatched = true
            entry.fraction = 0
            entry.resume = nil
            entriesByID[title.id] = entry
        } else {
            if episodes.isEmpty {
                removeFromHistory(title)
                return
            }
            let ids = Set(episodes.map(\.id))
            entry.progress.removeAll { ids.contains($0.videoID) }
            entry.isWatched = false
            if entry.progress.isEmpty && !entry.isFavorite {
                entriesByID.removeValue(forKey: title.id)
            } else {
                entriesByID[title.id] = entry
            }
        }
        syncStore()
    }

    public func removeFromHistory(_ title: WatchTitle) {
        guard var entry = entriesByID[title.id] else { return }
        entry.progress = []
        entry.lastPlayed = nil
        entry.isWatched = false
        entry.fraction = 0
        entry.watchedEpisodeCount = 0
        entry.resume = nil
        if entry.isFavorite {
            entriesByID[title.id] = entry
        } else {
            entriesByID.removeValue(forKey: title.id)
        }
        syncStore()
    }

    public func clearHistory() {
        for id in Array(entriesByID.keys) {
            if let entry = entriesByID[id] {
                removeFromHistory(entry.title)
            }
        }
    }

    // MARK: - Discovery

    public func edit(for type: WatchMediaType?, date: Date) -> [WatchCollection] {
        let filtered = Self.sampleCollections.filter { type == nil || $0.mediaType == nil || $0.mediaType == type }
        return filtered.isEmpty ? Self.sampleCollections : filtered
    }

    public func nextEditDate(after date: Date) -> Date {
        MacLCWatchDiscoveryData.nextEditDate(after: date)
    }

    public func titles(in collection: WatchCollection) async -> [WatchTitle] {
        let all = Self.sampleMovies + Self.sampleSeries
        let entries = MacLCWatchDiscoveryData.entries(forCollectionID: collection.id)
        let matched = entries.compactMap { MacLCWatchDiscoveryData.matchEntry($0, in: all) }
        if !matched.isEmpty { return matched }
        return all.filter { collection.mediaType == nil || $0.type == collection.mediaType }
    }

    public func genres(for type: WatchMediaType?) -> [String] {
        type == "series" ? Self.seriesGenres : Self.movieGenres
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
        activeServiceCodes = codes
        servicesCountry = country
        syncStore()
    }

    // MARK: - Private Helpers

    private func seedLibrary() {
        let movie = Self.sampleMovies[0] // His Girl Friday
        let movieProgress = WatchProgress(
            videoID: movie.id,
            position: 2_340,
            duration: 5_520,
            isWatched: false,
            lastPlayed: Date.now.addingTimeInterval(-3_600)
        )
        entriesByID[movie.id] = WatchEntry(
            title: movie,
            isFavorite: true,
            favoriteDate: Date.now.addingTimeInterval(-86_400),
            lastPlayed: movieProgress.lastPlayed,
            progress: [movieProgress],
            isWatched: false,
            fraction: movieProgress.fraction,
            watchedEpisodeCount: 0,
            resume: WatchResume(
                kind: .resume,
                videoID: movie.id,
                progress: movieProgress,
                detailText: "53 min left"
            )
        )

        let favTitle = Self.sampleMovies[2] // Charade
        entriesByID[favTitle.id] = WatchEntry(
            title: favTitle,
            isFavorite: true,
            favoriteDate: Date.now.addingTimeInterval(-7_200)
        )
    }

    private func syncStore() {
        guard let store else { return }
        let active = MacLCWatchDiscoveryData.knownServices.filter { activeServiceCodes.contains($0.code) }

        var catalogs: [WatchCatalog] = [
            WatchCatalog(
                id: "\(Self.cinemetaTransportURL)|movie|top",
                catalogID: "top",
                type: "movie",
                name: "Popular",
                addonName: "Cinemeta",
                isPrimaryAddon: true,
                genres: Self.movieGenres
            ),
            WatchCatalog(
                id: "\(Self.cinemetaTransportURL)|movie|imdbRating",
                catalogID: "imdbRating",
                type: "movie",
                name: "Featured",
                addonName: "Cinemeta",
                isPrimaryAddon: true,
                genres: Self.movieGenres
            ),
            WatchCatalog(
                id: "\(Self.cinemetaTransportURL)|series|top",
                catalogID: "top",
                type: "series",
                name: "Popular",
                addonName: "Cinemeta",
                isPrimaryAddon: true,
                genres: Self.seriesGenres
            ),
            WatchCatalog(
                id: "\(Self.cinemetaTransportURL)|series|imdbRating",
                catalogID: "imdbRating",
                type: "series",
                name: "Featured",
                addonName: "Cinemeta",
                isPrimaryAddon: true,
                genres: Self.seriesGenres
            ),
        ]

        for service in active {
            for type in service.types {
                catalogs.append(WatchCatalog(
                    id: "\(Self.servicesTransportURL)|\(type)|\(service.code)",
                    catalogID: service.code,
                    type: type,
                    name: service.name,
                    addonName: "Streaming Catalogs",
                    isPrimaryAddon: false,
                    isServiceCatalog: true
                ))
            }
        }

        store.catalogs = catalogs
        store.hasStreamSource = true
        store.knownServices = MacLCWatchDiscoveryData.knownServices
        store.activeServices = active
        store.servicesCountry = servicesCountry
        store.entries = entriesByID
        store.continueWatching = entriesByID.values
            .filter { $0.resume != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        store.favorites = entriesByID.values
            .filter(\.isFavorite)
            .sorted { ($0.favoriteDate ?? .distantPast) > ($1.favoriteDate ?? .distantPast) }
        store.history = entriesByID.values
            .filter { !$0.progress.isEmpty }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    private static func movie(
        _ id: String,
        _ name: String,
        _ releaseInfo: String,
        _ genres: [String],
        _ rating: String,
        _ runtime: String,
        _ summary: String
    ) -> WatchTitle {
        WatchTitle(
            id: id,
            type: "movie",
            name: name,
            releaseInfo: releaseInfo,
            posterURL: URL(string: "https://images.metahub.space/poster/medium/\(id)/img"),
            backgroundURL: URL(string: "https://images.metahub.space/background/medium/\(id)/img"),
            summary: summary,
            genres: genres,
            imdbRating: rating,
            runtime: runtime,
            addonTransportURL: cinemetaTransportURL
        )
    }

    private static func series(
        _ id: String,
        _ name: String,
        _ releaseInfo: String,
        _ genres: [String],
        _ rating: String,
        _ runtime: String,
        _ summary: String
    ) -> WatchTitle {
        WatchTitle(
            id: id,
            type: "series",
            name: name,
            releaseInfo: releaseInfo,
            posterURL: URL(string: "https://images.metahub.space/poster/medium/\(id)/img"),
            backgroundURL: URL(string: "https://images.metahub.space/background/medium/\(id)/img"),
            summary: summary,
            genres: genres,
            imdbRating: rating,
            runtime: runtime,
            addonTransportURL: cinemetaTransportURL
        )
    }
}
