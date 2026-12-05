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

final class MacLCPluginExtrasBackend: MacLCExtrasBackend {
    struct Unsupported: LocalizedError {
        var errorDescription: String? { "This isn't available yet." }
    }
    /// State and logic of the tools half (MacLCPluginExtrasTools.swift).
    let tools = MacLCPluginExtrasTools()

    init() {}

    func attach(_ store: MusicLibraryStore) {}
    func metadata(for track: MediaItem) -> AudioTrackMetadata { AudioTrackMetadata(artist: track.subtitle) }
    func genre(forAlbum album: MediaGroup) -> String? { nil }
    func artist(forAlbum album: MediaGroup) -> MediaGroup? { nil }
    func albums(forArtist artist: MediaGroup) async -> [MediaGroup] { [] }
    func albums(forGenre genre: MediaGroup) async -> [MediaGroup] { [] }

    func attach(_ store: VideoLibraryStore) {}
    func refreshVideoLibrary() {}
    func seasons(of show: MediaGroup) async -> [MediaGroup] { [] }
    func details(for item: MediaItem) -> VideoDetails? { nil }
    func setRating(_ rating: Int, for item: MediaItem) {}

    func attach(_ store: PlaylistEditingStore) {}
    func playlistItems(in playlist: MediaGroup) async -> [MediaItem] { [] }
    func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int) {}
    func removeItems(in playlist: MediaGroup, at offsets: IndexSet) {}
    func libraryUnavailableReason() -> String? { nil }
    var editsPlaylists: Bool { false }

    func attach(_ store: MediaTitlesStore) {}
    func selectTitle(_ index: Int) {}

    func attach(_ store: ResumePromptStore) {}
    func resume(_ offer: MediaResumeOffer) {}
    func restart(_ offer: MediaResumeOffer) {}
    func setAlwaysResume(_ always: Bool) {}

    func attach(_ store: MediaInfoStore) {}
    func load(item: MediaItem?) {}
    func saveMetadata(_ metadata: MediaMetadata) throws { throw Unsupported() }
    func setArtwork(_ url: URL) {}
    func startStatisticsUpdates() {}
    func stopStatisticsUpdates() {}

    func attach(_ store: BookmarksStore) {}
    func addBookmark(at time: Duration, name: String, notes: String) {}
    func updateBookmark(_ bookmark: MediaBookmark) {}
    func removeBookmarks(ids: Set<MediaBookmark.ID>) {}
    func clearBookmarks() {}
    func jump(to bookmark: MediaBookmark) {}
}
