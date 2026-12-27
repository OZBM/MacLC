/*****************************************************************************
 * MacLCLibVLCBackend.swift: player and play queue over libvlc 4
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

/* The app's engine on iOS, iPadOS and visionOS (and the standalone macOS
 * build of the app target): libvlc's public API, which this tree's libvlc 4
 * exposes with a callback table (struct libvlc_media_player_cbs) instead of
 * an event manager. Callbacks arrive on libvlc threads and hop to the main
 * actor. libvlc times are microseconds. The queue lives here in Swift: the
 * player plays one media at a time and on_media_stopping(EOS) moves on.
 * Built only with MACLC_LIBVLC (LibVLC.local.xcconfig, written by
 * make-libvlc-xcconfig.sh once libvlc is built for the platform). */

#if MACLC_LIBVLC
import CLibVLC
import Foundation
import MacLCUI
import SwiftUI
#if canImport(UIKit)
import UIKit
typealias MacLCPlatformView = UIView
#else
import AppKit
typealias MacLCPlatformView = NSView
#endif

public final class MacLCLibVLCBackend: PlayerBackend, PlayQueueBackend {
    private let instance: OpaquePointer
    private var player: OpaquePointer!
    private weak var playerStore: PlayerStore?
    private weak var queueStore: PlayQueueStore?
    /// One token per queue slot, parallel to the queue's items: identifies a
    /// slot even when the same media is queued twice.
    private var slots: [Int] = []
    /// Slot tokens in play order (shuffled or not).
    private var order: [Int] = []
    private var nextToken = 0
    /// The subtitle track shown second, next to the primary one.
    private var secondarySubtitleID: String?
    /// The playing file's sandbox access, held while it plays.
    private var scopedURL: URL?
    /// What libvlc's callbacks point to: a weak reference, so a callback
    /// queued while the backend goes away finds nil instead of freed memory.
    private final class Box { weak var backend: MacLCLibVLCBackend? }
    private let box = Box()
    /// libvlc's drawable for the backend's whole life. The player's video
    /// surfaces come and go (a track change, the player closing); they host
    /// this view instead of handing libvlc a new one, so a video output that
    /// opens between two surfaces still has somewhere to draw.
    private let videoContainer = MacLCPlatformView()

    public init(arguments: [String]) {
        // An option the core rejects makes libvlc_new fail: start without the
        // user's options rather than not at all.
        guard let instance = Self.makeInstance(["--no-video-title-show"] + arguments)
                ?? Self.makeInstance(["--no-video-title-show"]) else {
            fatalError("libvlc could not start")
        }
        self.instance = instance
        var callbacks = libvlc_media_player_cbs()
        callbacks.version = 0
        callbacks.on_state_changed = { opaque, state in
            MacLCLibVLCBackend.from(opaque) { $0.stateChanged(state) }
        }
        callbacks.on_position_changed = { opaque, time, position in
            MacLCLibVLCBackend.from(opaque) { $0.positionChanged(time: time, position: position) }
        }
        callbacks.on_length_changed = { opaque, length in
            MacLCLibVLCBackend.from(opaque) { $0.playerStore?.length = .microseconds(length) }
        }
        callbacks.on_rate_changed = { opaque, rate in
            MacLCLibVLCBackend.from(opaque) { $0.playerStore?.rate = Double(rate) }
        }
        callbacks.on_buffering_changed = { opaque, fill in
            MacLCLibVLCBackend.from(opaque) { backend in
                guard let store = backend.playerStore, store.state != .paused else { return }
                // fill is 0...1; at 1 the media plays again.
                if fill < 1 { store.state = .buffering(Double(min(max(fill, 0), 1))) }
                else if case .buffering = store.state { store.state = .playing }
            }
        }
        callbacks.on_track_list_changed = { opaque, _, _, _ in
            MacLCLibVLCBackend.from(opaque) { $0.reloadTracks() }
        }
        callbacks.on_track_selection_changed = { opaque, _, _, _ in
            MacLCLibVLCBackend.from(opaque) { $0.reloadTracks() }
        }
        callbacks.on_titles_changed = { opaque in
            MacLCLibVLCBackend.from(opaque) { $0.reloadChapters() }
        }
        callbacks.on_chapter_selection_changed = { opaque, _, _, _, index in
            MacLCLibVLCBackend.from(opaque) { $0.playerStore?.chapterIndex = Int(index) }
        }
        callbacks.on_media_stopping = { opaque, _, reason in
            let ended = reason == libvlc_stopping_reason_eos
            MacLCLibVLCBackend.from(opaque) { if ended { $0.advance() } }
        }
        // The table must outlive the player: libvlc keeps the pointer.
        table = UnsafeMutablePointer.allocate(capacity: 1)
        table.initialize(to: callbacks)
        box.backend = self
        player = libvlc_media_player_new(instance, table, Unmanaged.passRetained(box).toOpaque())
        #if canImport(UIKit)
        videoContainer.backgroundColor = .black
        videoContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Taps belong to the player (controls, drag to close), not to
        // libvlc's own tap recognizer for disc menus.
        videoContainer.isUserInteractionEnabled = false
        #else
        videoContainer.autoresizingMask = [.width, .height]
        #endif
        libvlc_media_player_set_nsobject(player, Unmanaged.passUnretained(videoContainer).toOpaque())
    }

    private let table: UnsafeMutablePointer<libvlc_media_player_cbs>

    private static func makeInstance(_ args: [String]) -> OpaquePointer? {
        var cArgs = args.map { strdup($0) }
        defer { cArgs.forEach { free($0) } }
        return cArgs.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buffer.count) {
                libvlc_new(Int32(buffer.count), $0)
            }
        }
    }

    isolated deinit {
        libvlc_media_player_release(player)
        libvlc_release(instance)
        table.deallocate()
        scopedURL?.stopAccessingSecurityScopedResource()
        // The player is gone, so no new callback can start; queued ones keep
        // their own reference to the box.
        Unmanaged.passUnretained(box).release()
    }

    /// Runs body on the main actor with the backend behind opaque, from any thread.
    nonisolated private static func from(_ opaque: UnsafeMutableRawPointer?,
                                         _ body: @escaping @MainActor (MacLCLibVLCBackend) -> Void) {
        guard let opaque else { return }
        // Retained here, released after body: the box outlives this block even
        // if the backend's deinit drops its own reference meanwhile.
        nonisolated(unsafe) let box = Unmanaged<Box>.fromOpaque(opaque).retain()
        DispatchQueue.main.async {
            defer { box.release() }
            if let backend = box.takeUnretainedValue().backend { body(backend) }
        }
    }

    // MARK: Events

    private func stateChanged(_ state: libvlc_state_t) {
        guard let store = playerStore else { return }
        switch state {
        case libvlc_Opening: store.state = .opening
        case libvlc_Playing: store.state = .playing
            store.isSeekable = libvlc_media_player_is_seekable(player)
        case libvlc_Paused: store.state = .paused
        case libvlc_Stopped, libvlc_Stopping: store.state = .stopped
        case libvlc_Error: store.state = .failed("This media can't be played.")
        default: store.state = .idle
        }
    }

    private func positionChanged(time: libvlc_time_t, position: Double) {
        guard let store = playerStore, !store.isScrubbing else { return }
        store.time = .microseconds(time)
        store.position = position
    }

    private func reloadTracks() {
        var tracks: [MediaTrack] = []
        for (type, kind) in [(libvlc_track_video, TrackKind.video), (libvlc_track_audio, .audio), (libvlc_track_text, .subtitle)] {
            guard let list = libvlc_media_player_get_tracklist(player, type, false) else { continue }
            for i in 0..<libvlc_media_tracklist_count(list) {
                guard let track = libvlc_media_tracklist_at(list, i)?.pointee else { continue }
                let name = track.psz_name.map { String(cString: $0) } ?? "Track \(i + 1)"
                tracks.append(MediaTrack(id: String(cString: track.psz_id), kind: kind, name: name,
                                         language: track.psz_language.map { String(cString: $0) },
                                         isSelected: track.selected))
            }
            libvlc_media_tracklist_delete(list)
        }
        playerStore?.tracks = tracks
        // Selection changes arrive one track at a time: drop the second
        // subtitle only once its track is gone (a new media, the end).
        if let id = secondarySubtitleID, !tracks.contains(where: { $0.id == id }) {
            secondarySubtitleID = nil
            playerStore?.secondarySubtitleID = nil
        }
        // The list empties when a media ends: keep the last answer until the
        // next media's tracks arrive, or the video surface would go and come back.
        if !tracks.isEmpty { playerStore?.isVideo = tracks.contains { $0.kind == .video } }
    }

    private func reloadChapters() {
        var descriptions: UnsafeMutablePointer<UnsafeMutablePointer<libvlc_chapter_description_t>?>?
        let count = libvlc_media_player_get_full_chapter_descriptions(player, -1, &descriptions)
        guard count > 0, let descriptions else { playerStore?.chapters = []; return }
        playerStore?.chapters = (0..<Int(count)).compactMap { i in
            guard let chapter = descriptions[i]?.pointee else { return nil }
            return MediaChapter(id: i, title: chapter.psz_name.map { String(cString: $0) } ?? "Chapter \(i + 1)",
                                start: .microseconds(chapter.i_time_offset))
        }
        libvlc_chapter_descriptions_release(descriptions, UInt32(count))
    }

    // MARK: PlayerBackend

    public func attach(_ store: PlayerStore) { playerStore = store }
    public func togglePlayPause() {
        if playerStore?.state == .playing { libvlc_media_player_set_pause(player, 1) }
        else if playerStore?.state == .paused { libvlc_media_player_set_pause(player, 0) }
        else { _ = libvlc_media_player_play(player) }
    }
    public func stop() { _ = libvlc_media_player_stop_async(player) }
    public func seek(toPosition position: Double) { _ = libvlc_media_player_set_position(player, position, false) }
    public func jump(by seconds: Double) {
        let now = libvlc_media_player_get_time(player)
        _ = libvlc_media_player_set_time(player, max(0, now + libvlc_time_t(seconds * 1_000_000)), false)
        playerStore?.osdMessage = nil
    }
    public func setRate(_ rate: Double) { _ = libvlc_media_player_set_rate(player, Float(rate)) }
    public func setVolume(_ volume: Double) {
        _ = libvlc_audio_set_volume(player, Int32(volume * 100))
        playerStore?.volume = volume
    }
    public func setMuted(_ muted: Bool) { libvlc_audio_set_mute(player, muted ? 1 : 0); playerStore?.isMuted = muted }
    public func select(_ track: MediaTrack?, kind: TrackKind) {
        if kind == .subtitle { selectSubtitles(primary: track?.id, secondary: track == nil ? nil : secondarySubtitleID); return }
        let type = switch kind { case .video: libvlc_track_video; case .audio: libvlc_track_audio; case .subtitle: libvlc_track_text }
        guard let track else { libvlc_media_player_unselect_track_type(player, type); return }
        guard let list = libvlc_media_player_get_tracklist(player, type, false) else { return }
        defer { libvlc_media_tracklist_delete(list) }
        for i in 0..<libvlc_media_tracklist_count(list) {
            if let t = libvlc_media_tracklist_at(list, i), String(cString: t.pointee.psz_id) == track.id {
                libvlc_media_player_select_track(player, t)
            }
        }
    }
    public func selectSecondarySubtitle(_ track: MediaTrack?) {
        let primary = playerStore?.tracks(.subtitle).first { $0.isSelected && $0.id != secondarySubtitleID }
        selectSubtitles(primary: primary?.id, secondary: track?.id)
    }
    /// The core shows at most two subtitle tracks; the first id is the primary.
    private func selectSubtitles(primary: String?, secondary: String?) {
        let ids = [primary, secondary == primary ? nil : secondary].compactMap { $0 }
        secondarySubtitleID = ids.count == 2 ? ids[1] : nil
        playerStore?.secondarySubtitleID = secondarySubtitleID
        if ids.isEmpty { libvlc_media_player_unselect_track_type(player, libvlc_track_text) }
        else { libvlc_media_player_select_tracks_by_ids(player, libvlc_track_text, ids.joined(separator: ",")) }
    }
    public func setSubtitleStyle(_ style: SubtitleStyle) {
        libvlc_video_set_spu_text_scale(player, Float(style.textScale) / 100)
        for (name, value) in [("primary-sub-alignment", style.primaryAlignment),
                              ("sub-margin", style.primaryMargin),
                              ("secondary-sub-margin", style.secondaryMargin),
                              ("secondary-sub-alignment", style.secondaryAlignment.rawValue),
                              ("freetype-color", style.color), ("freetype-outline-thickness", style.outline),
                              ("freetype-background-opacity", style.backgroundOpacity)] {
            _ = libvlc_video_set_spu_option(player, name, Int32(value))
        }
    }
    public func selectChapter(_ index: Int) { libvlc_media_player_set_chapter(player, Int32(index)) }
    public func setAudioDelay(_ seconds: Double) {
        _ = libvlc_audio_set_delay(player, libvlc_time_t(seconds * 1_000_000)); playerStore?.audioDelay = seconds
    }
    public func setSubtitleDelay(_ seconds: Double) {
        _ = libvlc_video_set_spu_delay(player, libvlc_time_t(seconds * 1_000_000)); playerStore?.subtitleDelay = seconds
    }
    public func setAspectRatio(_ ratio: String?) {
        libvlc_video_set_aspect_ratio(player, ratio); playerStore?.aspectRatio = ratio
    }
    public func setABLoop(_ on: Bool) {
        guard let store = playerStore else { return }
        if on {
            // A at the current time, B ten seconds later, as a quick loop.
            let a = libvlc_media_player_get_time(player)
            _ = libvlc_media_player_set_abloop_time(player, a, a + 10_000_000)
        } else {
            _ = libvlc_media_player_reset_abloop(player)
        }
        store.abLoop = on
    }
    public func nextFrame() { libvlc_media_player_next_frame(player) }
    public func takeSnapshot() {
        let folder = URL.documentsDirectory.appending(path: "Snapshots", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = libvlc_video_take_snapshot(player, 0, folder.path, 0, 0)
        playerStore?.osdMessage = "Snapshot saved"
    }
    public func addSubtitleFile(_ url: URL, select: Bool) {
        _ = libvlc_media_player_add_slave(player, libvlc_media_slave_type_subtitle, url.absoluteString, select)
    }
    public func setVideoAdjust(_ adjust: VideoAdjust?) {
        guard let adjust else { libvlc_video_set_adjust_int(player, UInt32(libvlc_adjust_Enable.rawValue), 0); return }
        libvlc_video_set_adjust_int(player, UInt32(libvlc_adjust_Enable.rawValue), 1)
        for (option, value) in [(libvlc_adjust_Brightness, adjust.brightness), (libvlc_adjust_Contrast, adjust.contrast),
                                (libvlc_adjust_Saturation, adjust.saturation), (libvlc_adjust_Hue, adjust.hue),
                                (libvlc_adjust_Gamma, adjust.gamma)] {
            libvlc_video_set_adjust_float(player, UInt32(option.rawValue), Float(value))
        }
    }
    public func setEqualizer(_ equalizer: Equalizer?) {
        guard let equalizer, let eq = libvlc_audio_equalizer_new() else {
            _ = libvlc_media_player_set_equalizer(player, nil); return
        }
        defer { libvlc_audio_equalizer_release(eq) }
        _ = libvlc_audio_equalizer_set_preamp(eq, Float(equalizer.preamp))
        for (band, amp) in equalizer.bands.enumerated() {
            _ = libvlc_audio_equalizer_set_amp_at_index(eq, Float(amp), UInt32(band))
        }
        _ = libvlc_media_player_set_equalizer(player, eq)
    }
    public func attachVideo(to view: AnyObject) {
        guard let host = view as? MacLCPlatformView else { return }
        videoContainer.removeFromSuperview()
        videoContainer.frame = host.bounds
        host.addSubview(videoContainer)
    }
    public func detachVideo(from view: AnyObject) {
        // A new surface can take the view before the old one goes away.
        if videoContainer.superview === view as? MacLCPlatformView { videoContainer.removeFromSuperview() }
    }

    // MARK: PlayQueueBackend

    public func attach(_ store: PlayQueueStore) { queueStore = store }

    public func play(_ items: [MediaItem], startAt index: Int) {
        queueStore?.items = items
        slots = items.map { _ in token() }
        order = slots
        if queueStore?.isShuffled == true, slots.indices.contains(index) {
            // The chosen item first, the rest in random order after it.
            let first = slots[index]
            order = [first] + slots.filter { $0 != first }.shuffled()
        }
        playItem(at: index)
    }
    public func enqueue(_ items: [MediaItem], next: Bool) {
        guard let queue = queueStore, !items.isEmpty else { return }
        let at = next ? (queue.currentIndex.map { $0 + 1 } ?? 0) : queue.items.count
        let tokens = items.map { _ in token() }
        queue.items.insert(contentsOf: items, at: at)
        slots.insert(contentsOf: tokens, at: at)
        if let current = queue.currentIndex, at <= current { queue.currentIndex = current + items.count }
        if queue.isShuffled {
            // Next: right after the current item. Later: anywhere still to come.
            let currentPosition = queue.currentIndex.flatMap { order.firstIndex(of: slots[$0]) } ?? -1
            if next {
                order.insert(contentsOf: tokens, at: currentPosition + 1)
            } else {
                for token in tokens { order.insert(token, at: Int.random(in: (currentPosition + 1)...order.count)) }
            }
        } else {
            order = slots
        }
        if queue.currentIndex == nil { playItem(at: at) }
    }
    public func playItem(at index: Int) {
        guard let queue = queueStore, queue.items.indices.contains(index) else { return }
        let item = queue.items[index]
        guard let url = item.url else { return }
        // Files from Open In, the Files app or a bookmarked folder are readable
        // only while their sandbox access is held.
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = url.isFileURL && url.startAccessingSecurityScopedResource() ? url : nil
        let media = url.isFileURL ? libvlc_media_new_path(url.path) : libvlc_media_new_location(url.absoluteString)
        guard let media else { playerStore?.state = .failed("This address can't be opened."); return }
        libvlc_media_player_set_media(player, media)
        libvlc_media_release(media)
        queue.currentIndex = index
        playerStore?.current = item
        playerStore?.isVideo = item.kind != .audio
        playerStore?.time = .zero
        playerStore?.position = 0
        playerStore?.length = item.duration ?? .zero
        _ = libvlc_media_player_play(player)
    }
    public func remove(at offsets: IndexSet) {
        guard let queue = queueStore else { return }
        let currentToken = queue.currentIndex.map { slots[$0] }
        let removed = Set(offsets.filter { slots.indices.contains($0) }.map { slots[$0] })
        queue.items.remove(atOffsets: offsets)
        slots.remove(atOffsets: offsets)
        order.removeAll { removed.contains($0) }
        queue.currentIndex = currentToken.flatMap { slots.firstIndex(of: $0) }
        if currentToken != nil, queue.currentIndex == nil { stop() }
    }
    public func move(from offsets: IndexSet, to destination: Int) {
        guard let queue = queueStore else { return }
        let currentToken = queue.currentIndex.map { slots[$0] }
        queue.items.move(fromOffsets: offsets, toOffset: destination)
        slots.move(fromOffsets: offsets, toOffset: destination)
        if !queue.isShuffled { order = slots }
        queue.currentIndex = currentToken.flatMap { slots.firstIndex(of: $0) }
    }
    public func clear() {
        stop()
        slots = []
        order = []
        queueStore?.items = []
        queueStore?.currentIndex = nil
        playerStore?.current = nil
    }
    public func next() { step(+1, wrapAlways: false) }
    public func previous() {
        // Within the first three seconds: previous item; later: restart this one.
        if libvlc_media_player_get_time(player) > 3_000_000 { seek(toPosition: 0) } else { step(-1, wrapAlways: false) }
    }
    public func setRepeat(_ mode: RepeatMode) { queueStore?.repeatMode = mode }
    public func setShuffle(_ on: Bool) {
        guard let queue = queueStore else { return }
        queue.isShuffled = on
        // On: what played stays played, the current item leads the rest.
        if on, let current = queue.currentIndex {
            order = [slots[current]] + slots.filter { $0 != slots[current] }.shuffled()
        } else {
            order = on ? slots.shuffled() : slots
        }
    }
    public func sort(by key: QueueSortKey, ascending: Bool) {
        guard let queue = queueStore else { return }
        let currentToken = queue.currentIndex.map { slots[$0] }
        let sorted = zip(queue.items, slots).sorted { lhs, rhs in
            let (a, b) = (lhs.0, rhs.0)
            let r: Bool = switch key {
            case .title: a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .artist, .album: (a.subtitle ?? "").localizedStandardCompare(b.subtitle ?? "") == .orderedAscending
            case .duration: (a.duration ?? .zero) < (b.duration ?? .zero)
            case .url: (a.url?.absoluteString ?? "") < (b.url?.absoluteString ?? "")
            }
            return ascending ? r : !r
        }
        queue.items = sorted.map(\.0)
        slots = sorted.map(\.1)
        if !queue.isShuffled { order = slots }
        queue.currentIndex = currentToken.flatMap { slots.firstIndex(of: $0) }
    }

    private func token() -> Int { nextToken += 1; return nextToken }

    /// End of a media: repeat one, next in order, or wrap with repeat all.
    private func advance() {
        if queueStore?.repeatMode == .one, let i = queueStore?.currentIndex { playItem(at: i); return }
        step(+1, wrapAlways: false)
    }

    private func step(_ delta: Int, wrapAlways: Bool) {
        guard let queue = queueStore, let current = queue.currentIndex, !order.isEmpty,
              let position = order.firstIndex(of: slots[current]) else { return }
        var next = position + delta
        if !order.indices.contains(next) {
            guard queue.repeatMode == .all || wrapAlways else {
                if delta > 0 { playerStore?.state = .stopped }
                return
            }
            next = (next + order.count) % order.count
        }
        if let index = slots.firstIndex(of: order[next]) { playItem(at: index) }
    }
}
#endif
