/*****************************************************************************
 * MacLCShowViews.swift: shows, seasons, episodes and video groups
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

/* Replaces VLCLibraryShowsDataSource, MacLCLibraryShowsViewController,
 * MacLCShowDetailViewController, MacLCDetailHeaderView,
 * VLCLibraryCollectionViewMediaItemListSupplementaryDetailView (+ .xib),
 * VLCLibraryHeaderView and VLCLibraryHeaderCell for video shows and groups.
 * Also defines VideoLibraryBackend / VideoLibraryStore for movies, show
 * seasons and extended video metadata not yet carried by LibraryStore. */

import Foundation
import Observation
import SwiftUI

// MARK: - Navigation Routes

/// Destinations pushed within the Videos, Shows and Movies navigation stacks.
public enum MacLCVideoRoute: Hashable, Sendable {
    case video(MediaItem)
    case show(MediaGroup)
    case season(show: MediaGroup, season: MediaGroup)
    case group(MediaGroup)
    case recents
}

// MARK: - Supplementary Video Store & Backend

/// Extended metadata for one video item (summary, credits, rating, last played
/// date, format badges and episode numbering), matching the detail fields of
/// VLCLibraryCollectionViewMediaItemSupplementaryDetailView and MacLCMediaFormat.
public struct VideoDetails: Hashable, Sendable {
    public var summary: String?
    public var director: String?
    public var actors: String?
    public var copyright: String?
    public var labels: [String]
    /// 0...5 stars; 0 means unrated.
    public var rating: Int
    public var lastPlayedDate: Date?
    public var formatBadges: [String]
    public var seasonNumber: Int?
    public var episodeNumber: Int?

    public init(summary: String? = nil, director: String? = nil, actors: String? = nil,
                copyright: String? = nil, labels: [String] = [], rating: Int = 0,
                lastPlayedDate: Date? = nil, formatBadges: [String] = [],
                seasonNumber: Int? = nil, episodeNumber: Int? = nil) {
        self.summary = summary
        self.director = director
        self.actors = actors
        self.copyright = copyright
        self.labels = labels
        self.rating = rating
        self.lastPlayedDate = lastPlayedDate
        self.formatBadges = formatBadges
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
    }
}

/// Engine bridge for video-specific data not yet exposed by LibraryBackend:
/// the Movies subset, show seasons, and per-video extended metadata.
public protocol VideoLibraryBackend: AnyObject {
    func attach(_ store: VideoLibraryStore)
    func refreshVideoLibrary()
    func seasons(of show: MediaGroup) async -> [MediaGroup]
    func details(for item: MediaItem) -> VideoDetails?
    func setRating(_ rating: Int, for item: MediaItem)
}

@Observable
public final class VideoLibraryStore {
    public var movies: [MediaItem] = []
    public var detailsByID: [String: VideoDetails] = [:]

    @ObservationIgnored let backend: any VideoLibraryBackend

    public init(backend: any VideoLibraryBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func refresh() { backend.refreshVideoLibrary() }
    public func seasons(of show: MediaGroup) async -> [MediaGroup] { await backend.seasons(of: show) }

    public func details(for item: MediaItem) -> VideoDetails? {
        detailsByID[item.id] ?? backend.details(for: item)
    }

    public func setRating(_ rating: Int, for item: MediaItem) {
        let clamped = min(max(rating, 0), 5)
        var current = details(for: item) ?? VideoDetails()
        current.rating = clamped
        detailsByID[item.id] = current
        backend.setRating(clamped, for: item)
    }
}

// MARK: - Demo Backend Support

private final class WeakVideoLibraryStoreBox {
    weak var store: VideoLibraryStore?
    init(_ store: VideoLibraryStore) { self.store = store }
}

private var demoVideoLibraryStores: [ObjectIdentifier: WeakVideoLibraryStoreBox] = [:]
private var demoVideoRatings: [String: Int] = [:]

extension MacLCDemoBackend: VideoLibraryBackend {
    static let sampleMovies: [MediaItem] = [
        MediaItem(id: "movie-1", title: "Alpine Crossing", subtitle: "Movies",
                  url: URL(string: "file:///Movies/Alpine%20Crossing%20(2024).mkv"), kind: .video,
                  duration: .seconds(7_320), progress: 0.38, playCount: 1,
                  addedDate: Date(timeIntervalSince1970: 1_790_500_000), year: 2024, isFavorite: true),
        MediaItem(id: "movie-2", title: "Midnight Harbour", subtitle: "Movies",
                  url: URL(string: "file:///Movies/Midnight%20Harbour%20(2023).mp4"), kind: .video,
                  duration: .seconds(6_480), progress: 1.0, playCount: 2,
                  addedDate: Date(timeIntervalSince1970: 1_790_200_000), year: 2023),
        MediaItem(id: "movie-3", title: "The Last Lighthouse", subtitle: "Movies",
                  url: URL(string: "file:///Movies/The%20Last%20Lighthouse%20(2025).mkv"), kind: .video,
                  duration: .seconds(6_900), progress: nil, playCount: 0,
                  addedDate: Date(timeIntervalSince1970: 1_790_900_000), year: 2025),
        MediaItem(id: "movie-4", title: "Northern Lights", subtitle: "Movies",
                  url: URL(string: "file:///Movies/Northern%20Lights%20(2022).mkv"), kind: .video,
                  duration: .seconds(5_820), progress: 0.72, playCount: 1,
                  addedDate: Date(timeIntervalSince1970: 1_789_800_000), year: 2022, isFavorite: true),
        MediaItem(id: "movie-5", title: "Glass Observatory", subtitle: "Movies",
                  url: URL(string: "file:///Movies/Glass%20Observatory%20(2021).mov"), kind: .video,
                  duration: .seconds(6_150), progress: nil, playCount: 0,
                  addedDate: Date(timeIntervalSince1970: 1_789_100_000), year: 2021),
        MediaItem(id: "movie-6", title: "Solstice Drift", subtitle: "Movies",
                  url: URL(string: "file:///Movies/Solstice%20Drift%20(2026).mkv"), kind: .video,
                  duration: .seconds(7_680), progress: nil, playCount: 0,
                  addedDate: Date(timeIntervalSince1970: 1_791_200_000), year: 2026),
    ]

    static let sampleVideoGroups: [MediaGroup] = [
        MediaGroup(id: "vgroup-1", kind: .videoGroup, title: "Documentaries", subtitle: "4 videos",
                   itemCount: 4, duration: .seconds(22_200), year: 2024),
        MediaGroup(id: "vgroup-2", kind: .videoGroup, title: "Travel Reels", subtitle: "6 videos",
                   itemCount: 6, duration: .seconds(33_600), year: 2025),
    ]

    public func attach(_ store: VideoLibraryStore) {
        demoVideoLibraryStores[ObjectIdentifier(self)] = WeakVideoLibraryStoreBox(store)
        refreshVideoLibrary(store)
    }

    public func refreshVideoLibrary() {
        if let store = demoVideoLibraryStores[ObjectIdentifier(self)]?.store {
            refreshVideoLibrary(store)
        }
    }

    private func refreshVideoLibrary(_ store: VideoLibraryStore) {
        store.movies = Self.sampleMovies
        var details: [String: VideoDetails] = [:]
        for (idx, movie) in Self.sampleMovies.enumerated() {
            details[movie.id] = makeDemoDetails(for: movie, index: idx)
        }
        for (idx, video) in Self.videos.enumerated() {
            details[video.id] = makeDemoDetails(for: video, index: idx)
        }
        store.detailsByID = details
    }

    public func seasons(of show: MediaGroup) async -> [MediaGroup] {
        [
            MediaGroup(id: "\(show.id)-s1", kind: .season, title: "Season 1", subtitle: "6 episodes",
                       itemCount: 6, duration: .seconds(16_200), year: 2024),
            MediaGroup(id: "\(show.id)-s2", kind: .season, title: "Season 2", subtitle: "6 episodes",
                       itemCount: 6, duration: .seconds(16_800), year: 2025),
        ]
    }

    public func details(for item: MediaItem) -> VideoDetails? {
        let index = Int(item.id.split(separator: "-").last ?? "") ?? 1
        return makeDemoDetails(for: item, index: index)
    }

    public func setRating(_ rating: Int, for item: MediaItem) {
        demoVideoRatings[item.id] = rating
    }

    private func makeDemoDetails(for item: MediaItem, index: Int) -> VideoDetails {
        let badges: [String] = switch index % 3 {
        case 0: ["4K", "Dolby Vision"]
        case 1: ["4K", "HDR10"]
        default: ["HD"]
        }
        let seasonNumber = index <= 6 ? 1 : 2
        let episodeNumber = ((index - 1) % 6) + 1
        let storedRating = demoVideoRatings[item.id] ?? ((index % 5) + 1)
        let lastPlayed: Date? = item.progress != nil
            ? Date(timeIntervalSince1970: 1_791_000_000 - Double(index) * 43_200)
            : nil
        return VideoDetails(
            summary: "Captured in high dynamic range across coastal towns and mountain passes, following a quiet journey from dusk to dawn.",
            director: index % 2 == 0 ? "Clara Lindqvist" : "Tomasz Kowalski",
            actors: "Nadia Benali, Henrik Solberg, Maya Sato",
            copyright: "2026 Hazen Studio Sample Media",
            labels: index % 2 == 0 ? ["Cinema", "HDR"] : ["Archive"],
            rating: storedRating,
            lastPlayedDate: lastPlayed,
            formatBadges: badges,
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber
        )
    }
}

// MARK: - Group Header Bar (VLCLibraryHeaderView)

/// Compact floating header bar with title, detail count, and Play / Queue actions
/// (replaces VLCLibraryHeaderView / VLCLibraryHeaderCell).
struct MacLCGroupHeaderBar: View {
    var title: String
    var detail: String?
    var playTitle: String = String(localized: "Play")
    var onPlay: () -> Void
    var onQueue: () -> Void
    var disabled: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: onPlay) {
                        Label(playTitle, systemImage: "play.fill")
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(disabled)

                    Button(action: onQueue) {
                        Label("Queue", systemImage: "text.append")
                    }
                    .maclcGlassButton()
                    .disabled(disabled)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .maclcGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, MacLCMetrics.sideInset)
    }
}

// MARK: - Show Detail View (Show -> Seasons -> Episodes)

/// Detail page for a TV show: 16:9 hero header with smart Play/Resume button,
/// navigable Seasons list (Show -> Seasons -> Episodes via navigationDestination),
/// inline season picker, and episode list.
public struct MacLCShowDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(VideoLibraryStore.self) private var videoLibrary: VideoLibraryStore?
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var show: MediaGroup

    @State private var episodes: [MediaItem] = []
    @State private var seasons: [MediaGroup] = []
    @State private var selectedSeasonID: String?
    @State private var isLoading = true
    @State private var showingNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var playlistTargets: [MediaItem] = []

    public init(show: MediaGroup) {
        self.show = show
    }

    private var isCompact: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    private var selectedSeasonGroup: MediaGroup? {
        if let selectedSeasonID,
           let match = seasons.first(where: { $0.id == selectedSeasonID }) {
            return match
        }
        return seasons.first
    }

    private func seasonNumber(from group: MediaGroup) -> Int? {
        let titleLower = group.title.lowercased()
        if titleLower.contains("special") {
            return 0
        }
        for candidate in [group.title, group.id] {
            let lowered = candidate.lowercased()
            if let range = lowered.range(of: #"(?:season[\s_-]*|-s)(\d+)"#, options: .regularExpression) {
                let digits = lowered[range].reversed().prefix(while: \.isNumber).reversed()
                if let parsed = Int(String(digits)) {
                    return parsed
                }
            }
        }
        return nil
    }

    private var seasonEpisodes: [MediaItem] {
        guard seasons.count > 1, let activeSeason = selectedSeasonGroup else { return episodes }
        let targetSeason = seasonNumber(from: activeSeason)
            ?? (seasons.firstIndex(where: { $0.id == activeSeason.id }).map { $0 + 1 } ?? 1)
        let matched = episodes.enumerated().compactMap { offset, item -> MediaItem? in
            let itemSeason = resolvedSeasonNumber(for: item, index: offset)
            return itemSeason == targetSeason ? item : nil
        }
        return matched.isEmpty ? episodes : matched
    }

    private var visibleEpisodes: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return seasonEpisodes }
        return seasonEpisodes.filter { item in
            item.title.localizedCaseInsensitiveContains(query)
            || (item.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    /// Picks the episode to resume or play next, matching
    /// MacLCShowDetailViewController.indexOfNextEpisodeResuming:.
    private var nextEpisodeTarget: (index: Int, resuming: Bool)? {
        guard !episodes.isEmpty else { return nil }
        if let idx = episodes.firstIndex(where: { item in
            guard let progress = item.progress else { return false }
            return progress > 0.02 && progress < 0.95
        }) {
            return (idx, true)
        }
        if let idx = episodes.firstIndex(where: { $0.playCount == 0 && $0.progress != 1 }) {
            return (idx, false)
        }
        return (0, false)
    }

    private var primaryPlayTitle: String {
        guard let target = nextEpisodeTarget else { return String(localized: "Play") }
        let episode = episodes[target.index]
        let seasonNum = resolvedSeasonNumber(for: episode, index: target.index)
        let episodeNum = resolvedEpisodeNumber(for: episode, index: target.index)
        let code = "S\(seasonNum) E\(episodeNum)"
        return target.resuming ? String(localized: "Resume \(code)") : String(localized: "Play \(code)")
    }

    private var summaryDetailLine: String {
        var parts: [String] = []
        if seasons.count > 1 {
            parts.append(String(localized: "\(seasons.count) seasons"))
        } else if seasons.count == 1 {
            parts.append(String(localized: "1 season"))
        }
        let epCount = episodes.isEmpty ? show.itemCount : episodes.count
        if epCount > 0 {
            parts.append(epCount == 1 ? String(localized: "1 episode") : String(localized: "\(epCount) episodes"))
        }
        let totalDuration = episodes.compactMap(\.duration).reduce(.zero, +)
        if totalDuration > .zero {
            parts.append(totalDuration.clock)
        } else if let showDuration = show.duration, showDuration > .zero {
            parts.append(showDuration.clock)
        }
        return parts.joined(separator: " · ")
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection

                if isLoading {
                    ProgressView("Loading episodes…")
                        .frame(maxWidth: .infinity, minHeight: 140)
                } else if episodes.isEmpty {
                    ContentUnavailableView("No episodes", systemImage: "tv",
                                           description: Text("Episodes for this show will appear here."))
                        .padding(.top, 24)
                } else {
                    if seasons.count > 1 {
                        seasonsSection
                    }
                    episodesSection
                }
            }
            .padding(.vertical, 20)
        }
        .navigationTitle(show.title)
        .task(id: show.id) {
            await loadShowContents()
        }
        .refreshable {
            library.refresh()
            videoLibrary?.refresh()
            await loadShowContents()
        }
        .alert("New playlist", isPresented: $showingNewPlaylist) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
            Button("Create") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                library.createPlaylist(named: name.isEmpty ? "New playlist" : name, with: playlistTargets)
                newPlaylistName = ""
                playlistTargets = []
            }
        }
    }

    // MARK: Header

    private var headerSection: some View {
        Group {
            if isCompact {
                VStack(alignment: .leading, spacing: 16) {
                    headerArtwork.frame(maxWidth: .infinity)
                    headerInfo
                }
            } else {
                HStack(alignment: .center, spacing: 24) {
                    headerArtwork.frame(width: 300)
                    headerInfo
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, MacLCMetrics.sideInset)
    }

    private var headerArtwork: some View {
        MacLCArtwork(url: show.artworkURL, symbol: "tv")
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }

    private var headerInfo: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(show.title)
                .font(.title.bold())
                .lineLimit(2)

            if !summaryDetailLine.isEmpty {
                Text(summaryDetailLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            MacLCGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        if let target = nextEpisodeTarget {
                            app.play(episodes, startAt: target.index)
                        }
                    } label: {
                        Label(primaryPlayTitle, systemImage: "play.fill")
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(episodes.isEmpty)
                    .keyboardShortcut(.return, modifiers: [])

                    Button {
                        app.play(episodes.shuffled())
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .maclcGlassButton()
                    .disabled(episodes.isEmpty)

                    Menu {
                        Button { app.play(episodes) } label: {
                            Label("Play all", systemImage: "play")
                        }
                        Button { app.queue.enqueue(episodes, next: true) } label: {
                            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button { app.queue.enqueue(episodes) } label: {
                            Label("Add to play queue", systemImage: "text.append")
                        }
                        Divider()
                        Menu {
                            Button("New playlist…") {
                                playlistTargets = episodes
                                newPlaylistName = show.title
                                showingNewPlaylist = true
                            }
                            ForEach(library.playlists) { playlist in
                                Button(playlist.title) { library.add(episodes, toPlaylist: playlist) }
                            }
                        } label: {
                            Label("Add to playlist", systemImage: "music.note.list")
                        }
                        Divider()
                        Button {
                            for ep in episodes { library.markWatched(ep, true) }
                        } label: {
                            Label("Mark all watched", systemImage: "eye")
                        }
                        Button {
                            for ep in episodes { library.markWatched(ep, false) }
                        } label: {
                            Label("Mark all unwatched", systemImage: "eye.slash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .maclcHitTarget()
                    }
                    .menuIndicator(.hidden)
                    .maclcGlassButton()
                    .accessibilityLabel("More options")
                    .disabled(episodes.isEmpty)
                }
            }
            .padding(.top, 6)
        }
    }

    // MARK: Seasons (Show -> Seasons -> Episodes)

    private var seasonsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Seasons")
                .font(.title2.bold())
                .padding(.horizontal, MacLCMetrics.sideInset)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(seasons) { season in
                        NavigationLink(value: MacLCVideoRoute.season(show: show, season: season)) {
                            MacLCGroupCard(group: season)
                                .frame(width: 170)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                Task {
                                    let items = await library.items(in: season)
                                    app.play(items.isEmpty ? episodes : items)
                                }
                            } label: {
                                Label("Play season", systemImage: "play")
                            }
                            Button {
                                Task {
                                    let items = await library.items(in: season)
                                    app.queue.enqueue(items.isEmpty ? episodes : items)
                                }
                            } label: {
                                Label("Add to play queue", systemImage: "text.append")
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, MacLCMetrics.sideInset)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    // MARK: Episodes

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Episodes")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                if seasons.count > 1 {
                    Picker("Season", selection: Binding(
                        get: { selectedSeasonID ?? seasons.first?.id ?? "" },
                        set: { selectedSeasonID = $0 }
                    )) {
                        ForEach(seasons) { season in
                            Text(season.title).tag(season.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .maclcGlassButton()
                    .accessibilityLabel("Season")
                }

                Spacer()

                if let activeSeason = seasons.first(where: { $0.id == (selectedSeasonID ?? seasons.first?.id) }),
                   seasons.count > 1 {
                    NavigationLink(value: MacLCVideoRoute.season(show: show, season: activeSeason)) {
                        Label("Open season", systemImage: "chevron.right")
                            .labelStyle(.titleAndIcon)
                            .font(.callout)
                    }
                }
            }
            .padding(.horizontal, MacLCMetrics.sideInset)

            if visibleEpisodes.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(visibleEpisodes.enumerated()), id: \.element.id) { index, episode in
                        MacLCEpisodeRow(
                            item: episode,
                            episodeNumber: resolvedEpisodeNumber(for: episode, index: index),
                            onPlay: { app.play(visibleEpisodes, startAt: index) }
                        )
                        if index < visibleEpisodes.count - 1 {
                            Divider()
                                .padding(.leading, MacLCMetrics.sideInset + 84)
                        }
                    }
                }
            }
        }
    }

    // MARK: Loading & Helpers

    private func loadShowContents() async {
        isLoading = true
        async let fetchedEpisodes = library.items(in: show)
        let fetchedSeasons: [MediaGroup]
        if let videoLibrary {
            fetchedSeasons = await videoLibrary.seasons(of: show)
        } else {
            fetchedSeasons = []
        }
        let loadedEpisodes = await fetchedEpisodes
        episodes = loadedEpisodes

        if !fetchedSeasons.isEmpty {
            seasons = fetchedSeasons
        } else {
            seasons = deriveSeasons(from: loadedEpisodes)
        }
        if selectedSeasonID == nil || !seasons.contains(where: { $0.id == selectedSeasonID }) {
            selectedSeasonID = seasons.first?.id
        }
        isLoading = false
    }

    private func deriveSeasons(from items: [MediaItem]) -> [MediaGroup] {
        guard !items.isEmpty else { return [] }
        let grouped = Dictionary(grouping: items.enumerated()) { offset, item in
            resolvedSeasonNumber(for: item, index: offset)
        }
        let sortedNumbers = grouped.keys.sorted()
        return sortedNumbers.map { number in
            let members = grouped[number]?.map(\.element) ?? []
            let total = members.compactMap(\.duration).reduce(.zero, +)
            return MediaGroup(
                id: "\(show.id)-season-\(number)",
                kind: .season,
                title: number > 0 ? String(localized: "Season \(number)") : String(localized: "Episodes"),
                subtitle: members.count == 1 ? String(localized: "1 episode") : String(localized: "\(members.count) episodes"),
                artworkURL: members.first?.artworkURL ?? show.artworkURL,
                itemCount: members.count,
                duration: total > .zero ? total : nil,
                year: members.compactMap(\.year).min()
            )
        }
    }

    private func resolvedSeasonNumber(for item: MediaItem, index: Int) -> Int {
        if let detailSeason = videoLibrary?.details(for: item)?.seasonNumber, detailSeason >= 0 {
            return detailSeason
        }
        let candidates = [item.subtitle, item.title, item.url?.path(percentEncoded: false)].compactMap { $0 }
        for text in candidates {
            let lowered = text.lowercased()
            if let range = lowered.range(of: "season ") {
                let digits = lowered[range.upperBound...].prefix(while: \.isNumber)
                if let parsed = Int(digits) { return parsed }
            }
            if let range = lowered.range(of: #"s(\d{1,2})\s*e\d{1,3}"#, options: .regularExpression) {
                let digits = lowered[range].dropFirst().prefix(while: \.isNumber)
                if let parsed = Int(digits) { return parsed }
            }
            if lowered.contains("/specials/") || lowered == "specials" {
                return 0
            }
        }
        return 1
    }

    private func resolvedEpisodeNumber(for item: MediaItem, index: Int) -> Int {
        if let detailEp = videoLibrary?.details(for: item)?.episodeNumber, detailEp > 0 {
            return detailEp
        }
        if let track = item.trackNumber, track > 0 {
            return track
        }
        return index + 1
    }
}

// MARK: - Season Detail View (Show -> Season -> Episodes)

/// Dedicated page for a single season of a show, reached via navigationDestination.
/// Loads its episodes asynchronously with `library.items(in:)`.
public struct MacLCSeasonDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var show: MediaGroup
    var season: MediaGroup

    @State private var episodes: [MediaItem] = []
    @State private var isLoading = true

    public init(show: MediaGroup, season: MediaGroup) {
        self.show = show
        self.season = season
    }

    private var visibleEpisodes: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return episodes }
        return episodes.filter { item in
            item.title.localizedCaseInsensitiveContains(query)
            || (item.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var headerDetail: String {
        var parts = [show.title]
        let count = episodes.isEmpty ? season.itemCount : episodes.count
        if count > 0 {
            parts.append(count == 1 ? String(localized: "1 episode") : String(localized: "\(count) episodes"))
        }
        let duration = episodes.compactMap(\.duration).reduce(.zero, +)
        if duration > .zero {
            parts.append(duration.clock)
        } else if let seasonDuration = season.duration, seasonDuration > .zero {
            parts.append(seasonDuration.clock)
        }
        return parts.joined(separator: " · ")
    }

    public var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading season…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if episodes.isEmpty {
                ContentUnavailableView("No episodes", systemImage: "tv",
                                       description: Text("No episodes were found in \(season.title)."))
            } else if visibleEpisodes.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else {
                List {
                    ForEach(Array(visibleEpisodes.enumerated()), id: \.element.id) { index, episode in
                        NavigationLink(value: MacLCVideoRoute.video(episode)) {
                            MacLCEpisodeListRow(
                                item: episode,
                                episodeNumber: episode.trackNumber ?? (index + 1),
                                onPlay: { app.play(visibleEpisodes, startAt: index) }
                            )
                        }
                        .contextMenu {
                            MacLCMediaMenu(items: [episode])
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                app.queue.enqueue([episode], next: true)
                            } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            .tint(.blue)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                library.markWatched(episode, episode.progress != 1)
                            } label: {
                                Label(episode.progress == 1 ? "Unwatched" : "Watched",
                                      systemImage: episode.progress == 1 ? "eye.slash" : "eye")
                            }
                            .tint(.orange)
                        }
                    }
                }
                .safeAreaInset(edge: .top) {
                    MacLCGroupHeaderBar(
                        title: season.title,
                        detail: headerDetail,
                        playTitle: String(localized: "Play season"),
                        onPlay: { app.play(visibleEpisodes) },
                        onQueue: { app.queue.enqueue(visibleEpisodes) },
                        disabled: visibleEpisodes.isEmpty
                    )
                    .padding(.vertical, 8)
                }
            }
        }
        .navigationTitle(season.title)
        .task(id: season.id) {
            await loadEpisodes()
        }
        .refreshable {
            library.refresh()
            await loadEpisodes()
        }
    }

    private func loadEpisodes() async {
        isLoading = true
        let direct = await library.items(in: season)
        if !direct.isEmpty {
            episodes = direct
        } else {
            episodes = await library.items(in: show)
        }
        isLoading = false
    }
}

// MARK: - Video Group Detail View

/// Detail page for a video group (replaces VLCLibraryCollectionViewMediaItemListSupplementaryDetailView
/// for MediaGroup.Kind.videoGroup).
public struct MacLCVideoGroupDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @AppStorage("MacLC.videoGroup.viewMode") private var viewMode: MacLCViewMode = .grid

    var group: MediaGroup

    @State private var items: [MediaItem] = []
    @State private var isLoading = true

    public init(group: MediaGroup) {
        self.group = group
    }

    private var visibleItems: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            item.title.localizedCaseInsensitiveContains(query)
            || (item.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var headerDetail: String {
        var parts: [String] = []
        let count = items.isEmpty ? group.itemCount : items.count
        if count > 0 {
            parts.append(count == 1 ? String(localized: "1 video") : String(localized: "\(count) videos"))
        }
        let duration = items.compactMap(\.duration).reduce(.zero, +)
        if duration > .zero {
            parts.append(duration.clock)
        } else if let groupDuration = group.duration, groupDuration > .zero {
            parts.append(groupDuration.clock)
        }
        return parts.joined(separator: " · ")
    }

    public var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading videos…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                ContentUnavailableView("Empty group", systemImage: "rectangle.3.group",
                                       description: Text("No videos are in this group."))
            } else if visibleItems.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        MacLCGroupHeaderBar(
                            title: group.title,
                            detail: headerDetail,
                            onPlay: { app.play(visibleItems) },
                            onQueue: { app.queue.enqueue(visibleItems) },
                            disabled: visibleItems.isEmpty
                        )
                        MacLCMediaGrid(visibleItems, minWidth: 220) { item in
                            MacLCVideoGridCell(
                                item: item,
                                context: visibleItems,
                                isSelecting: false,
                                isSelected: false,
                                onToggleSelect: {}
                            )
                        }
                    }
                    .padding(.vertical, 16)
                }
            } else {
                List {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        NavigationLink(value: MacLCVideoRoute.video(item)) {
                            HStack(spacing: 12) {
                                MacLCMediaRow(item: item)
                                Button {
                                    app.play(visibleItems, startAt: index)
                                } label: {
                                    Image(systemName: "play.fill")
                                        .maclcHitTarget()
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Play \(item.title)")
                            }
                        }
                        .contextMenu { MacLCMediaMenu(items: [item]) }
                    }
                }
                .safeAreaInset(edge: .top) {
                    MacLCGroupHeaderBar(
                        title: group.title,
                        detail: headerDetail,
                        onPlay: { app.play(visibleItems) },
                        onQueue: { app.queue.enqueue(visibleItems) },
                        disabled: visibleItems.isEmpty
                    )
                    .padding(.vertical, 8)
                }
            }
        }
        .navigationTitle(group.title)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("View mode")
            }
        }
        .task(id: group.id) {
            isLoading = true
            items = await library.items(in: group)
            isLoading = false
        }
        .refreshable {
            library.refresh()
            items = await library.items(in: group)
        }
    }
}

// MARK: - Episode Row Components (VLCLibraryTableCellView)

/// Episode row used inside Show Detail's ScrollView: 16:9 thumbnail with
/// hover/visible play button, episode number, title, progress bar, duration,
/// and link to the episode's detail page.
struct MacLCEpisodeRow: View {
    var item: MediaItem
    var episodeNumber: Int
    var onPlay: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onPlay) {
                ZStack {
                    MacLCArtwork(url: item.artworkURL, symbol: "film", cornerRadius: 8)
                        .frame(width: 96, height: 54)
                        .overlay(alignment: .bottom) {
                            if let progress = item.progress, progress > 0, progress < 1 {
                                ProgressView(value: progress)
                                    .tint(.accentColor)
                                    .padding(.horizontal, 4)
                                    .padding(.bottom, 3)
                            }
                        }
                    Image(systemName: "play.fill")
                        .font(.callout)
                        .padding(8)
                        .maclcGlass(in: Circle())
                        .opacity(hovering ? 1 : 0.85)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play episode \(episodeNumber), \(item.title)")

            NavigationLink(value: MacLCVideoRoute.video(item)) {
                HStack(spacing: 12) {
                    Text("\(episodeNumber)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 24, alignment: .trailing)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if let subtitle = item.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                            }
                            if item.progress == 1 {
                                Label("Watched", systemImage: "checkmark.circle.fill")
                                    .labelStyle(.titleAndIcon)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.secondary)
                            .imageScale(.small)
                            .accessibilityLabel("Favorite")
                    }
                    if let duration = item.duration {
                        Text(duration.clock)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, MacLCMetrics.sideInset)
        .padding(.vertical, 10)
        .onHover { hovering = $0 }
        .maclcHover()
        .contextMenu {
            MacLCMediaMenu(items: [item])
        }
    }
}

/// Episode row inside a SwiftUI List (Season Detail view).
struct MacLCEpisodeListRow: View {
    var item: MediaItem
    var episodeNumber: Int
    var onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("\(episodeNumber)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)

            MacLCArtwork(url: item.artworkURL, symbol: "film", cornerRadius: 6)
                .frame(width: 72, height: 40)
                .overlay(alignment: .bottom) {
                    if let progress = item.progress, progress > 0, progress < 1 {
                        ProgressView(value: progress)
                            .tint(.accentColor)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 2)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if item.progress == 1 {
                    Text("Watched")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let duration = item.duration {
                Text(duration.clock)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .maclcHitTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play \(item.title)")
        }
        .frame(minHeight: MacLCMetrics.hitTarget)
    }
}

// MARK: - Previews

#Preview("Show Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    let show = app.library.shows.first
        ?? MediaGroup(id: "show-1", kind: .show, title: "Sample Show", subtitle: "2 seasons", itemCount: 12)
    NavigationStack {
        MacLCShowDetailView(show: show)
            .navigationDestination(for: MacLCVideoRoute.self) { route in
                MacLCVideoRouteDestination(route: route)
            }
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}

#Preview("Season Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    let show = app.library.shows.first
        ?? MediaGroup(id: "show-1", kind: .show, title: "Sample Show", subtitle: "2 seasons", itemCount: 12)
    let season = MediaGroup(id: "show-1-s1", kind: .season, title: "Season 1", subtitle: "6 episodes", itemCount: 6)
    NavigationStack {
        MacLCSeasonDetailView(show: show, season: season)
            .navigationDestination(for: MacLCVideoRoute.self) { route in
                MacLCVideoRouteDestination(route: route)
            }
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}

#Preview("Video Group Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    let group = MacLCDemoBackend.sampleVideoGroups[0]
    NavigationStack {
        MacLCVideoGroupDetailView(group: group)
            .navigationDestination(for: MacLCVideoRoute.self) { route in
                MacLCVideoRouteDestination(route: route)
            }
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}
