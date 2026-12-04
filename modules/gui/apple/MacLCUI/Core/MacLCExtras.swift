/*****************************************************************************
 * MacLCExtras.swift: the backends of the secondary screens, as one value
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

/* The ported screens declared one backend protocol each, next to their view
 * (music metadata, show seasons, playlist editing, titles, resume prompt,
 * open options, effects, media info, bookmarks, messages, convert, errors,
 * HDR telemetry). A platform hands all of them as one object:
 * MacLCDemoBackend for previews, MacLCBasicExtras where the engine does not
 * offer them yet (empty, never invented data), the plugin's and libvlc's
 * own implementations as they land. */

import Foundation

public typealias MacLCExtrasBackend = MusicLibraryBackend & VideoLibraryBackend & PlaylistEditingBackend
    & MediaTitlesBackend & ResumePromptBackend & OpenMediaBackend & EffectsBackend & MediaInfoBackend
    & BookmarksBackend & MessagesBackend & ConvertBackend & ErrorsBackend & HDRTelemetryBackend

/// The stores of the secondary screens, made once per app.
@Observable
public final class MacLCExtraStores {
    public let music: MusicLibraryStore
    public let videoLibrary: VideoLibraryStore
    public let playlistEditing: PlaylistEditingStore
    public let titles: MediaTitlesStore
    public let resume: ResumePromptStore
    public let openMedia: OpenMediaStore
    public let effects: EffectsStore
    public let mediaInfo: MediaInfoStore
    public let bookmarks: BookmarksStore
    public let messages: MessagesStore
    public let convert: ConvertStore
    public let errors: ErrorsStore
    public let hdrTelemetry: HDRTelemetryStore

    public init(backend: any MacLCExtrasBackend) {
        music = MusicLibraryStore(backend: backend)
        videoLibrary = VideoLibraryStore(backend: backend)
        playlistEditing = PlaylistEditingStore(backend: backend)
        titles = MediaTitlesStore(backend: backend)
        resume = ResumePromptStore(backend: backend)
        openMedia = OpenMediaStore(backend: backend)
        effects = EffectsStore(backend: backend)
        mediaInfo = MediaInfoStore(backend: backend)
        bookmarks = BookmarksStore(backend: backend)
        messages = MessagesStore(backend: backend)
        convert = ConvertStore(backend: backend)
        errors = ErrorsStore(backend: backend)
        hdrTelemetry = HDRTelemetryStore(backend: backend)
    }
}

/// What a platform without engine support for a screen offers: nothing,
/// said plainly. Effects options are kept so the sheet's controls hold their
/// values for the session.
public final class MacLCBasicExtras: MacLCExtrasBackend {
    public struct Unsupported: LocalizedError {
        public var errorDescription: String? { "This isn't available on this device yet." }
    }
    private var options: [String: SettingValue] = [:]

    public init() {}

    public func attach(_ store: MusicLibraryStore) {}
    public func metadata(for track: MediaItem) -> AudioTrackMetadata { AudioTrackMetadata(artist: track.subtitle) }
    public func genre(forAlbum album: MediaGroup) -> String? { nil }
    public func artist(forAlbum album: MediaGroup) -> MediaGroup? { nil }
    public func albums(forArtist artist: MediaGroup) async -> [MediaGroup] { [] }
    public func albums(forGenre genre: MediaGroup) async -> [MediaGroup] { [] }

    public func attach(_ store: VideoLibraryStore) {}
    public func refreshVideoLibrary() {}
    public func seasons(of show: MediaGroup) async -> [MediaGroup] { [] }
    public func details(for item: MediaItem) -> VideoDetails? { nil }
    public func setRating(_ rating: Int, for item: MediaItem) {}

    public func attach(_ store: PlaylistEditingStore) {}
    public func playlistItems(in playlist: MediaGroup) async -> [MediaItem] { [] }
    public func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int) {}
    public func removeItems(in playlist: MediaGroup, at offsets: IndexSet) {}
    public func libraryUnavailableReason() -> String? { nil }
    public var editsPlaylists: Bool { false }

    public func attach(_ store: MediaTitlesStore) {}
    public func selectTitle(_ index: Int) {}

    public func attach(_ store: ResumePromptStore) {}
    public func resume(_ offer: MediaResumeOffer) {}
    public func restart(_ offer: MediaResumeOffer) {}
    public func setAlwaysResume(_ always: Bool) {}

    public func attach(_ store: OpenMediaStore) {}
    public func refreshDevices() {}
    public func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) {}

    public func attach(_ store: EffectsStore) {}
    public func option(_ name: String) -> SettingValue? { options[name] }
    public func setOption(_ value: SettingValue, for name: String) { options[name] = value }

    public func attach(_ store: MediaInfoStore) {}
    public func load(item: MediaItem?) {}
    public func saveMetadata(_ metadata: MediaMetadata) throws { throw Unsupported() }
    public func setArtwork(_ url: URL) {}
    public func startStatisticsUpdates() {}
    public func stopStatisticsUpdates() {}

    public func attach(_ store: BookmarksStore) {}
    public func addBookmark(at time: Duration, name: String, notes: String) {}
    public func updateBookmark(_ bookmark: MediaBookmark) {}
    public func removeBookmarks(ids: Set<MediaBookmark.ID>) {}
    public func clearBookmarks() {}
    public func jump(to bookmark: MediaBookmark) {}

    public func attach(_ store: MessagesStore) {}
    public func startLogging() {}
    public func stopLogging() {}
    public func refreshMessages() {}
    public func clearMessages() {}

    public func attach(_ store: ConvertStore) {}
    public func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination) {}
    public func cancelConversion() {}
    public func saveCustomProfile(_ profile: ConvertProfile) {}
    public func deleteProfile(id: ConvertProfile.ID) {}

    public func attach(_ store: ErrorsStore) {}
    public func clearErrors() {}
    public func dismissError(id: ErrorEntry.ID) {}

    public func attach(_ store: HDRTelemetryStore) {}
    public func refreshTelemetry() {}
}
