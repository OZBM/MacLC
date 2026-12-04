/*****************************************************************************
 * MacLCPluginLibraryBackend.swift: the Mac media library for MacLCUI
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

/* LibraryBackend over MacLCLibraryBridge (VLCLibraryModel and the media
 * library). Ids carry the library id, with a kind prefix for groups, so
 * items(in:) and the playlist actions find the engine's object again. */

import Foundation

final class MacLCPluginLibraryBackend: LibraryBackend {
    private let bridge = MacLCLibraryBridge()
    private weak var store: LibraryStore?

    init() {
        bridge.libraryDidChange = { [weak self] in self?.sync() }
    }

    private func sync() {
        guard let store, bridge.available else { return }
        store.videos = bridge.videos.map(Self.item)
        store.recentVideos = bridge.recentVideos.map(Self.item)
        store.songs = bridge.songs.map(Self.item)
        store.recentSongs = bridge.recentSongs.map(Self.item)
        store.shows = bridge.shows.map(Self.group)
        store.videoGroups = bridge.videoGroups.map(Self.group)
        store.albums = bridge.albums.map(Self.group)
        store.artists = bridge.artists.map(Self.group)
        store.genres = bridge.genres.map(Self.group)
        store.playlists = bridge.playlists.map(Self.group)
        store.folders = bridge.folders
        if store.isScanning != bridge.scanning { store.isScanning = bridge.scanning }
    }

    private static func item(_ media: MacLCBridgeLibraryMedia) -> MediaItem {
        MediaItem(id: "media:\(media.libraryID)", title: media.title, subtitle: media.subtitle, url: media.url,
                  kind: media.isVideo ? .video : .audio,
                  duration: media.duration > 0 ? .microseconds(media.duration) : nil,
                  artworkURL: media.artworkURL, progress: media.progress >= 0 ? media.progress : nil,
                  playCount: media.playCount, year: media.year > 0 ? media.year : nil,
                  trackNumber: media.trackNumber > 0 ? media.trackNumber : nil, isFavorite: media.favorite)
    }

    private static let kinds: [(MacLCBridgeGroupKind, MediaGroup.Kind)] = [
        (.album, .album), (.artist, .artist), (.genre, .genre), (.show, .show),
        (.playlist, .playlist), (.videoGroup, .videoGroup),
    ]

    private static func group(_ group: MacLCBridgeLibraryGroup) -> MediaGroup {
        let kind = kinds.first { $0.0 == group.kind }?.1 ?? .videoGroup
        return MediaGroup(id: "\(kind.rawValue):\(group.libraryID)", kind: kind, title: group.title,
                          subtitle: group.subtitle, artworkURL: group.artworkURL, itemCount: group.itemCount,
                          duration: group.duration > 0 ? .microseconds(group.duration) : nil,
                          year: group.year > 0 ? group.year : nil)
    }

    /// The library id after the "kind:" or "media:" prefix.
    private static func libraryID(_ id: String) -> Int64? {
        id.split(separator: ":").last.flatMap { Int64($0) }
    }

    private static func ids(_ items: [MediaItem]) -> [NSNumber] {
        items.compactMap { libraryID($0.id) }.map { NSNumber(value: $0) }
    }

    // MARK: LibraryBackend

    func attach(_ store: LibraryStore) { self.store = store; sync() }
    func refresh() { bridge.reloadFolders() }

    func items(in group: MediaGroup) async -> [MediaItem] {
        guard let id = Self.libraryID(group.id), let kind = Self.kinds.first(where: { $0.1 == group.kind })?.0 else { return [] }
        return bridge.items(inGroupOf: kind, libraryID: id).map(Self.item)
    }

    func addFolder(_ url: URL) { bridge.addFolder(url) }
    func removeFolder(_ url: URL) { bridge.removeFolder(url) }
    func setFavorite(_ item: MediaItem, _ favorite: Bool) {
        if let id = Self.libraryID(item.id) { bridge.setFavorite(favorite, forMedia: id) }
    }
    func delete(_ items: [MediaItem]) { bridge.trashMedia(Self.ids(items)) }
    func markWatched(_ item: MediaItem, _ watched: Bool) {
        if let id = Self.libraryID(item.id) { bridge.setWatched(watched, forMedia: id) }
    }
    func createPlaylist(named name: String, with items: [MediaItem]) { bridge.createPlaylistNamed(name, withMedia: Self.ids(items)) }
    func add(_ items: [MediaItem], toPlaylist playlist: MediaGroup) {
        if let id = Self.libraryID(playlist.id) { bridge.appendMedia(Self.ids(items), toPlaylist: id) }
    }
    // Only playlists can be renamed or deleted in the library.
    func rename(_ group: MediaGroup, to name: String) {
        if group.kind == .playlist, let id = Self.libraryID(group.id) { bridge.renamePlaylist(id, to: name) }
    }
    func delete(_ group: MediaGroup) {
        if group.kind == .playlist, let id = Self.libraryID(group.id) { bridge.deletePlaylist(id) }
    }
}
