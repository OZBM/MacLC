/*****************************************************************************
 * MacLCPluginExtrasLibrary.swift: the plugin's secondary-screen backends, library half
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

/* MacLCExtrasBackend for the Mac plugin, over the engine (replaces
 * MacLCBasicExtras in MacLCShellHost). This file: music metadata, show
 * seasons and video details, playlist editing, titles, resume prompt, media
 * info and bookmarks. MacLCPluginExtrasTools.swift: open options, effects,
 * messages, convert, errors and HDR telemetry. */

import Foundation
import SwiftUI

final class MacLCPluginExtrasBackend: MacLCExtrasBackend {
    struct Unsupported: LocalizedError {
        var errorDescription: String? { "This isn't available yet." }
    }
    /// State and logic of the tools half (MacLCPluginExtrasTools.swift).
    let tools = MacLCPluginExtrasTools()

    private let bridge = MacLCExtrasLibraryBridge()

    private weak var musicStore: MusicLibraryStore?
    private weak var videoStore: VideoLibraryStore?
    private weak var playlistStore: PlaylistEditingStore?
    private weak var titlesStore: MediaTitlesStore?
    private weak var resumeStore: ResumePromptStore?
    private weak var mediaInfoStore: MediaInfoStore?
    private weak var bookmarksStore: BookmarksStore?

    private var audioMetadataCache: [String: AudioTrackMetadata] = [:]
    private var videoDetailsCache: [String: VideoDetails] = [:]

    init() {
        bridge.libraryDidChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleLibraryDidChange()
            }
        }
        bridge.titlesDidChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncTitles()
            }
        }
        bridge.resumeOfferDidChange = { [weak self] offer in
            Task { @MainActor [weak self] in
                self?.syncResumeOffer(offer)
            }
        }
        bridge.mediaInfoDidChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncMediaInfo()
            }
        }
        bridge.statisticsDidUpdate = { [weak self] stats in
            Task { @MainActor [weak self] in
                self?.syncStatistics(stats)
            }
        }
        bridge.bookmarksDidChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncBookmarks()
            }
        }
    }

    // MARK: - MusicLibraryBackend

    func attach(_ store: MusicLibraryStore) {
        musicStore = store
    }

    func metadata(for track: MediaItem) -> AudioTrackMetadata {
        if let cached = audioMetadataCache[track.id] {
            return cached
        }
        let mediaID = resolvedLibraryID(for: track)
        let bridged = bridge.audioMetadata(forMediaID: mediaID, fallbackArtist: track.subtitle)
        let value = AudioTrackMetadata(
            artist: bridged.artist,
            album: bridged.album,
            genre: bridged.genre
        )
        audioMetadataCache[track.id] = value
        return value
    }

    func genre(forAlbum album: MediaGroup) -> String? {
        guard let albumID = parseLibraryID(from: album.id) else { return nil }
        return bridge.genreForAlbum(withID: albumID)
    }

    func artist(forAlbum album: MediaGroup) -> MediaGroup? {
        guard let albumID = parseLibraryID(from: album.id),
              let bridged = bridge.artistForAlbum(withID: albumID) else {
            return nil
        }
        return makeMediaGroup(bridged)
    }

    func albums(forArtist artist: MediaGroup) async -> [MediaGroup] {
        guard let artistID = parseLibraryID(from: artist.id) else { return [] }
        return bridge.albumsForArtist(withID: artistID).map(makeMediaGroup)
    }

    func albums(forGenre genre: MediaGroup) async -> [MediaGroup] {
        if let genreID = parseLibraryID(from: genre.id) {
            return bridge.albumsForGenre(withID: genreID).map(makeMediaGroup)
        }
        return bridge.albums(forGenreNamed: genre.title).map(makeMediaGroup)
    }

    // MARK: - VideoLibraryBackend

    func attach(_ store: VideoLibraryStore) {
        videoStore = store
        syncMovies()
    }

    func refreshVideoLibrary() {
        syncMovies()
    }

    func seasons(of show: MediaGroup) async -> [MediaGroup] {
        guard let showID = parseLibraryID(from: show.id) else { return [] }
        return bridge.seasonsOfShow(
            withID: showID,
            showIDString: show.id,
            showArtworkURL: show.artworkURL
        ).map(makeMediaGroup)
    }

    func details(for item: MediaItem) -> VideoDetails? {
        if let cached = videoDetailsCache[item.id] {
            return cached
        }
        let mediaID = resolvedLibraryID(for: item)
        guard mediaID > 0, let bridged = bridge.videoDetails(forMediaID: mediaID) else {
            return nil
        }
        let value = VideoDetails(
            summary: bridged.summary,
            director: bridged.director,
            actors: bridged.actors,
            copyright: bridged.copyright,
            labels: bridged.labels,
            rating: bridged.rating,
            lastPlayedDate: bridged.lastPlayedDate,
            formatBadges: bridged.formatBadges,
            seasonNumber: bridged.seasonNumber > 0 ? bridged.seasonNumber : nil,
            episodeNumber: bridged.episodeNumber > 0 ? bridged.episodeNumber : nil
        )
        videoDetailsCache[item.id] = value
        return value
    }

    func setRating(_ rating: Int, for item: MediaItem) {
        let clamped = min(max(rating, 0), 5)
        let mediaID = resolvedLibraryID(for: item)
        guard mediaID > 0 else { return }
        if let existing = videoDetailsCache[item.id] {
            videoDetailsCache[item.id] = VideoDetails(
                summary: existing.summary,
                director: existing.director,
                actors: existing.actors,
                copyright: existing.copyright,
                labels: existing.labels,
                rating: clamped,
                lastPlayedDate: existing.lastPlayedDate,
                formatBadges: existing.formatBadges,
                seasonNumber: existing.seasonNumber,
                episodeNumber: existing.episodeNumber
            )
        }
        bridge.setRating(clamped, forMediaID: mediaID)
    }

    // MARK: - PlaylistEditingBackend

    func attach(_ store: PlaylistEditingStore) {
        playlistStore = store
    }

    func playlistItems(in playlist: MediaGroup) async -> [MediaItem] {
        guard let playlistID = parseLibraryID(from: playlist.id) else { return [] }
        let items = bridge.itemsInPlaylist(withID: playlistID).map(makeMediaItem)
        playlistStore?.itemsByPlaylist[playlist.id] = items
        return items
    }

    func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int) {
        guard let playlistID = parseLibraryID(from: playlist.id) else { return }
        if var items = playlistStore?.itemsByPlaylist[playlist.id] {
            items.move(fromOffsets: offsets, toOffset: destination)
            playlistStore?.itemsByPlaylist[playlist.id] = items
        }
        bridge.moveItems(inPlaylist: playlistID, from: offsets, to: destination)
    }

    func removeItems(in playlist: MediaGroup, at offsets: IndexSet) {
        guard let playlistID = parseLibraryID(from: playlist.id) else { return }
        if var items = playlistStore?.itemsByPlaylist[playlist.id] {
            items.remove(atOffsets: offsets)
            playlistStore?.itemsByPlaylist[playlist.id] = items
        }
        bridge.removeItems(inPlaylist: playlistID, at: offsets)
    }

    func libraryUnavailableReason() -> String? {
        bridge.libraryUnavailableReason
    }

    var editsPlaylists: Bool {
        bridge.libraryAvailable
    }

    // MARK: - MediaTitlesBackend

    func attach(_ store: MediaTitlesStore) {
        titlesStore = store
        syncTitles()
    }

    func selectTitle(_ index: Int) {
        bridge.selectTitle(at: index)
        syncTitles()
    }

    // MARK: - ResumePromptBackend

    func attach(_ store: ResumePromptStore) {
        resumeStore = store
        store.alwaysResume = bridge.alwaysResume
        syncResumeOffer(bridge.pendingResumeOffer)
    }

    func resume(_ offer: MediaResumeOffer) {
        bridge.resumeOffer(withID: offer.id)
        if resumeStore?.pendingOffer?.id == offer.id {
            resumeStore?.pendingOffer = nil
        }
    }

    func restart(_ offer: MediaResumeOffer) {
        bridge.restartOffer(withID: offer.id)
        if resumeStore?.pendingOffer?.id == offer.id {
            resumeStore?.pendingOffer = nil
        }
    }

    func setAlwaysResume(_ always: Bool) {
        bridge.setAlwaysResume(always)
        resumeStore?.alwaysResume = always
    }

    // MARK: - MediaInfoBackend

    func attach(_ store: MediaInfoStore) {
        mediaInfoStore = store
        syncMediaInfo()
    }

    func load(item: MediaItem?) {
        let libraryID = item.map { resolvedLibraryID(for: $0) } ?? 0
        bridge.loadMediaInfo(forLibraryID: libraryID, url: item?.url)
        syncMediaInfo()
    }

    func saveMetadata(_ metadata: MediaMetadata) throws {
        let bridged = MacLCBridgeMediaMetadata()
        bridged.title = metadata.title
        bridged.artist = metadata.artist
        bridged.album = metadata.album
        bridged.genre = metadata.genre
        bridged.trackNumber = metadata.trackNumber
        bridged.trackTotal = metadata.trackTotal
        bridged.date = metadata.date
        bridged.language = metadata.language
        bridged.publisher = metadata.publisher
        bridged.copyright = metadata.copyright
        bridged.showName = metadata.showName
        bridged.season = metadata.season
        bridged.episode = metadata.episode
        bridged.director = metadata.director
        bridged.actors = metadata.actors
        bridged.mediaDescription = metadata.description
        bridged.encodedBy = metadata.encodedBy
        bridged.nowPlaying = metadata.nowPlaying
        bridged.location = metadata.location
        bridged.artworkURL = metadata.artworkURL

        try bridge.save(bridged)
        syncMediaInfo()
    }

    func setArtwork(_ url: URL) {
        bridge.setPendingArtworkURL(url)
    }

    func startStatisticsUpdates() {
        bridge.setStatisticsUpdatesEnabled(true)
    }

    func stopStatisticsUpdates() {
        bridge.setStatisticsUpdatesEnabled(false)
    }

    // MARK: - BookmarksBackend

    func attach(_ store: BookmarksStore) {
        bookmarksStore = store
        syncBookmarks()
    }

    func addBookmark(at time: Duration, name: String, notes: String) {
        bridge.addBookmark(atTimeMs: durationMilliseconds(time), name: name, notes: notes)
    }

    func updateBookmark(_ bookmark: MediaBookmark) {
        guard let originalTimeMs = Int64(bookmark.id) else { return }
        bridge.updateBookmark(
            withOriginalTimeMs: originalTimeMs,
            newTimeMs: durationMilliseconds(bookmark.time),
            name: bookmark.name,
            notes: bookmark.notes
        )
    }

    func removeBookmarks(ids: Set<MediaBookmark.ID>) {
        let times = ids.compactMap { Int64($0) }.map { NSNumber(value: $0) }
        guard !times.isEmpty else { return }
        bridge.removeBookmarks(atTimesMs: times)
    }

    func clearBookmarks() {
        bridge.clearBookmarks()
    }

    func jump(to bookmark: MediaBookmark) {
        bridge.jump(toTimeMs: durationMilliseconds(bookmark.time))
    }

    // MARK: - Helpers & Sync

    private func handleLibraryDidChange() {
        audioMetadataCache.removeAll(keepingCapacity: true)
        videoDetailsCache.removeAll(keepingCapacity: true)
        syncMovies()
        if let store = playlistStore {
            for playlistIDString in Array(store.itemsByPlaylist.keys) {
                if let playlistID = parseLibraryID(from: playlistIDString) {
                    store.itemsByPlaylist[playlistIDString] = bridge.itemsInPlaylist(withID: playlistID).map(makeMediaItem)
                }
            }
        }
    }

    private func syncMovies() {
        guard let store = videoStore else { return }
        let items = bridge.movies.map(makeMediaItem)
        if store.movies != items {
            store.movies = items
        }
    }

    private func syncTitles() {
        guard let store = titlesStore else { return }
        let mapped = bridge.titles.map {
            MediaTitle(
                id: $0.index,
                name: $0.name,
                duration: .microseconds($0.duration)
            )
        }
        if store.titles != mapped {
            store.titles = mapped
        }
        let selected = bridge.selectedTitleIndex
        if store.selectedIndex != selected {
            store.selectedIndex = selected
        }
    }

    private func syncResumeOffer(_ offer: MacLCBridgeResumeOffer?) {
        guard let store = resumeStore else { return }
        let mapped = offer.map {
            MediaResumeOffer(
                id: $0.offerID,
                title: $0.title,
                position: .seconds($0.positionSeconds)
            )
        }
        if store.pendingOffer != mapped {
            store.pendingOffer = mapped
        }
    }

    private func syncMediaInfo() {
        guard let store = mediaInfoStore else { return }
        let currentItem = bridge.currentMediaInfoItem.map(makeMediaItem)
        if store.item != currentItem {
            store.item = currentItem
        }

        let bridgedMeta = bridge.currentMediaMetadata
        let mappedMeta = MediaMetadata(
            title: bridgedMeta.title,
            artist: bridgedMeta.artist,
            album: bridgedMeta.album,
            genre: bridgedMeta.genre,
            trackNumber: bridgedMeta.trackNumber,
            trackTotal: bridgedMeta.trackTotal,
            date: bridgedMeta.date,
            language: bridgedMeta.language,
            publisher: bridgedMeta.publisher,
            copyright: bridgedMeta.copyright,
            showName: bridgedMeta.showName,
            season: bridgedMeta.season,
            episode: bridgedMeta.episode,
            director: bridgedMeta.director,
            actors: bridgedMeta.actors,
            description: bridgedMeta.mediaDescription,
            encodedBy: bridgedMeta.encodedBy,
            nowPlaying: bridgedMeta.nowPlaying,
            location: bridgedMeta.location,
            artworkURL: bridgedMeta.artworkURL
        )
        if store.metadata != mappedMeta {
            store.metadata = mappedMeta
        }

        let mappedStreams = bridge.currentCodecStreams.map { stream in
            CodecStreamInfo(
                id: stream.identifier,
                name: stream.name,
                details: stream.details.map {
                    CodecDetailItem(id: $0.identifier, name: $0.name, value: $0.value)
                }
            )
        }
        if store.streams != mappedStreams {
            store.streams = mappedStreams
        }

        let statsAvailable = bridge.statisticsAvailable
        if store.statisticsAvailable != statsAvailable {
            store.statisticsAvailable = statsAvailable
        }
        if !statsAvailable {
            let empty = MediaStatistics()
            if store.statistics != empty {
                store.statistics = empty
            }
        }
    }

    private func syncStatistics(_ stats: MacLCBridgeMediaStatistics) {
        guard let store = mediaInfoStore else { return }
        let mapped = MediaStatistics(
            inputReadBytes: stats.inputReadBytes,
            inputReadPackets: stats.inputReadPackets,
            inputBitrateKbps: stats.inputBitrateKbps,
            demuxReadBytes: stats.demuxReadBytes,
            demuxReadPackets: stats.demuxReadPackets,
            demuxBitrateKbps: stats.demuxBitrateKbps,
            demuxCorrupted: stats.demuxCorrupted,
            demuxDiscontinuities: stats.demuxDiscontinuities,
            decodedVideoBlocks: stats.decodedVideoBlocks,
            displayedFrames: stats.displayedFrames,
            lateFrames: stats.lateFrames,
            lostFrames: stats.lostFrames,
            decodedAudioBlocks: stats.decodedAudioBlocks,
            playedAudioBuffers: stats.playedAudioBuffers,
            lostAudioBuffers: stats.lostAudioBuffers
        )
        if store.statistics != mapped {
            store.statistics = mapped
        }
    }

    private func syncBookmarks() {
        guard let store = bookmarksStore else { return }
        let mapped = bridge.currentBookmarks.map {
            MediaBookmark(
                id: $0.identifier,
                name: $0.name,
                notes: $0.notes,
                time: .milliseconds($0.timeMs)
            )
        }
        if store.bookmarks != mapped {
            store.bookmarks = mapped
        }
        let title = bridge.currentBookmarksMediaTitle
        if store.mediaTitle != title {
            store.mediaTitle = title
        }
    }

    private func resolvedLibraryID(for item: MediaItem) -> Int64 {
        if let parsed = parseLibraryID(from: item.id) {
            return parsed
        }
        if let url = item.url {
            return bridge.mediaID(for: url)
        }
        return 0
    }

    private func parseLibraryID(from string: String) -> Int64? {
        guard let colon = string.lastIndex(of: ":") else { return nil }
        return Int64(string[string.index(after: colon)...])
    }

    private func makeMediaItem(_ bridged: MacLCBridgeExtrasMedia) -> MediaItem {
        let kind: MediaKind = bridged.isVideo
            ? .video
            : (bridged.url.flatMap { MacLCFileLibraryBackend.kind(of: $0) } ?? .audio)
        return MediaItem(
            id: "media:\(bridged.libraryID)",
            title: bridged.title,
            subtitle: bridged.subtitle,
            url: bridged.url,
            kind: kind,
            duration: bridged.duration > 0 ? .microseconds(bridged.duration) : nil,
            artworkURL: bridged.artworkURL,
            progress: bridged.progress >= 0 ? bridged.progress : nil,
            playCount: bridged.playCount,
            year: bridged.year > 0 ? bridged.year : nil,
            trackNumber: bridged.trackNumber > 0 ? bridged.trackNumber : nil,
            isFavorite: bridged.favorite
        )
    }

    private func makeMediaGroup(_ bridged: MacLCBridgeExtrasGroup) -> MediaGroup {
        let kind = MediaGroup.Kind(rawValue: bridged.kindRaw) ?? .album
        return MediaGroup(
            id: bridged.groupID,
            kind: kind,
            title: bridged.title,
            subtitle: bridged.subtitle,
            artworkURL: bridged.artworkURL,
            itemCount: bridged.itemCount,
            duration: bridged.duration > 0 ? .microseconds(bridged.duration) : nil,
            year: bridged.year > 0 ? bridged.year : nil
        )
    }

    private func durationMilliseconds(_ duration: Duration) -> Int64 {
        let components = duration.components
        return components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
    }
}
