/*****************************************************************************
 * MacLCPluginPlayerBackend.swift: the Mac player and queue for MacLCUI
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

/* PlayerBackend and PlayQueueBackend over MacLCPlayerBridge (the plugin's
 * VLCPlayerController and VLCPlayQueueController). Every bridge callback
 * copies the engine's state into the stores; values that did not change are
 * not written, so the periodic time ticks redraw only what shows the time. */

import Foundation

final class MacLCPluginPlayerBackend: PlayerBackend, PlayQueueBackend {
    private let bridge = MacLCPlayerBridge()
    private weak var playerStore: PlayerStore?
    private weak var queueStore: PlayQueueStore?
    private var secondaryID: String?

    init() {
        bridge.playerDidChange = { [weak self] in self?.syncPlayer() }
        bridge.queueDidChange = { [weak self] in self?.syncQueue() }
    }

    // MARK: Engine → stores

    private func syncPlayer() {
        guard let store = playerStore else { return }
        let state: PlaybackState = switch bridge.state {
        case .opening: bridge.bufferFill > 0 && bridge.bufferFill < 1 ? .buffering(Double(bridge.bufferFill)) : .opening
        case .playing: .playing
        case .paused: .paused
        case .failed: .failed("This media can't be played.")
        default: bridge.currentMedia == nil ? .idle : .stopped
        }
        set(&store.state, state)
        set(&store.current, bridge.currentMedia.map(Self.item))
        set(&store.isVideo, bridge.hasVideo)
        if !store.isScrubbing {
            set(&store.position, bridge.position)
            set(&store.time, .microseconds(bridge.time))
        }
        set(&store.length, .microseconds(max(bridge.length, 0)))
        set(&store.rate, Double(bridge.rate))
        set(&store.volume, Double(bridge.volume))
        set(&store.isMuted, bridge.muted)
        set(&store.isSeekable, bridge.seekable)
        set(&store.tracks, bridge.tracks.map { track in
            MediaTrack(id: track.identifier, kind: Self.kind(track.kind), name: track.name, isSelected: track.selected)
        })
        // Selection changes arrive one track at a time: drop the second
        // subtitle only once its track is gone (a new media, the end).
        if let id = secondaryID, !store.tracks.contains(where: { $0.id == id }) { secondaryID = nil }
        set(&store.secondarySubtitleID, secondaryID)
        set(&store.chapters, zip(bridge.chapterNames, bridge.chapterTimes).enumerated().map { index, chapter in
            MediaChapter(id: index, title: chapter.0, start: .microseconds(chapter.1.int64Value))
        })
        set(&store.chapterIndex, bridge.chapterIndex >= 0 ? bridge.chapterIndex : nil)
        set(&store.audioDelay, Double(bridge.audioDelay) / 1_000_000)
        set(&store.subtitleDelay, Double(bridge.subtitleDelay) / 1_000_000)
        set(&store.aspectRatio, bridge.aspectRatio)
        set(&store.abLoop, bridge.abLoopActive)
    }

    private func syncQueue() {
        guard let store = queueStore else { return }
        set(&store.items, bridge.queueItems.map(Self.item))
        set(&store.currentIndex, bridge.currentIndex >= 0 ? bridge.currentIndex : nil)
        let repeatMode: RepeatMode = switch bridge.repeatMode { case 1: .one; case 2: .all; default: .off }
        set(&store.repeatMode, repeatMode)
        set(&store.isShuffled, bridge.shuffled)
    }

    /// Observation notifies on every write, equal or not.
    private func set<T: Equatable>(_ target: inout T, _ value: T) {
        if target != value { target = value }
    }

    private static func item(_ media: MacLCBridgeMedia) -> MediaItem {
        let kind = media.url.flatMap(MacLCFileLibraryBackend.kind(of:))
            ?? (media.url?.isFileURL == false ? .stream : .unknown)
        return MediaItem(id: media.identifier, title: media.title, subtitle: media.artist ?? media.album,
                         url: media.url, kind: kind,
                         duration: media.duration > 0 ? .microseconds(media.duration) : nil,
                         artworkURL: media.artworkURL)
    }

    private static func kind(_ kind: MacLCBridgeTrackKind) -> TrackKind {
        switch kind {
        case .video: .video
        case .audio: .audio
        default: .subtitle
        }
    }

    // MARK: PlayerBackend

    func attach(_ store: PlayerStore) { playerStore = store; syncPlayer() }
    func togglePlayPause() { bridge.togglePlayPause() }
    func stop() { bridge.stop() }
    func seek(toPosition position: Double) { bridge.seek(toPosition: position) }
    func jump(by seconds: Double) { bridge.jump(bySeconds: seconds) }
    func setRate(_ rate: Double) { bridge.setRate(Float(rate)) }
    func setVolume(_ volume: Double) { bridge.setVolume(Float(volume)) }
    func setMuted(_ muted: Bool) { bridge.setMuted(muted) }
    func select(_ track: MediaTrack?, kind: TrackKind) {
        if kind == .subtitle {
            guard let track else {
                secondaryID = nil
                playerStore?.secondarySubtitleID = nil
                bridge.selectSubtitleTracks(withIdentifiers: [])
                return
            }
            if secondaryID == track.id {
                secondaryID = nil
            }
            let ids = secondaryID.map { [track.id, $0] } ?? [track.id]
            playerStore?.secondarySubtitleID = secondaryID
            bridge.selectSubtitleTracks(withIdentifiers: ids)
            return
        }
        let bridgeKind: MacLCBridgeTrackKind = switch kind { case .video: .video; case .audio: .audio; case .subtitle: .subtitle }
        bridge.selectTrack(withIdentifier: track?.id, kind: bridgeKind)
    }
    func selectSecondarySubtitle(_ track: MediaTrack?) {
        let currentPrimary = playerStore?.tracks.first {
            $0.kind == .subtitle && $0.isSelected && $0.id != secondaryID
        }
        guard let track else {
            secondaryID = nil
            playerStore?.secondarySubtitleID = nil
            bridge.selectSubtitleTracks(withIdentifiers: currentPrimary.map { [$0.id] } ?? [])
            return
        }
        if let currentPrimary, currentPrimary.id != track.id {
            secondaryID = track.id
            playerStore?.secondarySubtitleID = secondaryID
            bridge.selectSubtitleTracks(withIdentifiers: [currentPrimary.id, track.id])
        } else {
            secondaryID = nil
            playerStore?.secondarySubtitleID = nil
            bridge.selectSubtitleTracks(withIdentifiers: [track.id])
        }
    }
    func setSubtitleStyle(_ style: SubtitleStyle) {
        bridge.setSubtitleStyleTextScale(
            style.textScale,
            primaryAlignment: style.primaryAlignment,
            margin: style.primaryMargin,
            secondaryAlignment: style.secondaryAlignment.rawValue,
            secondaryMargin: style.secondaryMargin,
            color: style.color,
            outline: style.outline,
            backgroundOpacity: style.backgroundOpacity
        )
    }
    func selectChapter(_ index: Int) { bridge.selectChapter(index) }
    func setAudioDelay(_ seconds: Double) { bridge.setAudioDelay(Int64(seconds * 1_000_000)) }
    func setSubtitleDelay(_ seconds: Double) { bridge.setSubtitleDelay(Int64(seconds * 1_000_000)) }
    func setAspectRatio(_ ratio: String?) { bridge.setAspectRatio(ratio) }
    func setABLoop(_ on: Bool) { bridge.setABLoop(on) }
    func nextFrame() { bridge.nextFrame() }
    func takeSnapshot() { bridge.takeSnapshot() }
    func addSubtitleFile(_ url: URL, select: Bool) { bridge.addSubtitleFile(url, select: select) }
    func setVideoAdjust(_ adjust: VideoAdjust?) {
        let a = adjust ?? VideoAdjust()
        bridge.setVideoAdjustEnabled(adjust != nil, brightness: Float(a.brightness), contrast: Float(a.contrast),
                                     saturation: Float(a.saturation), hue: Float(a.hue), gamma: Float(a.gamma))
    }
    func setEqualizer(_ equalizer: Equalizer?) {
        let eq = equalizer ?? Equalizer()
        bridge.setEqualizerEnabled(equalizer != nil, preamp: Float(eq.preamp), bands: eq.bands.map { NSNumber(value: $0) })
    }
    // The plugin's own video window shows the video (MacLCAppModel.hostsVideo is false).
    func attachVideo(to view: AnyObject) {}
    func detachVideo(from view: AnyObject) {}

    // MARK: PlayQueueBackend

    func attach(_ store: PlayQueueStore) { queueStore = store; syncQueue() }
    func play(_ items: [MediaItem], startAt index: Int) {
        let playable = items.filter { $0.url != nil }
        guard !playable.isEmpty else { return }
        let start = items.indices.contains(index)
            ? items[..<index].reduce(0) { $0 + ($1.url != nil ? 1 : 0) }
            : 0
        bridge.play(playable.compactMap(\.url), titles: playable.map(\.title), startAt: min(start, playable.count - 1))
    }
    func enqueue(_ items: [MediaItem], next: Bool) {
        let playable = items.filter { $0.url != nil }
        bridge.enqueue(playable.compactMap(\.url), titles: playable.map(\.title), next: next)
    }
    func playItem(at index: Int) { bridge.playItem(at: index) }
    func remove(at offsets: IndexSet) { bridge.removeItems(at: offsets) }
    func move(from offsets: IndexSet, to destination: Int) { bridge.moveItems(at: offsets, to: destination) }
    func clear() { bridge.clearQueue() }
    func next() { bridge.playNext() }
    func previous() { bridge.playPrevious() }
    func setRepeat(_ mode: RepeatMode) {
        let value = switch mode { case .off: 0; case .one: 1; case .all: 2 }
        bridge.setRepeatMode(value)
    }
    func setShuffle(_ on: Bool) { bridge.setShuffled(on) }
    func sort(by key: QueueSortKey, ascending: Bool) {
        let index = switch key { case .title: 0; case .artist: 1; case .album: 2; case .duration: 3; case .url: 4 }
        bridge.sort(byKey: index, ascending: ascending)
    }
}
