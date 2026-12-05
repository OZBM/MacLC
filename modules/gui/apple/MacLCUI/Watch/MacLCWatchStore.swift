/*****************************************************************************
 * MacLCWatchStore.swift: movies and TV shows from add-ons (Watch)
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

/* Watch: browsing the catalogs of the installed add-ons (Stremio protocol),
 * a title page with seasons and episodes, the "Choose a Version" stream
 * picker, The Edit (editorial collections), streaming services scoping,
 * Favorites, History and Continue Watching. Two backends: the Mac plugin
 * wraps its Objective-C MacLCAddonStore / MacLCWatchLibrary /
 * MacLCWatchDiscovery / MacLCWatchPlayback; every other platform uses
 * MacLCPortableWatchBackend (HTTP + a JSON library file). */

import Foundation
import Observation

/// "movie" or "series" (other add-on types pass through unchanged).
public typealias WatchMediaType = String

/// A movie or a show, as a catalog lists it.
public struct WatchTitle: Identifiable, Hashable, Sendable {
    /// "tt0111161" (IMDb ids for Cinemeta, add-on ids otherwise).
    public var id: String
    public var type: WatchMediaType
    public var name: String
    /// "1994", "2019–2023".
    public var releaseInfo: String?
    public var posterURL: URL?
    public var backgroundURL: URL?
    public var logoURL: URL?
    public var summary: String?
    public var genres: [String]
    public var imdbRating: String?
    /// "142 min".
    public var runtime: String?
    /// The add-on that listed it (its transport URL): meta and streams ask it first.
    public var addonTransportURL: String

    public init(id: String, type: WatchMediaType, name: String, releaseInfo: String? = nil,
                posterURL: URL? = nil, backgroundURL: URL? = nil, logoURL: URL? = nil,
                summary: String? = nil, genres: [String] = [], imdbRating: String? = nil,
                runtime: String? = nil, addonTransportURL: String = "") {
        self.id = id; self.type = type; self.name = name; self.releaseInfo = releaseInfo
        self.posterURL = posterURL; self.backgroundURL = backgroundURL; self.logoURL = logoURL
        self.summary = summary; self.genres = genres; self.imdbRating = imdbRating
        self.runtime = runtime; self.addonTransportURL = addonTransportURL
    }

    public var isSeries: Bool { type == "series" }
}

/// One title catalog of an add-on ("Popular", "New", "Featured", a service).
public struct WatchCatalog: Identifiable, Hashable, Sendable {
    /// Unique: "<addon transport URL>|<type>|<catalog id>".
    public var id: String
    /// The catalog's own id ("top", "imdbRating", "nfx").
    public var catalogID: String
    public var type: WatchMediaType
    public var name: String
    public var addonName: String
    /// The first installed add-on with catalogs (Cinemeta): its shelves need no subtitle.
    public var isPrimaryAddon: Bool
    /// The streaming services add-on: shown through the services bar, not as shelves.
    public var isServiceCatalog: Bool
    /// Genre options the add-on accepts.
    public var genres: [String]
    public var requiresGenre: Bool
    public var supportsSkip: Bool

    public init(id: String, catalogID: String, type: WatchMediaType, name: String, addonName: String,
                isPrimaryAddon: Bool = true, isServiceCatalog: Bool = false, genres: [String] = [],
                requiresGenre: Bool = false, supportsSkip: Bool = true) {
        self.id = id; self.catalogID = catalogID; self.type = type; self.name = name
        self.addonName = addonName; self.isPrimaryAddon = isPrimaryAddon
        self.isServiceCatalog = isServiceCatalog; self.genres = genres
        self.requiresGenre = requiresGenre; self.supportsSkip = supportsSkip
    }

    public var isTop: Bool { catalogID == "top" }
}

/// Search results of one catalog.
public struct WatchSearchSection: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var type: WatchMediaType
    public var titles: [WatchTitle]
    public init(id: String, name: String, type: WatchMediaType, titles: [WatchTitle]) {
        self.id = id; self.name = name; self.type = type; self.titles = titles
    }
}

/// An episode (or the single video of a movie).
public struct WatchEpisode: Identifiable, Hashable, Sendable {
    /// The video id streams are asked for ("tt0944947:1:1"; the title id for a movie).
    public var id: String
    public var season: Int
    public var episode: Int
    public var name: String?
    public var released: Date?
    public var thumbnailURL: URL?
    public var overview: String?
    public init(id: String, season: Int = 0, episode: Int = 0, name: String? = nil, released: Date? = nil,
                thumbnailURL: URL? = nil, overview: String? = nil) {
        self.id = id; self.season = season; self.episode = episode; self.name = name
        self.released = released; self.thumbnailURL = thumbnailURL; self.overview = overview
    }
    /// "S1, E3".
    public var shortLabel: String { "S\(season), E\(episode)" }
}

/// Everything the title page shows.
public struct WatchMeta: Hashable, Sendable {
    /// The title with the meta's fuller fields merged in.
    public var title: WatchTitle
    /// Seasons and episodes in order; empty for a movie.
    public var episodes: [WatchEpisode]
    public var cast: [String]
    public var directors: [String]
    public var writers: [String]
    /// The first trailer; `trailerYouTubeIDs` lists them all (scenes are taken from their frames).
    public var trailerYouTubeID: String?
    public var trailerYouTubeIDs: [String]
    /// "United States", "France, Belgium".
    public var country: String?
    /// "Won 1 Oscar. 44 wins & 148 nominations total".
    public var awards: String?
    public var released: Date?
    public init(title: WatchTitle, episodes: [WatchEpisode] = [], cast: [String] = [], directors: [String] = [],
                writers: [String] = [], trailerYouTubeID: String? = nil, trailerYouTubeIDs: [String] = [],
                country: String? = nil, awards: String? = nil, released: Date? = nil) {
        self.title = title; self.episodes = episodes; self.cast = cast; self.directors = directors
        self.writers = writers
        self.trailerYouTubeID = trailerYouTubeID ?? trailerYouTubeIDs.first
        self.trailerYouTubeIDs = trailerYouTubeIDs.isEmpty ? (trailerYouTubeID.map { [$0] } ?? []) : trailerYouTubeIDs
        self.country = country; self.awards = awards; self.released = released
    }

    /// Stills from the trailers: YouTube's frames at a quarter, half and three quarters
    /// of each (1280×720), for the title page's Scenes row.
    public var sceneURLs: [URL] {
        trailerYouTubeIDs.prefix(3).flatMap { id in
            (1...3).compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/maxres\($0).jpg") }
        }
    }
    /// Season numbers, specials (0) last.
    public var seasons: [Int] {
        let all = Set(episodes.map(\.season))
        return all.filter { $0 > 0 }.sorted() + (all.contains(0) ? [0] : [])
    }
}

/// What MacLC reads in a stream's name and description (MacLCStreamFacts).
public struct WatchStreamFacts: Hashable, Sendable {
    public enum Verdict: Int, Sendable, Comparable {
        case unknown, poor, okay, good, great
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    public enum Health: Int, Sendable { case unknown, none, weak, fair, good, excellent }
    /// "4K", "1080p", "720p", "SD"; nil when unknown.
    public var resolution: String?
    /// "Dolby Vision", "HDR10+", "HDR10", "HDR", "HLG"; nil for SDR or unknown.
    public var dynamicRange: String?
    /// "HEVC", "AVC", "AV1".
    public var videoCodec: String?
    /// "Remux", "Blu-ray", "WEB-DL", "WEBRip", "HDTV", "DVD", "Screener", "Telesync", "Cam".
    public var source: String?
    /// "Dolby Atmos", "DTS-HD MA 7.1", "AAC 2.0".
    public var audio: [String]
    /// Spoken languages in the viewer's language ("English", "French").
    public var languages: [String]
    public var subtitleLanguages: [String]
    public var sizeBytes: Int64
    /// -1 when unknown.
    public var seeders: Int
    public var provider: String?
    public var verdict: Verdict
    public var health: Health
    /// One plain sentence: "Great picture, plays smoothly."
    public var summary: String?
    public init(resolution: String? = nil, dynamicRange: String? = nil, videoCodec: String? = nil,
                source: String? = nil, audio: [String] = [], languages: [String] = [],
                subtitleLanguages: [String] = [], sizeBytes: Int64 = 0, seeders: Int = -1,
                provider: String? = nil, verdict: Verdict = .unknown, health: Health = .unknown,
                summary: String? = nil) {
        self.resolution = resolution; self.dynamicRange = dynamicRange; self.videoCodec = videoCodec
        self.source = source; self.audio = audio; self.languages = languages
        self.subtitleLanguages = subtitleLanguages; self.sizeBytes = sizeBytes; self.seeders = seeders
        self.provider = provider; self.verdict = verdict; self.health = health; self.summary = summary
    }
}

/// One way to play a title, offered by a stream add-on.
public struct WatchStream: Identifiable, Hashable, Sendable {
    public var id: String
    public var addonName: String
    /// First line of the add-on's name ("Torrentio 4K").
    public var headline: String
    /// The add-on's description, as given.
    public var details: String?
    public var filename: String?
    public var isTorrent: Bool
    /// False when this platform cannot play it (a torrent without the BitTorrent module).
    public var isPlayable: Bool
    public var facts: WatchStreamFacts
    /// The address the player opens (http(s), magnet, ...).
    public var mrl: String
    public init(id: String, addonName: String, headline: String, details: String? = nil, filename: String? = nil,
                isTorrent: Bool = false, isPlayable: Bool = true, facts: WatchStreamFacts = .init(), mrl: String) {
        self.id = id; self.addonName = addonName; self.headline = headline; self.details = details
        self.filename = filename; self.isTorrent = isTorrent; self.isPlayable = isPlayable
        self.facts = facts; self.mrl = mrl
    }
}

/// Streams of one add-on, or its error.
public struct WatchStreamGroup: Identifiable, Hashable, Sendable {
    public var id: String { addonName }
    public var addonName: String
    public var streams: [WatchStream]
    public var error: String?
    public init(addonName: String, streams: [WatchStream], error: String? = nil) {
        self.addonName = addonName; self.streams = streams; self.error = error
    }
}

/// Where a title was left.
public struct WatchProgress: Hashable, Sendable {
    public var videoID: String
    public var season: Int
    public var episode: Int
    public var episodeName: String?
    /// Seconds.
    public var position: Double
    public var duration: Double
    public var isWatched: Bool
    public var lastPlayed: Date
    public init(videoID: String, season: Int = 0, episode: Int = 0, episodeName: String? = nil,
                position: Double, duration: Double, isWatched: Bool = false, lastPlayed: Date = .now) {
        self.videoID = videoID; self.season = season; self.episode = episode; self.episodeName = episodeName
        self.position = position; self.duration = duration; self.isWatched = isWatched
        self.lastPlayed = lastPlayed
    }
    public var fraction: Double { duration > 0 ? min(1, position / duration) : 0 }
    public var remaining: Double { max(0, duration - position) }
}

/// What "Resume" / "Next up" plays for a title in Continue Watching.
public struct WatchResume: Hashable, Sendable {
    public enum Kind: Sendable { case resume, nextUp }
    public var kind: Kind
    public var videoID: String
    public var season: Int
    public var episode: Int
    public var episodeName: String?
    public var progress: WatchProgress?
    /// "S2, E4 · 23 min left", "Next: S2, E5".
    public var detailText: String
    public init(kind: Kind, videoID: String, season: Int = 0, episode: Int = 0, episodeName: String? = nil,
                progress: WatchProgress? = nil, detailText: String) {
        self.kind = kind; self.videoID = videoID; self.season = season; self.episode = episode
        self.episodeName = episodeName; self.progress = progress; self.detailText = detailText
    }
}

/// A title in the viewer's own library (history, favourite or both).
public struct WatchEntry: Identifiable, Hashable, Sendable {
    public var id: String { title.id }
    public var title: WatchTitle
    public var isFavorite: Bool
    public var favoriteDate: Date?
    public var lastPlayed: Date?
    /// Per video, newest first.
    public var progress: [WatchProgress]
    public var isWatched: Bool
    /// Of the latest video, 0...1.
    public var fraction: Double
    public var watchedEpisodeCount: Int
    public var resume: WatchResume?
    public init(title: WatchTitle, isFavorite: Bool = false, favoriteDate: Date? = nil, lastPlayed: Date? = nil,
                progress: [WatchProgress] = [], isWatched: Bool = false, fraction: Double = 0,
                watchedEpisodeCount: Int = 0, resume: WatchResume? = nil) {
        self.title = title; self.isFavorite = isFavorite; self.favoriteDate = favoriteDate
        self.lastPlayed = lastPlayed; self.progress = progress; self.isWatched = isWatched
        self.fraction = fraction; self.watchedEpisodeCount = watchedEpisodeCount; self.resume = resume
    }
    public func progress(for videoID: String) -> WatchProgress? { progress.first { $0.videoID == videoID } }
}

/// One editorial collection of The Edit ("Animated Films for Adults").
public struct WatchCollection: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    /// Eyebrow: "DIRECTOR", "THEME", "MOOD"...
    public var kind: String
    public var symbolName: String
    /// A system colour name: "orange", "indigo", "teal"...
    public var tintName: String
    public var sourceURL: URL?
    /// nil (both), "movie" or "series".
    public var mediaType: WatchMediaType?
    public var entryCount: Int
    public init(id: String, title: String, subtitle: String, kind: String, symbolName: String, tintName: String,
                sourceURL: URL? = nil, mediaType: WatchMediaType? = nil, entryCount: Int = 0) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.kind = kind
        self.symbolName = symbolName; self.tintName = tintName; self.sourceURL = sourceURL
        self.mediaType = mediaType; self.entryCount = entryCount
    }
}

/// A streaming service the services add-on can list ("Netflix").
public struct WatchService: Identifiable, Hashable, Sendable {
    public var id: String { code }
    /// "nfx", "atp", "dnp"...
    public var code: String
    public var name: String
    public var types: [WatchMediaType]
    public init(code: String, name: String, types: [WatchMediaType] = ["movie", "series"]) {
        self.code = code; self.name = name; self.types = types
    }
}

/// An error worded for people.
public struct WatchError: LocalizedError, Hashable, Sendable {
    public var title: String
    public var detail: String
    public init(title: String, detail: String) { self.title = title; self.detail = detail }
    public var errorDescription: String? { title }
    public var recoverySuggestion: String? { detail }
}

public protocol WatchBackend: AnyObject {
    /// Writes catalogs, services and the library into the store now and
    /// whenever they change (add-ons installed, a title played...).
    func attach(_ store: WatchStore)

    // Browsing
    /// One page of a catalog (skip = titles already shown).
    func titles(in catalog: WatchCatalog, genre: String?, skip: Int) async throws -> [WatchTitle]
    /// Every installed add-on with search, per catalog.
    func search(_ query: String) async -> [WatchSearchSection]
    func meta(for title: WatchTitle) async throws -> WatchMeta
    /// "More Like This": titles of the first genre, without this one.
    func related(to title: WatchTitle) async -> [WatchTitle]

    // Playing
    /// Every stream add-on's answer, each group as soon as it arrives.
    func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup>
    /// Plays the stream, records progress for the title and episode, and
    /// seeks to `resumeAt` seconds once playing.
    func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double?)
    /// Plays the stream the entry was last played with, at its position;
    /// false when there is none to replay (then show the title page).
    func resume(_ entry: WatchEntry) -> Bool
    func playTrailer(youTubeID: String, title: WatchTitle)

    // Library
    func setFavorite(_ title: WatchTitle, _ favorite: Bool)
    /// Episodes empty: the whole title (a movie, or every episode known).
    func markWatched(_ title: WatchTitle, episodes: [WatchEpisode], _ watched: Bool)
    func removeFromHistory(_ title: WatchTitle)
    func clearHistory()

    // Discovery
    /// Three collections for the period containing `date`, of that type (nil: any).
    func edit(for type: WatchMediaType?, date: Date) -> [WatchCollection]
    func nextEditDate(after date: Date) -> Date
    /// Matches the collection's entries to catalog titles (cached).
    func titles(in collection: WatchCollection) async -> [WatchTitle]
    /// Genres of the section's "top" catalog (nil: movie genres).
    func genres(for type: WatchMediaType?) -> [String]
    func symbolName(forGenre genre: String) -> String
    /// The services add-on's catalog of a service for a type, if active.
    func catalog(for service: WatchService, type: WatchMediaType) -> WatchCatalog?
    /// Installs or reconfigures the services add-on for these codes.
    func setServices(_ codes: [String], country: String)
}

@Observable
public final class WatchStore {
    /// Every title catalog of the installed add-ons, in add-on order.
    public var catalogs: [WatchCatalog] = []
    /// No add-on provides streams: titles can be browsed but not played.
    public var hasStreamSource = true
    /// Services of the services add-on (empty: not installed).
    public var activeServices: [WatchService] = []
    public var knownServices: [WatchService] = []
    /// Two-letter country the services add-on was set up for.
    public var servicesCountry = "US"
    /// Library, kept current by the backend.
    public var entries: [String: WatchEntry] = [:]
    public var continueWatching: [WatchEntry] = []
    public var favorites: [WatchEntry] = []
    public var history: [WatchEntry] = []
    /// A title to open (a link, Spotlight, a notification): the Watch screen pushes it.
    public var pendingTitle: WatchTitle?

    @ObservationIgnored public let backend: any WatchBackend

    public init(backend: any WatchBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func entry(for title: WatchTitle) -> WatchEntry? { entries[title.id] }
    public func isFavorite(_ title: WatchTitle) -> Bool { entries[title.id]?.isFavorite ?? false }

    /// Catalogs shown as shelves for a section (nil type: Home, every type).
    public func shelfCatalogs(for type: WatchMediaType?) -> [WatchCatalog] {
        catalogs.filter { !$0.isServiceCatalog && !$0.requiresGenre && (type == nil || $0.type == type) }
    }
    /// The "top" catalog of a type, from the primary add-on first.
    public func topCatalog(for type: WatchMediaType) -> WatchCatalog? {
        let top = catalogs.filter { $0.type == type && $0.isTop && !$0.isServiceCatalog }
        return top.first(where: \.isPrimaryAddon) ?? top.first
    }

    public func titles(in catalog: WatchCatalog, genre: String? = nil, skip: Int = 0) async throws -> [WatchTitle] {
        try await backend.titles(in: catalog, genre: genre, skip: skip)
    }
    public func search(_ query: String) async -> [WatchSearchSection] { await backend.search(query) }
    public func meta(for title: WatchTitle) async throws -> WatchMeta { try await backend.meta(for: title) }
    public func related(to title: WatchTitle) async -> [WatchTitle] { await backend.related(to: title) }
    public func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup> {
        backend.streams(for: title, episode: episode)
    }
    public func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double? = nil) {
        backend.play(stream, title: title, episode: episode, resumeAt: resumeAt)
    }
    public func resume(_ entry: WatchEntry) -> Bool { backend.resume(entry) }
    public func playTrailer(youTubeID: String, title: WatchTitle) { backend.playTrailer(youTubeID: youTubeID, title: title) }
    public func setFavorite(_ title: WatchTitle, _ favorite: Bool) { backend.setFavorite(title, favorite) }
    public func toggleFavorite(_ title: WatchTitle) { backend.setFavorite(title, !isFavorite(title)) }
    public func markWatched(_ title: WatchTitle, episodes: [WatchEpisode] = [], _ watched: Bool) {
        backend.markWatched(title, episodes: episodes, watched)
    }
    public func removeFromHistory(_ title: WatchTitle) { backend.removeFromHistory(title) }
    public func clearHistory() { backend.clearHistory() }
    public func edit(for type: WatchMediaType?, date: Date = .now) -> [WatchCollection] { backend.edit(for: type, date: date) }
    public func nextEditDate(after date: Date = .now) -> Date { backend.nextEditDate(after: date) }
    public func titles(in collection: WatchCollection) async -> [WatchTitle] { await backend.titles(in: collection) }
    public func genres(for type: WatchMediaType?) -> [String] { backend.genres(for: type) }
    public func symbolName(forGenre genre: String) -> String { backend.symbolName(forGenre: genre) }
    public func catalog(for service: WatchService, type: WatchMediaType) -> WatchCatalog? {
        backend.catalog(for: service, type: type)
    }
    public func setServices(_ codes: [String], country: String) { backend.setServices(codes, country: country) }
}
