/*****************************************************************************
 * MacLCBackend.swift: what the shared screens ask of the engine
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

/* Actions only: a backend changes the engine, then writes what changed into
 * the store it was attached to (MacLCStores.swift), on the main actor. The
 * screens never call a backend directly; they call the store, which forwards.
 * Three implementations: the macOS plugin (Objective-C controllers), the
 * mobile app (libvlc), MacLCDemoBackend (previews, tests, no engine). */

import Foundation

public protocol PlayerBackend: AnyObject {
    func attach(_ store: PlayerStore)
    func togglePlayPause()
    func stop()
    func seek(toPosition position: Double)
    func jump(by seconds: Double)
    func setRate(_ rate: Double)
    func setVolume(_ volume: Double)
    func setMuted(_ muted: Bool)
    func select(_ track: MediaTrack?, kind: TrackKind)
    /// Shows `track` as the second subtitle next to the selected one; nil hides the second subtitle.
    func selectSecondarySubtitle(_ track: MediaTrack?)
    /// Applies the whole style live and to later videos.
    func setSubtitleStyle(_ style: SubtitleStyle)
    func selectChapter(_ index: Int)
    func setAudioDelay(_ seconds: Double)
    func setSubtitleDelay(_ seconds: Double)
    func setAspectRatio(_ ratio: String?)
    func setABLoop(_ on: Bool)
    func nextFrame()
    func takeSnapshot()
    /// select: make it the shown subtitle track.
    func addSubtitleFile(_ url: URL, select: Bool)
    /// Video adjustments; nil switches the filter off.
    func setVideoAdjust(_ adjust: VideoAdjust?)
    /// Equalizer; nil switches it off.
    func setEqualizer(_ equalizer: Equalizer?)
    /// The platform view libvlc draws into (UIView / NSView), handed to the
    /// backend by MacLCVideoSurface when it appears.
    func attachVideo(to view: AnyObject)
    func detachVideo(from view: AnyObject)
}

public protocol PlayQueueBackend: AnyObject {
    func attach(_ store: PlayQueueStore)
    func play(_ items: [MediaItem], startAt index: Int)
    func enqueue(_ items: [MediaItem], next: Bool)
    func playItem(at index: Int)
    func remove(at offsets: IndexSet)
    func move(from offsets: IndexSet, to destination: Int)
    func clear()
    func next()
    func previous()
    func setRepeat(_ mode: RepeatMode)
    func setShuffle(_ on: Bool)
    func sort(by key: QueueSortKey, ascending: Bool)
}

public enum QueueSortKey: String, CaseIterable, Sendable { case title, artist, album, duration, url }

public protocol LibraryBackend: AnyObject {
    func attach(_ store: LibraryStore)
    func refresh()
    func items(in group: MediaGroup) async -> [MediaItem]
    func addFolder(_ url: URL)
    func removeFolder(_ url: URL)
    func setFavorite(_ item: MediaItem, _ favorite: Bool)
    func delete(_ items: [MediaItem])
    func markWatched(_ item: MediaItem, _ watched: Bool)
    func createPlaylist(named name: String, with items: [MediaItem])
    func add(_ items: [MediaItem], toPlaylist playlist: MediaGroup)
    func rename(_ group: MediaGroup, to name: String)
    func delete(_ group: MediaGroup)
}

public protocol BrowseBackend: AnyObject {
    func attach(_ store: BrowseStore)
    func children(of location: BrowseLocation) async throws -> [MediaItem]
    func addBookmark(_ url: URL, name: String)
    func removeBookmark(_ location: BrowseLocation)
}

public protocol SettingsBackend: AnyObject {
    func sections() -> [SettingSection]
    func value(for id: String) -> SettingValue?
    func setValue(_ value: SettingValue, for id: String)
    func resetAll()
}

/// Everything a MacLC app needs, built once per platform.
public struct MacLCBackend {
    public var player: any PlayerBackend
    public var queue: any PlayQueueBackend
    public var library: any LibraryBackend
    public var browse: any BrowseBackend
    public var settings: any SettingsBackend
    /// The secondary screens' backends (MacLCExtras.swift).
    public var extras: any MacLCExtrasBackend
    /// Installed and discoverable add-ons (Addons/MacLCAddonsStore.swift).
    public var addons: any AddonsBackend
    /// Movies and TV shows from add-ons (Watch/MacLCWatchStore.swift).
    public var watch: any WatchBackend
    /// YouTube (YouTube/MacLCYouTubeStore.swift).
    public var youtube: any YouTubeBackend
    public init(player: any PlayerBackend, queue: any PlayQueueBackend, library: any LibraryBackend,
                browse: any BrowseBackend, settings: any SettingsBackend,
                extras: any MacLCExtrasBackend = MacLCBasicExtras(),
                addons: any AddonsBackend = MacLCPortableAddonsBackend(),
                watch: any WatchBackend = MacLCPortableWatchBackend(),
                youtube: any YouTubeBackend = MacLCPortableYouTubeBackend()) {
        self.player = player; self.queue = queue; self.library = library
        self.browse = browse; self.settings = settings; self.extras = extras; self.addons = addons
        self.watch = watch; self.youtube = youtube
    }
}

nonisolated public struct VideoAdjust: Hashable, Sendable, Codable {
    public var brightness = 1.0   // 0...2
    public var contrast = 1.0     // 0...2
    public var saturation = 1.0   // 0...3
    public var hue = 0.0          // -180...180
    public var gamma = 1.0        // 0.01...10
    public init() {}
}

nonisolated public struct Equalizer: Hashable, Sendable, Codable {
    public static let frequencies = [60, 170, 310, 600, 1_000, 3_000, 6_000, 12_000, 14_000, 16_000]
    public var preamp = 12.0              // dB, -20...20
    public var bands = Array(repeating: 0.0, count: 10)  // dB, -20...20
    public var preset: String?
    public init() {}
}

/// A backend that plays through the app's own queue and player (the
/// portable Watch and YouTube backends): MacLCAppModel hands itself over
/// once its stores exist.
public protocol MacLCAppModelClient: AnyObject {
    func connect(_ app: MacLCAppModel)
}
