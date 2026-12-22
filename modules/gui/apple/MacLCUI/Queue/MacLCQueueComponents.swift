/*****************************************************************************
 * MacLCQueueComponents.swift: play queue rows, footer, chapters, titles and resume prompt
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

/* Replaces VLCPlayQueueTableCellView (VLCPlayQueueTableCellView.xib),
 * MacLCUpNextCellView, VLCPlayQueueSortingMenuController,
 * VLCLibraryWindowChaptersSidebarViewController (VLCLibraryWindowChaptersView.xib),
 * VLCLibraryWindowTitlesSidebarViewController (VLCLibraryWindowTitlesView.xib),
 * and VLCResumeDialogController (ResumeDialog.xib). */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Titles store (PlayerStore does not yet expose disc/media titles)

/// One playable title inside multi-title media (such as a disc or container).
public struct MediaTitle: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var duration: Duration

    public init(id: Int, name: String, duration: Duration) {
        self.id = id
        self.name = name
        self.duration = duration
    }
}

public protocol MediaTitlesBackend: AnyObject {
    func attach(_ store: MediaTitlesStore)
    func selectTitle(_ index: Int)
}

@Observable
public final class MediaTitlesStore {
    public var titles: [MediaTitle] = []
    public var selectedIndex: Int?

    @ObservationIgnored let backend: any MediaTitlesBackend

    public init(backend: any MediaTitlesBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func selectTitle(_ index: Int) {
        backend.selectTitle(index)
    }
}

private enum DemoQueueSupportStorage {
    static var titlesStores: [ObjectIdentifier: MediaTitlesStore] = [:]
    static var resumeStores: [ObjectIdentifier: ResumePromptStore] = [:]
}

extension MacLCDemoBackend: MediaTitlesBackend {
    public func attach(_ store: MediaTitlesStore) {
        DemoQueueSupportStorage.titlesStores[ObjectIdentifier(self)] = store
    }

    public func selectTitle(_ index: Int) {
        guard let store = DemoQueueSupportStorage.titlesStores[ObjectIdentifier(self)],
              store.titles.indices.contains(index) else { return }
        store.selectedIndex = index
    }
}

// MARK: - Resume prompt store (VLCPlaybackContinuityController / ResumeDialog)

public struct MediaResumeOffer: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var position: Duration

    public init(id: String, title: String, position: Duration) {
        self.id = id
        self.title = title
        self.position = position
    }
}

public protocol ResumePromptBackend: AnyObject {
    func attach(_ store: ResumePromptStore)
    func resume(_ offer: MediaResumeOffer)
    func restart(_ offer: MediaResumeOffer)
    func setAlwaysResume(_ always: Bool)
}

@Observable
public final class ResumePromptStore {
    public var pendingOffer: MediaResumeOffer?
    public var alwaysResume = false

    @ObservationIgnored let backend: any ResumePromptBackend

    public init(backend: any ResumePromptBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func resume() {
        guard let offer = pendingOffer else { return }
        pendingOffer = nil
        backend.resume(offer)
    }

    public func restart() {
        guard let offer = pendingOffer else { return }
        pendingOffer = nil
        backend.restart(offer)
    }

    public func setAlwaysResume(_ on: Bool) {
        alwaysResume = on
        backend.setAlwaysResume(on)
    }
}

extension MacLCDemoBackend: ResumePromptBackend {
    public func attach(_ store: ResumePromptStore) {
        DemoQueueSupportStorage.resumeStores[ObjectIdentifier(self)] = store
    }

    public func resume(_ offer: MediaResumeOffer) {
        guard let player, player.length > .zero else { return }
        seek(toPosition: min(max(offer.position.seconds / player.length.seconds, 0), 1))
    }

    public func restart(_ offer: MediaResumeOffer) {
        seek(toPosition: 0)
    }

    public func setAlwaysResume(_ always: Bool) {}
}

// MARK: - Display helpers

extension QueueSortKey {
    public var title: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .duration: String(localized: "Duration")
        case .url: String(localized: "URL")
        }
    }
}

extension RepeatMode {
    public var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .all: String(localized: "All")
        case .one: String(localized: "One")
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .off: String(localized: "Repeat off")
        case .all: String(localized: "Repeat all")
        case .one: String(localized: "Repeat one")
        }
    }
}

/// Builds a MediaItem for a file or URL chosen via fileImporter or drag & drop.
func maclcMediaItem(from url: URL) -> MediaItem {
    let ext = url.pathExtension.lowercased()
    let kind: MediaKind
    if !url.isFileURL {
        kind = .stream
    } else if let type = UTType(filenameExtension: ext) {
        if type.conforms(to: .audio) {
            kind = .audio
        } else if type.conforms(to: .audiovisualContent) || type.conforms(to: .movie) {
            kind = .video
        } else {
            kind = .unknown
        }
    } else {
        kind = .unknown
    }
    let rawName = url.deletingPathExtension().lastPathComponent
    let title = rawName.isEmpty ? url.lastPathComponent : rawName
    return MediaItem(
        id: "imported-\(url.absoluteString)-\(UUID().uuidString)",
        title: title.isEmpty ? url.absoluteString : title,
        subtitle: url.isFileURL ? url.deletingLastPathComponent().lastPathComponent : url.host(),
        url: url,
        kind: kind
    )
}

// MARK: - Queue row (VLCPlayQueueTableCellView & MacLCUpNextCellView)

/// Compact row designed to fit cleanly from 280 pt sidebar width up to full width.
public struct MacLCPlayQueueRow: View {
    public let item: MediaItem
    public let isCurrent: Bool
    public let isPlayed: Bool
    public let showTrackNumber: Bool

    public init(item: MediaItem, isCurrent: Bool, isPlayed: Bool, showTrackNumber: Bool = false) {
        self.item = item
        self.isCurrent = isCurrent
        self.isPlayed = isPlayed
        self.showTrackNumber = showTrackNumber
    }

    private var displayTitle: String {
        if showTrackNumber, let number = item.trackNumber, number > 0 {
            return "\(number) · \(item.title)"
        }
        return item.title
    }

    public var body: some View {
        HStack(spacing: 10) {
            MacLCArtwork(
                url: item.artworkURL,
                symbol: item.kind.symbol,
                cornerRadius: 6
            )
            .frame(width: item.kind == .audio ? 40 : 56, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.callout.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isPlayed ? .secondary : .primary)
                    .lineLimit(1)

                if let subtitle = item.displaySubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }

            if let duration = item.duration, duration > .zero {
                Text(duration.clock)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .frame(minHeight: max(44, MacLCMetrics.hitTarget))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts: [String] = []
        if isCurrent { parts.append("Now playing") }
        parts.append(item.title)
        if let subtitle = item.displaySubtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if let duration = item.duration, duration > .zero { parts.append(duration.clock) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Sort menu (VLCPlayQueueSortingMenuController)

/// Sort key and direction controls mirroring VLCPlayQueueSortingMenuController.
public struct MacLCPlayQueueSortMenuContent: View {
    @Binding public var activeKey: QueueSortKey?
    @Binding public var ascending: Bool
    public let onSort: (QueueSortKey, Bool) -> Void

    public init(activeKey: Binding<QueueSortKey?>, ascending: Binding<Bool>,
                onSort: @escaping (QueueSortKey, Bool) -> Void) {
        self._activeKey = activeKey
        self._ascending = ascending
        self.onSort = onSort
    }

    public var body: some View {
        ForEach(QueueSortKey.allCases, id: \.self) { key in
            Button {
                activeKey = key
                onSort(key, ascending)
            } label: {
                if activeKey == key {
                    Label(key.title, systemImage: "checkmark")
                } else {
                    Text(key.title)
                }
            }
        }
        Divider()
        Button {
            let key = activeKey ?? .title
            activeKey = key
            ascending = true
            onSort(key, true)
        } label: {
            if activeKey != nil && ascending {
                Label("Ascending", systemImage: "checkmark")
            } else {
                Text("Ascending")
            }
        }
        Button {
            let key = activeKey ?? .title
            activeKey = key
            ascending = false
            onSort(key, false)
        } label: {
            if activeKey != nil && !ascending {
                Label("Descending", systemImage: "checkmark")
            } else {
                Text("Descending")
            }
        }
    }
}

// MARK: - Glass footer (VLCLibraryWindowPlayQueueSidebarViewController)

/// Floating Liquid Glass capsule bar at the bottom of the play queue:
/// Shuffle, Repeat (cycles via queue.cycleRepeat), Sort menu, Clear button.
public struct MacLCPlayQueueFooter: View {
    @Environment(PlayQueueStore.self) private var queue

    @Binding public var sortKey: QueueSortKey?
    @Binding public var sortAscending: Bool
    public let onRequestClear: () -> Void

    public init(sortKey: Binding<QueueSortKey?>, sortAscending: Binding<Bool>,
                onRequestClear: @escaping () -> Void) {
        self._sortKey = sortKey
        self._sortAscending = sortAscending
        self.onRequestClear = onRequestClear
    }

    public var body: some View {
        MacLCGlassGroup(spacing: 8) {
            HStack(spacing: 0) {
                Button {
                    queue.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(queue.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .maclcHover()
                .accessibilityLabel(queue.isShuffled ? "Shuffle on" : "Shuffle off")
                .help("Shuffle")

                Spacer(minLength: 4)

                Button {
                    queue.cycleRepeat()
                } label: {
                    Image(systemName: queue.repeatMode.symbol)
                        .foregroundStyle(queue.repeatMode != .off ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .maclcHover()
                .accessibilityLabel(queue.repeatMode.accessibilityLabel)
                .help("Repeat")

                Spacer(minLength: 4)

                Menu {
                    MacLCPlayQueueSortMenuContent(
                        activeKey: $sortKey,
                        ascending: $sortAscending
                    ) { key, asc in
                        queue.sort(by: key, ascending: asc)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .foregroundStyle(sortKey != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .maclcHitTarget()
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(queue.items.count < 2)
                .maclcHover()
                .accessibilityLabel("Sort play queue")
                .help("Sort play queue")

                Spacer(minLength: 4)

                Button(action: onRequestClear) {
                    Image(systemName: "trash")
                        .foregroundStyle(queue.items.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .disabled(queue.items.isEmpty)
                .maclcHover()
                .accessibilityLabel("Clear play queue")
                .help("Clear play queue")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .maclcGlassCapsule(interactive: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Chapters list (VLCLibraryWindowChaptersSidebarViewController)

/// Chapter list for the currently playing media; tapping a chapter seeks to it.
public struct MacLCChaptersListView: View {
    @Environment(PlayerStore.self) private var player

    public init() {}

    public var body: some View {
        if player.chapters.isEmpty {
            ContentUnavailableView(
                "No chapters",
                systemImage: "list.bullet.indent",
                description: Text("The current media has no chapters.")
            )
        } else {
            List {
                ForEach(Array(player.chapters.enumerated()), id: \.offset) { index, chapter in
                    let isCurrent = player.chapterIndex == index
                    Button {
                        player.selectChapter(index)
                    } label: {
                        HStack(spacing: 10) {
                            if isCurrent {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                                    .frame(width: 22)
                                    .accessibilityHidden(true)
                            } else {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(chapter.title)
                                    .font(.callout.weight(isCurrent ? .semibold : .regular))
                                    .lineLimit(1)
                                Text(chapter.start.clock)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if let length = chapterDuration(at: index), length > .zero {
                                Text(length.clock)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                        .frame(minHeight: MacLCMetrics.hitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(isCurrent ? "Current chapter, \(chapter.title), \(chapter.start.clock)"
                                        : "\(chapter.title), \(chapter.start.clock)")
                }
            }
            .listStyle(.plain)
        }
    }

    private func chapterDuration(at index: Int) -> Duration? {
        guard player.chapters.indices.contains(index) else { return nil }
        let start = player.chapters[index].start
        if index + 1 < player.chapters.count {
            let next = player.chapters[index + 1].start
            return next > start ? next - start : nil
        }
        return player.length > start ? player.length - start : nil
    }
}

// MARK: - Titles list (VLCLibraryWindowTitlesSidebarViewController)

/// Title list for disc or multi-title media; tapping a title switches to it.
public struct MacLCTitlesListView: View {
    @Environment(MediaTitlesStore.self) private var titlesStore: MediaTitlesStore?

    public init() {}

    public var body: some View {
        let titles = titlesStore?.titles ?? []
        if titles.isEmpty {
            ContentUnavailableView(
                "No titles",
                systemImage: "film.stack",
                description: Text("The current media has no separate titles.")
            )
        } else {
            List {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                    let isCurrent = titlesStore?.selectedIndex == index
                    Button {
                        titlesStore?.selectTitle(index)
                    } label: {
                        HStack(spacing: 10) {
                            if isCurrent {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                                    .frame(width: 22)
                                    .accessibilityHidden(true)
                            } else {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22)
                            }

                            Text(title.name)
                                .font(.callout.weight(isCurrent ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if title.duration > .zero {
                                Text(title.duration.clock)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                        .frame(minHeight: MacLCMetrics.hitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(isCurrent ? String(localized: "Current title, \(title.name)") : title.name)
                }
            }
            .listStyle(.plain)
        }
    }
}

// MARK: - Resume playback prompt (VLCPlaybackContinuityController / ResumeDialog)

/// Floating Liquid Glass resume prompt with a 10-second countdown, matching
/// VLCResumeDialogController.
public struct MacLCResumePromptBanner: View {
    @Environment(ResumePromptStore.self) private var resumeStore: ResumePromptStore?
    @State private var remainingSeconds = 10

    public init() {}

    public var body: some View {
        if let store = resumeStore, let offer = store.pendingOffer {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Continue playback")
                            .font(.headline)
                        Text("Playback of “\(offer.title)” will continue at \(offer.position.clock).")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(
                    "Always continue playback",
                    isOn: Binding(
                        get: { store.alwaysResume },
                        set: { store.setAlwaysResume($0) }
                    )
                )
                .font(.caption)

                // Buttons sit inside a floating glass card: use system bordered
                // styles instead of nested glass-on-glass, and stack cleanly at
                // narrow sidebar or compact widths so labels never truncate.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        restartButton(store)
                        Spacer(minLength: 4)
                        continueButton(store)
                    }
                    VStack(spacing: 8) {
                        continueButton(store, fullWidth: true)
                        restartButton(store, fullWidth: true)
                    }
                }
            }
            .padding(14)
            .maclcGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
            .padding(12)
            .task(id: offer.id) {
                remainingSeconds = 10
                while remainingSeconds > 0, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    remainingSeconds -= 1
                }
                if !Task.isCancelled, store.pendingOffer?.id == offer.id {
                    store.restart()
                }
            }
        }
    }

    private func restartButton(_ store: ResumePromptStore, fullWidth: Bool = false) -> some View {
        Button {
            store.restart()
        } label: {
            Text("Restart (\(remainingSeconds))")
                .lineLimit(1)
                .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: MacLCMetrics.hitTarget)
        }
        .buttonStyle(.bordered)
    }

    private func continueButton(_ store: ResumePromptStore, fullWidth: Bool = false) -> some View {
        Button {
            store.resume()
        } label: {
            Text("Continue playback")
                .lineLimit(1)
                .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: MacLCMetrics.hitTarget)
        }
        .buttonStyle(.borderedProminent)
    }
}
