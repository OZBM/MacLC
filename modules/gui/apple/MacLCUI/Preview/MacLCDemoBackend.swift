/*****************************************************************************
 * MacLCDemoBackend.swift: an engine-free backend for previews and tests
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

/* Every backend protocol over plain arrays: the queue, the library and the
 * settings behave as the real ones do, playback advances a clock. Used by
 * #Preview blocks, the unit tests and the mobile app when it is built
 * without libvlc. */

import Foundation
import SwiftUI  // Array.move(fromOffsets:) and remove(atOffsets:)

public final class MacLCDemoBackend: PlayerBackend, PlayQueueBackend, LibraryBackend, BrowseBackend, SettingsBackend {
    weak var player: PlayerStore?
    weak var queue: PlayQueueStore?
    weak var library: LibraryStore?
    weak var browse: BrowseStore?
    private var values: [String: SettingValue] = [:]
    private var clock: Task<Void, Never>?

    public init() {}

    public static func makeApp() -> MacLCAppModel {
        let demo = MacLCDemoBackend()
        return MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo,
                                                   extras: demo, addons: MacLCDemoAddonsBackend(),
                                                   watch: MacLCDemoWatchBackend(), youtube: MacLCDemoYouTubeBackend()))
    }

    // MARK: Sample data

    static let videos: [MediaItem] = (1...12).map {
        MediaItem(id: "video-\($0)", title: "Sample Video \($0)", subtitle: "Movies",
                  url: URL(string: "file:///Movies/sample\($0).mkv"), kind: .video,
                  duration: .seconds(5_400 + $0 * 60), progress: $0 % 3 == 0 ? 0.4 : nil,
                  addedDate: Date(timeIntervalSince1970: 1_790_000_000 + Double($0) * 86_400), year: 2020 + $0 % 6)
    }
    static let songs: [MediaItem] = (1...20).map {
        MediaItem(id: "song-\($0)", title: "Song \($0)", subtitle: "Artist \($0 % 4 + 1)",
                  url: URL(string: "file:///Music/song\($0).flac"), kind: .audio,
                  duration: .seconds(180 + $0 * 7), trackNumber: $0 % 10 + 1, isFavorite: $0 % 5 == 0)
    }
    static let albums: [MediaGroup] = (1...6).map {
        MediaGroup(id: "album-\($0)", kind: .album, title: "Album \($0)", subtitle: "Artist \($0 % 4 + 1)",
                   itemCount: 10, duration: .seconds(2_400), year: 2010 + $0)
    }

    // MARK: PlayerBackend

    public func attach(_ store: PlayerStore) { player = store }
    public func togglePlayPause() {
        guard let player else { return }
        player.state = player.state == .playing ? .paused : .playing
        player.state == .playing ? startClock() : clock?.cancel()
    }
    public func stop() { clock?.cancel(); player?.state = .stopped; player?.current = nil }
    public func seek(toPosition position: Double) {
        guard let player else { return }
        player.position = position
        player.time = .seconds(player.length.seconds * position)
    }
    public func jump(by seconds: Double) {
        guard let player, player.length > .zero else { return }
        seek(toPosition: min(max((player.time.seconds + seconds) / player.length.seconds, 0), 1))
    }
    public func setRate(_ rate: Double) { player?.rate = rate }
    public func setVolume(_ volume: Double) { player?.volume = volume }
    public func setMuted(_ muted: Bool) { player?.isMuted = muted }
    public func select(_ track: MediaTrack?, kind: TrackKind) {
        guard let player else { return }
        if kind == .subtitle {
            if track == nil || player.secondarySubtitleID == track?.id {
                player.secondarySubtitleID = nil
            }
            let secondary = player.secondarySubtitleID
            player.tracks = player.tracks.map { t in
                var t = t
                if t.kind == .subtitle {
                    t.isSelected = (t.id == track?.id) || (secondary != nil && t.id == secondary)
                }
                return t
            }
            return
        }
        player.tracks = player.tracks.map { t in
            var t = t
            if t.kind == kind { t.isSelected = t.id == track?.id }
            return t
        }
    }
    public func selectSecondarySubtitle(_ track: MediaTrack?) {
        guard let player else { return }
        let oldSecondary = player.secondarySubtitleID
        let primary = player.tracks.first { $0.kind == .subtitle && $0.isSelected && $0.id != oldSecondary }
        guard let track else {
            player.secondarySubtitleID = nil
            player.tracks = player.tracks.map { t in
                var t = t
                if t.kind == .subtitle { t.isSelected = (t.id == primary?.id) }
                return t
            }
            return
        }
        if let primary, primary.id != track.id {
            player.secondarySubtitleID = track.id
            player.tracks = player.tracks.map { t in
                var t = t
                if t.kind == .subtitle { t.isSelected = (t.id == primary.id || t.id == track.id) }
                return t
            }
        } else {
            player.secondarySubtitleID = nil
            player.tracks = player.tracks.map { t in
                var t = t
                if t.kind == .subtitle { t.isSelected = (t.id == track.id) }
                return t
            }
        }
    }
    public func setSubtitleStyle(_ style: SubtitleStyle) {}
    public func selectChapter(_ index: Int) {
        guard let player, player.chapters.indices.contains(index), player.length > .zero else { return }
        player.chapterIndex = index
        seek(toPosition: player.chapters[index].start.seconds / player.length.seconds)
    }
    public func setAudioDelay(_ seconds: Double) { player?.audioDelay = seconds }
    public func setSubtitleDelay(_ seconds: Double) { player?.subtitleDelay = seconds }
    public func setAspectRatio(_ ratio: String?) { player?.aspectRatio = ratio }
    public func setABLoop(_ on: Bool) { player?.abLoop = on }
    public func nextFrame() {}
    public func takeSnapshot() { player?.osdMessage = "Snapshot saved" }
    public func addSubtitleFile(_ url: URL, select: Bool) {
        player?.tracks.append(MediaTrack(id: url.absoluteString, kind: .subtitle, name: url.lastPathComponent))
    }
    public func setVideoAdjust(_ adjust: VideoAdjust?) {}
    public func setEqualizer(_ equalizer: Equalizer?) {}
    public func attachVideo(to view: AnyObject) {}
    public func detachVideo(from view: AnyObject) {}

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let player = self?.player, player.state == .playing, player.length > .zero else { continue }
                if !player.isScrubbing {
                    player.time += .milliseconds(Int(500 * player.rate))
                    player.position = min(player.time.seconds / player.length.seconds, 1)
                }
            }
        }
    }

    private func load(_ item: MediaItem) {
        guard let player else { return }
        player.current = item
        player.isVideo = item.kind == .video || item.kind == .stream
        player.length = item.duration ?? .seconds(600)
        player.time = .zero
        player.position = 0
        player.tracks = [
            MediaTrack(id: "a1", kind: .audio, name: "English 5.1", language: "en", isSelected: true),
            MediaTrack(id: "a2", kind: .audio, name: "Français stéréo", language: "fr"),
            MediaTrack(id: "s1", kind: .subtitle, name: "English", language: "en"),
            MediaTrack(id: "s2", kind: .subtitle, name: "Français", language: "fr"),
        ]
        player.secondarySubtitleID = nil
        player.chapters = player.isVideo ? (0..<6).map { MediaChapter(id: $0, title: "Chapter \($0 + 1)", start: .seconds($0 * 900)) } : []
        player.state = .playing
        startClock()
    }

    // MARK: PlayQueueBackend

    public func attach(_ store: PlayQueueStore) { queue = store }
    public func play(_ items: [MediaItem], startAt index: Int) {
        queue?.items = items
        playItem(at: index)
    }
    public func enqueue(_ items: [MediaItem], next: Bool) {
        guard let queue else { return }
        let at = next ? (queue.currentIndex.map { $0 + 1 } ?? 0) : queue.items.count
        queue.items.insert(contentsOf: items, at: at)
    }
    public func playItem(at index: Int) {
        guard let queue, queue.items.indices.contains(index) else { return }
        queue.currentIndex = index
        load(queue.items[index])
    }
    public func remove(at offsets: IndexSet) {
        guard let queue else { return }
        let current = queue.current
        queue.items.remove(atOffsets: offsets)
        queue.currentIndex = current.flatMap { c in queue.items.firstIndex { $0.id == c.id } }
    }
    public func move(from offsets: IndexSet, to destination: Int) {
        guard let queue else { return }
        let current = queue.current
        queue.items.move(fromOffsets: offsets, toOffset: destination)
        queue.currentIndex = current.flatMap { c in queue.items.firstIndex { $0.id == c.id } }
    }
    public func clear() { queue?.items = []; queue?.currentIndex = nil; stop() }
    public func next() {
        guard let queue, let i = queue.currentIndex else { return }
        if queue.repeatMode == .one { playItem(at: i) }
        else if i + 1 < queue.items.count { playItem(at: i + 1) }
        else if queue.repeatMode == .all { playItem(at: 0) }
    }
    public func previous() {
        guard let queue, let i = queue.currentIndex else { return }
        playItem(at: max(i - 1, 0))
    }
    public func setRepeat(_ mode: RepeatMode) { queue?.repeatMode = mode }
    public func setShuffle(_ on: Bool) { queue?.isShuffled = on }
    public func sort(by key: QueueSortKey, ascending: Bool) {
        guard let queue else { return }
        let current = queue.current
        queue.items.sort { a, b in
            let r: Bool = switch key {
            case .title: a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .artist, .album: (a.subtitle ?? "").localizedStandardCompare(b.subtitle ?? "") == .orderedAscending
            case .duration: (a.duration ?? .zero) < (b.duration ?? .zero)
            case .url: (a.url?.absoluteString ?? "") < (b.url?.absoluteString ?? "")
            }
            return ascending ? r : !r
        }
        queue.currentIndex = current.flatMap { c in queue.items.firstIndex { $0.id == c.id } }
    }

    // MARK: LibraryBackend

    public func attach(_ store: LibraryStore) { library = store; refresh() }
    public func refresh() {
        guard let library else { return }
        library.videos = Self.videos
        library.recentVideos = Array(Self.videos.prefix(5))
        library.shows = [MediaGroup(id: "show-1", kind: .show, title: "Sample Show", subtitle: "2 seasons", itemCount: 16)]
        library.songs = Self.songs
        library.recentSongs = Array(Self.songs.prefix(6))
        library.albums = Self.albums
        library.artists = (1...4).map { MediaGroup(id: "artist-\($0)", kind: .artist, title: "Artist \($0)", itemCount: 5) }
        library.genres = ["Rock", "Jazz", "Electronic"].map { MediaGroup(id: "genre-\($0)", kind: .genre, title: $0, itemCount: 7) }
        if library.playlists.isEmpty {
            library.playlists = [MediaGroup(id: "playlist-1", kind: .playlist, title: "Favourites Mix", itemCount: 8)]
        }
        library.folders = [URL(fileURLWithPath: "/Movies"), URL(fileURLWithPath: "/Music")]
    }
    public func items(in group: MediaGroup) async -> [MediaItem] {
        switch group.kind {
        case .album, .artist, .genre, .playlist: Array(Self.songs.prefix(group.itemCount))
        default: Array(Self.videos.prefix(group.itemCount))
        }
    }
    public func addFolder(_ url: URL) { library?.folders.append(url) }
    public func removeFolder(_ url: URL) { library?.folders.removeAll { $0 == url } }
    public func setFavorite(_ item: MediaItem, _ favorite: Bool) {
        guard let library, let i = library.songs.firstIndex(where: { $0.id == item.id }) else { return }
        library.songs[i].isFavorite = favorite
    }
    public func delete(_ items: [MediaItem]) {
        let ids = Set(items.map(\.id))
        library?.videos.removeAll { ids.contains($0.id) }
        library?.songs.removeAll { ids.contains($0.id) }
    }
    public func markWatched(_ item: MediaItem, _ watched: Bool) {
        guard let library, let i = library.videos.firstIndex(where: { $0.id == item.id }) else { return }
        library.videos[i].progress = watched ? 1 : nil
    }
    public func createPlaylist(named name: String, with items: [MediaItem]) {
        library?.playlists.append(MediaGroup(id: "playlist-\(UUID().uuidString)", kind: .playlist, title: name, itemCount: items.count))
    }
    public func add(_ items: [MediaItem], toPlaylist playlist: MediaGroup) {
        guard let library, let i = library.playlists.firstIndex(of: playlist) else { return }
        library.playlists[i].itemCount += items.count
    }
    public func rename(_ group: MediaGroup, to name: String) {
        guard let library, let i = library.playlists.firstIndex(of: group) else { return }
        library.playlists[i].title = name
    }
    public func delete(_ group: MediaGroup) { library?.playlists.removeAll { $0 == group } }

    // MARK: BrowseBackend

    public func attach(_ store: BrowseStore) {
        browse = store
        store.locations = [
            BrowseLocation(id: "local", kind: .local, name: "On This Device", url: URL(fileURLWithPath: "/"), symbol: "internaldrive"),
            BrowseLocation(id: "smb", kind: .network, name: "Living Room NAS", url: URL(string: "smb://nas.local"), symbol: "server.rack"),
            BrowseLocation(id: "upnp", kind: .service, name: "UPnP Media Servers", symbol: "network"),
        ]
    }
    public func children(of location: BrowseLocation) async throws -> [MediaItem] {
        (1...8).map { MediaItem(id: "\(location.id)-\($0)", title: "Item \($0)", kind: $0 % 3 == 0 ? .folder : .video) }
    }
    public func addBookmark(_ url: URL, name: String) {
        browse?.locations.append(BrowseLocation(id: url.absoluteString, kind: .bookmark, name: name, url: url, symbol: "bookmark"))
    }
    public func removeBookmark(_ location: BrowseLocation) { browse?.locations.removeAll { $0 == location } }

    // MARK: SettingsBackend

    public func sections() -> [SettingSection] {
        [
            SettingSection(id: "general", title: "General", symbol: "gearshape", groups: [
                .init(settings: [
                    SettingDescriptor(id: "one-instance", title: "Allow only one instance", kind: .toggle),
                    SettingDescriptor(id: "metadata-network-access", title: "Fetch artwork and metadata online", kind: .toggle),
                ]),
            ]),
            SettingSection(id: "audio", title: "Audio", symbol: "speaker.wave.2", groups: [
                .init(settings: [
                    SettingDescriptor(id: "volume-step", title: "Volume step", kind: .integer(1...20, step: 1)),
                    SettingDescriptor(id: "audio-language", title: "Preferred audio language", kind: .text),
                ]),
            ]),
            SettingSection(id: "subtitles", title: "Subtitles", symbol: "captions.bubble", groups: [
                .init(settings: [
                    SettingDescriptor(id: "sub-autodetect-file", title: "Load matching subtitle files", kind: .toggle),
                    SettingDescriptor(id: "freetype-rel-fontsize", title: "Text size", kind: .choice([
                        .init(value: "20", label: "Small"), .init(value: "16", label: "Normal"), .init(value: "12", label: "Large"),
                    ])),
                ]),
            ]),
        ]
    }
    public func value(for id: String) -> SettingValue? { values[id] }
    public func setValue(_ value: SettingValue, for id: String) { values[id] = value }
    public func resetAll() { values = [:] }
}
