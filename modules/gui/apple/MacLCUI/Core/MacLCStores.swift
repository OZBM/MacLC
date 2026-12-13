/*****************************************************************************
 * MacLCStores.swift: observable state behind the shared screens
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

/* One store per area. Backends write the public vars; views read them and
 * call the methods, which forward to the backend. Main actor throughout. */

import Foundation
import Observation
import SwiftUI

@Observable
public final class PlayerStore {
    public var state: PlaybackState = .idle
    public var current: MediaItem?
    public var isVideo = false
    /// 0...1
    public var position = 0.0
    public var time: Duration = .zero
    public var length: Duration = .zero
    public var rate = 1.0
    public var volume = 1.0           // 0...2 (200 %)
    public var isMuted = false
    public var isSeekable = true
    public var tracks: [MediaTrack] = []
    /// The track shown as the second subtitle (backend writes it).
    public var secondarySubtitleID: String?
    /// Saved in UserDefaults under "MacLCSubtitleStyle" (JSON); a saved one is applied at init.
    public var subtitleStyle: SubtitleStyle
    public var chapters: [MediaChapter] = []
    public var chapterIndex: Int?
    public var audioDelay = 0.0       // seconds
    public var subtitleDelay = 0.0    // seconds
    public var aspectRatio: String?
    public var abLoop = false
    public var videoAdjust: VideoAdjust?
    public var equalizer: Equalizer?
    /// Short message shown over the video (volume, seek, rate...).
    public var osdMessage: String?
    /// Hidden while the user scrubs so backend ticks don't fight the slider.
    public var isScrubbing = false

    @ObservationIgnored let backend: any PlayerBackend
    @ObservationIgnored private let defaults: UserDefaults
    private static let subtitleStyleKey = "MacLCSubtitleStyle"

    public init(backend: any PlayerBackend, defaults: UserDefaults = .standard) {
        self.backend = backend
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.subtitleStyleKey)
            .flatMap { try? JSONDecoder().decode(SubtitleStyle.self, from: $0) }
        self.subtitleStyle = saved.map(Self.clamped) ?? SubtitleStyle()
        backend.attach(self)
        // Only a style the user set here: the engine's own settings stand otherwise.
        if saved != nil { backend.setSubtitleStyle(subtitleStyle) }
    }

    private static func clamped(_ style: SubtitleStyle) -> SubtitleStyle {
        var s = style
        s.textScale = min(max(s.textScale, 10), 500)
        s.margin = min(max(s.margin, 0), 500)
        s.topInset = s.topInset.map { min(max($0, 0), 500) }
        s.secondaryMargin = min(max(s.secondaryMargin, 0), 500)
        s.color = min(max(s.color, 0), 0xFFFFFF)
        let clippedOutline = min(max(s.outline, 0), 6)
        s.outline = ((clippedOutline + 1) / 2) * 2
        s.backgroundOpacity = min(max(s.backgroundOpacity, 0), 255)
        return s
    }

    public func tracks(_ kind: TrackKind) -> [MediaTrack] { tracks.filter { $0.kind == kind } }

    public func togglePlayPause() { backend.togglePlayPause() }
    public func stop() { backend.stop() }
    public func seek(to position: Double) { backend.seek(toPosition: min(max(position, 0), 1)) }
    public func jump(by seconds: Double) { backend.jump(by: seconds) }
    public func setRate(_ rate: Double) { backend.setRate(min(max(rate, 0.25), 4)) }
    public func setVolume(_ volume: Double) { backend.setVolume(min(max(volume, 0), 2)) }
    public func toggleMute() { backend.setMuted(!isMuted) }
    public func select(_ track: MediaTrack?, kind: TrackKind) { backend.select(track, kind: kind) }
    public func selectSecondarySubtitle(_ track: MediaTrack?) { backend.selectSecondarySubtitle(track) }
    public func setSubtitleStyle(_ style: SubtitleStyle) {
        rememberSubtitleStyle(style)
        backend.setSubtitleStyle(subtitleStyle)
    }

    /// Native menu changes have already been applied to the video output.
    func rememberSubtitleStyle(_ style: SubtitleStyle) {
        let clamped = Self.clamped(style)
        subtitleStyle = clamped
        if let data = try? JSONEncoder().encode(clamped) {
            defaults.set(data, forKey: Self.subtitleStyleKey)
        }
    }
    public func selectChapter(_ index: Int) { backend.selectChapter(index) }
    public func setAudioDelay(_ seconds: Double) { backend.setAudioDelay(seconds) }
    public func setSubtitleDelay(_ seconds: Double) { backend.setSubtitleDelay(seconds) }
    public func setAspectRatio(_ ratio: String?) { backend.setAspectRatio(ratio) }
    public func toggleABLoop() { backend.setABLoop(!abLoop) }
    public func nextFrame() { backend.nextFrame() }
    public func takeSnapshot() { backend.takeSnapshot() }
    public func addSubtitleFile(_ url: URL, select: Bool = true) { backend.addSubtitleFile(url, select: select) }
    public func setVideoAdjust(_ adjust: VideoAdjust?) { videoAdjust = adjust; backend.setVideoAdjust(adjust) }
    public func setEqualizer(_ eq: Equalizer?) { equalizer = eq; backend.setEqualizer(eq) }
}

@Observable
public final class PlayQueueStore {
    public var items: [MediaItem] = []
    public var currentIndex: Int?
    public var repeatMode: RepeatMode = .off
    public var isShuffled = false

    @ObservationIgnored let backend: any PlayQueueBackend

    public init(backend: any PlayQueueBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public var current: MediaItem? { currentIndex.flatMap { items.indices.contains($0) ? items[$0] : nil } }
    public var totalDuration: Duration { items.compactMap(\.duration).reduce(.zero, +) }

    public func play(_ items: [MediaItem], startAt index: Int = 0) { backend.play(items, startAt: index) }
    public func enqueue(_ items: [MediaItem], next: Bool = false) { backend.enqueue(items, next: next) }
    public func playItem(at index: Int) { backend.playItem(at: index) }
    public func remove(at offsets: IndexSet) { backend.remove(at: offsets) }
    public func move(from offsets: IndexSet, to destination: Int) { backend.move(from: offsets, to: destination) }
    public func clear() { backend.clear() }
    public func next() { backend.next() }
    public func previous() { backend.previous() }
    public func cycleRepeat() {
        let all = RepeatMode.allCases
        backend.setRepeat(all[(all.firstIndex(of: repeatMode)! + 1) % all.count])
    }
    public func setRepeat(_ mode: RepeatMode) { backend.setRepeat(mode) }
    public func toggleShuffle() { backend.setShuffle(!isShuffled) }
    public func sort(by key: QueueSortKey, ascending: Bool) { backend.sort(by: key, ascending: ascending) }
}

@Observable
public final class LibraryStore {
    public var videos: [MediaItem] = []
    public var recentVideos: [MediaItem] = []
    public var shows: [MediaGroup] = []
    public var videoGroups: [MediaGroup] = []
    public var songs: [MediaItem] = []
    public var recentSongs: [MediaItem] = []
    public var albums: [MediaGroup] = []
    public var artists: [MediaGroup] = []
    public var genres: [MediaGroup] = []
    public var playlists: [MediaGroup] = []
    public var folders: [URL] = []
    public var isScanning = false
    public var scanProgress: Double?

    @ObservationIgnored let backend: any LibraryBackend

    public init(backend: any LibraryBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public var isEmpty: Bool { videos.isEmpty && songs.isEmpty && playlists.isEmpty }

    public func refresh() { backend.refresh() }
    public func items(in group: MediaGroup) async -> [MediaItem] { await backend.items(in: group) }
    public func addFolder(_ url: URL) { backend.addFolder(url) }
    public func removeFolder(_ url: URL) { backend.removeFolder(url) }
    public func setFavorite(_ item: MediaItem, _ on: Bool) { backend.setFavorite(item, on) }
    public func delete(_ items: [MediaItem]) { backend.delete(items) }
    public func markWatched(_ item: MediaItem, _ on: Bool) { backend.markWatched(item, on) }
    public func createPlaylist(named name: String, with items: [MediaItem] = []) { backend.createPlaylist(named: name, with: items) }
    public func add(_ items: [MediaItem], toPlaylist playlist: MediaGroup) { backend.add(items, toPlaylist: playlist) }
    public func rename(_ group: MediaGroup, to name: String) { backend.rename(group, to: name) }
    public func delete(_ group: MediaGroup) { backend.delete(group) }
}

@Observable
public final class BrowseStore {
    public var locations: [BrowseLocation] = []

    @ObservationIgnored let backend: any BrowseBackend

    public init(backend: any BrowseBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func children(of location: BrowseLocation) async throws -> [MediaItem] {
        try await backend.children(of: location)
    }
    public func addBookmark(_ url: URL, name: String) { backend.addBookmark(url, name: name) }
    public func removeBookmark(_ location: BrowseLocation) { backend.removeBookmark(location) }
}

@Observable
public final class SettingsStore {
    public private(set) var sections: [SettingSection] = []
    /// Bumped on every write so views reading values through value(for:) redraw.
    private var revision = 0

    @ObservationIgnored let backend: any SettingsBackend

    public init(backend: any SettingsBackend) {
        self.backend = backend
        sections = backend.sections()
    }

    public func value(for id: String) -> SettingValue? {
        _ = revision
        return backend.value(for: id)
    }
    public func setValue(_ value: SettingValue, for id: String) {
        backend.setValue(value, for: id)
        revision += 1
    }
    public func resetAll() { backend.resetAll(); revision += 1 }
}

public enum MacLCPrompt: Identifiable {
    /// Name a new playlist made of these items.
    case newPlaylist([MediaItem], suggestedName: String)
    /// Confirm moving these files to the Trash (or deleting them on iOS).
    case delete([MediaItem])
    /// Media information for one item.
    case info(MediaItem)

    public var id: String {
        switch self {
        case .newPlaylist(let items, _): "new:" + items.map(\.id).joined(separator: ",")
        case .delete(let items): "delete:" + items.map(\.id).joined(separator: ",")
        case .info(let item): "info:" + item.id
        }
    }
}

/// The root object a MacLC app or the macOS plugin creates once.
@Observable
public final class MacLCAppModel {
    public let player: PlayerStore
    public let queue: PlayQueueStore
    public let library: LibraryStore
    public let browse: BrowseStore
    public let settings: SettingsStore
    public let extras: MacLCExtraStores
    public let addons: AddonsStore
    public let watch: WatchStore
    public let youtube: YouTubeStore
    /// The app opens on Watch.
    public var section: MacLCSection = .watchHome
    /// iPhone: which section of the Watch and YouTube groups their single tab shows.
    public var compactScope: [MacLCSection.Group: MacLCSection] = [:]
    /// The full-screen player is up (iPhone, iPad, visionOS; on the Mac the
    /// video window plays this role).
    public var isPlayerPresented = false
    public var searchText = ""
    /// A question a context menu asks; the root view presents it, because a
    /// menu's own views are gone once it closes.
    public var prompt: MacLCPrompt?
    /// False in the macOS plugin, whose own video window shows the video:
    /// play() then leaves the SwiftUI player down.
    public var hostsVideo = true
    /// What opening the player does when hostsVideo is false (the plugin
    /// brings its video window forward).
    @ObservationIgnored public var showExternalPlayer: () -> Void = {}
    /// The Support MacLC page (the .support section); nil where the app
    /// offers no giving.
    @ObservationIgnored public var supportPage: (() -> AnyView)?
    /// Called when a title page opens: counts it and answers whether to
    /// suggest a gift there now (rarely, a few times at most).
    @ObservationIgnored public var askForSupport: () -> Bool = { false }
    /// Opens the gift sheet.
    @ObservationIgnored public var openSupport: () -> Void = {}

    public init(backend: MacLCBackend) {
        player = PlayerStore(backend: backend.player)
        queue = PlayQueueStore(backend: backend.queue)
        library = LibraryStore(backend: backend.library)
        browse = BrowseStore(backend: backend.browse)
        settings = SettingsStore(backend: backend.settings)
        extras = MacLCExtraStores(backend: backend.extras)
        addons = AddonsStore(backend: backend.addons)
        watch = WatchStore(backend: backend.watch)
        youtube = YouTubeStore(backend: backend.youtube)
        (backend.watch as? MacLCAppModelClient)?.connect(self)
        (backend.youtube as? MacLCAppModelClient)?.connect(self)
    }

    /// Opens the Add-ons screen on the install sheet for a stremio:// link
    /// (or any add-on address) handed to MacLC.
    public func installAddon(from address: String) {
        section = .watchAddons
        addons.pendingAddress = address
    }

    /// Opens the YouTube video page for a youtube.com or youtu.be link;
    /// false when the link is not a YouTube video.
    public func openYouTubeLink(_ url: URL) -> Bool {
        guard let id = Self.youTubeVideoID(in: url) else { return false }
        section = .youtubeHome
        youtube.pendingVideo = YouTubeVideo(id: id, title: "")
        return true
    }

    nonisolated static func youTubeVideoID(in url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        var id: String?
        if host == "youtu.be" {
            id = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if parts.first == "watch" {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "v" }?.value
            } else if ["shorts", "live", "embed"].contains(parts.first ?? ""), parts.count > 1 {
                id = parts[1]
            }
        }
        guard let id, id.count == 11 else { return nil }
        return id
    }

    /// Plays items from any screen and brings the player up for video.
    public func play(_ items: [MediaItem], startAt index: Int = 0) {
        guard items.indices.contains(index) else { return }
        // A typed youtube.com or youtu.be address opens the video page, which plays it.
        if items.count == 1, let url = items[0].url, !url.isFileURL, openYouTubeLink(url) { return }
        queue.play(items, startAt: index)
        if items[index].kind == .video || items[index].kind == .stream { openPlayer() }
    }

    /// Plays item from its start, past any resume point the engine restores
    /// while it opens: the seek waits until it plays.
    public func startOver(_ item: MediaItem) {
        play([item])
        // shortcut: polls for up to 5 s; an "open from the beginning" flag on
        // PlayQueueBackend.play would avoid the wait.
        Task {
            for _ in 0..<50 {
                if player.state == .playing, player.current?.url == item.url { player.seek(to: 0); return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Brings the player up: the SwiftUI one, or the host's video window.
    public func openPlayer() {
        if hostsVideo { isPlayerPresented = true } else { showExternalPlayer() }
    }
}
