/*****************************************************************************
 * MacLCPlayQueueView.swift: play queue, up next inspector, chapters and titles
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

/* Replaces VLCLibraryWindowSidebarRootViewController (VLCLibraryWindowSidebarRootView.xib),
 * VLCLibraryWindowPlayQueueSidebarViewController (VLCLibraryWindowPlayQueueView.xib),
 * MacLCUpNextViewController, VLCPlayQueueTableView, VLCPlayQueueDataSource,
 * and VLCPlayQueueMenuController. Used both as a full tab and inside the
 * player's inspector, so layout stays legible down to sidebar width (280 pt). */

import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// The Play Queue / Up Next view, with conditional Queue / Chapters (/ Titles)
/// segmented selector, reorderable list, empty state and floating glass footer.
public struct MacLCPlayQueueView: View {
    private enum SidebarTab: String, Hashable, CaseIterable {
        case queue = "Queue"
        case chapters = "Chapters"
        case titles = "Titles"
    }

    @Environment(MacLCAppModel.self) private var app
    @Environment(PlayerStore.self) private var player
    @Environment(PlayQueueStore.self) private var queue
    @Environment(LibraryStore.self) private var library
    @Environment(MediaTitlesStore.self) private var titlesStore: MediaTitlesStore?
    @Environment(ResumePromptStore.self) private var resumeStore: ResumePromptStore?

    @State private var selectedTab: SidebarTab = .queue
    @State private var selection: Set<Int> = []
    @State private var sortKey: QueueSortKey?
    @State private var sortAscending = true
    @State private var showingClearConfirmation = false
    @State private var showingFileImporter = false
    @State private var showingSavePlaylist = false
    @State private var savePlaylistName = ""
    @State private var itemsToSaveAsPlaylist: [MediaItem] = []

    @Environment(SettingsStore.self) private var settings
    /// The same switch as Settings > Interface, not a key of its own.
    private var showTrackNumbers: Bool {
        get { if case .bool(let on) = settings.value(for: Self.trackNumbersKey) { on } else { false } }
        nonmutating set { settings.setValue(.bool(newValue), for: Self.trackNumbersKey) }
    }
    private static let trackNumbersKey = "VLCDisplayTrackNumberPlayQueueKey"

    public init() {}

    private var availableTabs: [SidebarTab] {
        var tabs: [SidebarTab] = [.queue]
        if !player.chapters.isEmpty { tabs.append(.chapters) }
        if !(titlesStore?.titles.isEmpty ?? true) { tabs.append(.titles) }
        return tabs
    }

    private var isFiltering: Bool {
        !app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private nonisolated struct IndexedItem: Identifiable, Sendable {
        let key: String
        let index: Int
        let item: MediaItem
        var id: String { key }
    }

    private var indexedDisplayedItems: [IndexedItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var occurrences: [String: Int] = [:]
        return queue.items.enumerated().compactMap { index, item in
            let count = occurrences[item.id, default: 0]
            occurrences[item.id] = count + 1
            guard query.isEmpty
                    || item.title.localizedStandardContains(query)
                    || (item.displaySubtitle?.localizedStandardContains(query) ?? false) else {
                return nil
            }
            return IndexedItem(key: "\(item.id)#\(count)", index: index, item: item)
        }
    }

    private var summaryText: String {
        switch selectedTab {
        case .queue:
            let count = queue.items.count
            let countLabel = count == 1 ? String(localized: "1 item") : String(localized: "\(count) items")
            let total = queue.totalDuration
            return total > .zero ? "\(countLabel) · \(total.clock)" : countLabel
        case .chapters:
            let count = player.chapters.count
            return count == 1 ? "1 chapter" : "\(count) chapters"
        case .titles:
            let count = titlesStore?.titles.count ?? 0
            return count == 1 ? "1 title" : "\(count) titles"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            if resumeStore?.pendingOffer != nil {
                MacLCResumePromptBanner()
            }

            Divider()

            Group {
                switch selectedTab {
                case .queue:
                    queueBody
                case .chapters:
                    MacLCChaptersListView()
                case .titles:
                    MacLCTitlesListView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .maclcTabContent(id: selectedTab)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selectedTab == .queue {
                MacLCPlayQueueFooter(
                    sortKey: $sortKey,
                    sortAscending: $sortAscending,
                    onRequestClear: { showingClearConfirmation = true }
                )
            }
        }
        .onChange(of: availableTabs) { _, tabs in
            if !tabs.contains(selectedTab) {
                selectedTab = .queue
            }
        }
        .onChange(of: queue.items.count) { _, count in
            selection = selection.filter { $0 >= 0 && $0 < count }
        }
        .onChange(of: sortKey) { _, key in
            if key != nil { selection.removeAll() }
        }
        .onChange(of: sortAscending) { _, _ in
            if sortKey != nil { selection.removeAll() }
        }
        .dropDestination(for: URL.self) { urls, _ in
            handleImportedURLs(urls)
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.audiovisualContent, .audio, .movie],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                handleImportedURLs(urls)
            }
        }
        .confirmationDialog(
            "Clear play queue?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                queue.clear()
                selection.removeAll()
                sortKey = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All items will be removed from the play queue.")
        }
        .alert("Save as playlist", isPresented: $showingSavePlaylist) {
            TextField("Playlist name", text: $savePlaylistName)
            Button("Create") {
                let trimmed = savePlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    library.createPlaylist(named: trimmed, with: itemsToSaveAsPlaylist)
                }
            }
            .disabled(savePlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a name for the new playlist.")
        }
    }

    // MARK: - Header (SidebarRoot / Up Next header)

    private var headerBar: some View {
        VStack(spacing: 8) {
            if availableTabs.count > 1 {
                MacLCGlassTabBar(
                    items: availableTabs.map { .init(value: $0, title: $0.rawValue) },
                    selection: $selectedTab
                )
                .accessibilityLabel("Queue view")
            }

            HStack(spacing: 8) {
                Text(summaryText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                #if os(iOS)
                if selectedTab == .queue && !queue.items.isEmpty && !isFiltering {
                    EditButton()
                        .font(.subheadline)
                        .maclcHitTarget()
                }
                #endif

                Menu {
                    optionsMenuContent
                } label: {
                    Image(systemName: "ellipsis")
                        .maclcHitTarget()
                }
                .menuStyle(.button)
                .maclcGlassButton()
                .buttonBorderShape(.circle)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Play queue options")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var optionsMenuContent: some View {
        Button { queue.toggleShuffle() } label: {
            Label("Shuffle", systemImage: queue.isShuffled ? "checkmark" : "shuffle")
        }

        Menu {
            ForEach(RepeatMode.allCases, id: \.self) { mode in
                Button { setRepeatMode(mode) } label: {
                    if queue.repeatMode == mode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        } label: {
            Label("Repeat", systemImage: queue.repeatMode.symbol)
        }

        Menu {
            MacLCPlayQueueSortMenuContent(
                activeKey: $sortKey,
                ascending: $sortAscending
            ) { key, asc in
                selection.removeAll()
                queue.sort(by: key, ascending: asc)
            }
        } label: {
            Label("Sort play queue", systemImage: "arrow.up.arrow.down")
        }
        .disabled(queue.items.count < 2)

        Divider()

        Toggle(isOn: Binding(get: { showTrackNumbers }, set: { showTrackNumbers = $0 })) {
            Label("Show track numbers", systemImage: "number")
        }

        Button { showingFileImporter = true } label: {
            Label("Open media…", systemImage: "plus.circle")
        }

        Button {
            beginSavePlaylist(with: queue.items, suggestedName: "Up Next")
        } label: {
            Label("Save as playlist…", systemImage: "music.note.list")
        }
        .disabled(queue.items.isEmpty)

        Divider()

        Button(role: .destructive) {
            showingClearConfirmation = true
        } label: {
            Label("Clear play queue", systemImage: "trash")
        }
        .disabled(queue.items.isEmpty)
    }

    // MARK: - Queue list & empty state

    @ViewBuilder
    private var queueBody: some View {
        if queue.items.isEmpty {
            emptyQueueView
        } else if indexedDisplayedItems.isEmpty {
            ContentUnavailableView.search(text: app.searchText)
        } else {
            queueListView
        }
    }

    private var emptyQueueView: some View {
        ContentUnavailableView {
            Label("Nothing in the queue", systemImage: "list.and.film")
        } description: {
            Text("Drag video or audio files here, or open one, to start playing.")
        } actions: {
            Button {
                showingFileImporter = true
            } label: {
                Label("Open media…", systemImage: "plus")
                    .padding(.horizontal, 6)
                    .maclcHitTarget()
            }
            .maclcGlassButton(prominent: true)
        }
    }

    private var queueListView: some View {
        ScrollViewReader { proxy in
            queueList
                .onChange(of: queue.currentIndex) { _, newIndex in
                    if let newIndex,
                       let match = indexedDisplayedItems.first(where: { $0.index == newIndex }) {
                        withAnimation(.snappy(duration: 0.22)) {
                            proxy.scrollTo(match.key, anchor: .center)
                        }
                    }
                }
        }
    }

    private var rawQueueList: some View {
        let moveAction: ((IndexSet, Int) -> Void)? = isFiltering ? nil : { offsets, destination in
            moveItems(from: offsets, to: destination)
        }
        return List(selection: $selection) {
            ForEach(indexedDisplayedItems) { entry in
                queueRowView(index: entry.index, item: entry.item)
                    .tag(entry.index)
            }
            .onMove(perform: moveAction)
            .onDelete { offsets in
                deleteDisplayedItems(at: offsets)
            }
        }
        .listStyle(.plain)
    }

    private var queueList: some View {
        rawQueueList
            .onKeyPress(.return) {
                playFirstSelectedItem()
            }
            .onKeyPress(.delete) {
                removeSelectedItems()
            }
            .onKeyPress(.deleteForward) {
                removeSelectedItems()
            }
    }

    @ViewBuilder
    private func queueRowView(index: Int, item: MediaItem) -> some View {
        let isCurrent = queue.currentIndex == index
        let isPlayed = queue.currentIndex.map { index < $0 } ?? false
        let canPlayNext = canMoveToPlayNext(index: index)

        HStack(spacing: 4) {
            Button {
                queue.playItem(at: index)
            } label: {
                MacLCPlayQueueRow(
                    item: item,
                    isCurrent: isCurrent,
                    isPlayed: isPlayed,
                    showTrackNumber: showTrackNumbers
                )
            }
            .buttonStyle(.plain)

            Menu {
                itemContextMenu(index: index, item: item, canPlayNext: canPlayNext)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .maclcHitTarget()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Options for \(item.title)")
        }
        .contextMenu {
            itemContextMenu(index: index, item: item, canPlayNext: canPlayNext)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                removeItems(at: IndexSet(integer: index))
            } label: {
                Label("Remove", systemImage: "minus.circle")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if canPlayNext {
                Button {
                    moveToPlayNext(index: index)
                } label: {
                    Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                .tint(.accentColor)
            }
        }
    }

    @ViewBuilder
    private func itemContextMenu(index: Int, item: MediaItem, canPlayNext: Bool) -> some View {
        Button {
            queue.playItem(at: index)
        } label: {
            Label("Play", systemImage: "play")
        }

        if canPlayNext {
            Button {
                moveToPlayNext(index: index)
            } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
        }

        Button(role: .destructive) {
            removeItems(at: IndexSet(integer: index))
        } label: {
            Label("Remove from play queue", systemImage: "minus.circle")
        }

        Divider()

        Menu {
            Button("New playlist…") {
                beginSavePlaylist(with: [item], suggestedName: item.title)
            }
            ForEach(library.playlists) { playlist in
                Button(playlist.title) {
                    library.add([item], toPlaylist: playlist)
                }
            }
        } label: {
            Label("Add to playlist", systemImage: "music.note.list")
        }

        if let url = item.url {
            ShareLink(item: url)
        }

        #if os(macOS)
        if let url = item.url, url.isFileURL {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
        }
        #endif

        Divider()

        Button { showingFileImporter = true } label: {
            Label("Add file…", systemImage: "plus.circle")
        }

        Button {
            beginSavePlaylist(with: queue.items, suggestedName: "Up Next")
        } label: {
            Label("Save queue as playlist…", systemImage: "music.note.list")
        }

        Menu {
            MacLCPlayQueueSortMenuContent(
                activeKey: $sortKey,
                ascending: $sortAscending
            ) { key, asc in
                selection.removeAll()
                queue.sort(by: key, ascending: asc)
            }
        } label: {
            Label("Sort play queue", systemImage: "arrow.up.arrow.down")
        }
        .disabled(queue.items.count < 2)

        Button(role: .destructive) {
            showingClearConfirmation = true
        } label: {
            Label("Clear play queue", systemImage: "trash")
        }
    }

    // MARK: - Actions

    private func moveItems(from offsets: IndexSet, to destination: Int) {
        sortKey = nil
        var indices = Array(queue.items.indices)
        let previousSelection = selection
        indices.move(fromOffsets: offsets, toOffset: destination)
        selection = Set(indices.enumerated().compactMap { newOffset, oldOffset in
            previousSelection.contains(oldOffset) ? newOffset : nil
        })
        queue.move(from: offsets, to: destination)
    }

    private func removeItems(at offsets: IndexSet) {
        guard !offsets.isEmpty else { return }
        selection = Set(selection.compactMap { selectedIndex -> Int? in
            guard !offsets.contains(selectedIndex) else { return nil }
            let removedBefore = offsets.count(where: { $0 < selectedIndex })
            return selectedIndex - removedBefore
        })
        queue.remove(at: offsets)
    }

    private func deleteDisplayedItems(at offsets: IndexSet) {
        let displayed = indexedDisplayedItems
        let realOffsets = IndexSet(offsets.compactMap { displayed.indices.contains($0) ? displayed[$0].index : nil })
        removeItems(at: realOffsets)
    }

    private func canMoveToPlayNext(index: Int) -> Bool {
        guard queue.items.indices.contains(index) else { return false }
        if let current = queue.currentIndex {
            return index != current && index != current + 1
        }
        return index != 0
    }

    private func moveToPlayNext(index: Int) {
        guard canMoveToPlayNext(index: index) else { return }
        let destination = queue.currentIndex.map { $0 + 1 } ?? 0
        moveItems(from: IndexSet(integer: index), to: destination)
    }

    private func playFirstSelectedItem() -> KeyPress.Result {
        guard let index = selection.sorted().first, queue.items.indices.contains(index) else {
            return .ignored
        }
        queue.playItem(at: index)
        return .handled
    }

    private func removeSelectedItems() -> KeyPress.Result {
        let offsets = IndexSet(selection.filter { queue.items.indices.contains($0) })
        guard !offsets.isEmpty else { return .ignored }
        selection.removeAll()
        queue.remove(at: offsets)
        return .handled
    }

    private func setRepeatMode(_ target: RepeatMode) {
        queue.setRepeat(target)
    }

    private func beginSavePlaylist(with items: [MediaItem], suggestedName: String) {
        itemsToSaveAsPlaylist = items
        savePlaylistName = suggestedName
        showingSavePlaylist = true
    }

    private func handleImportedURLs(_ urls: [URL]) {
        let imported = urls.map(maclcMediaItem(from:))
        guard !imported.isEmpty else { return }
        if queue.items.isEmpty {
            app.play(imported)
        } else {
            queue.enqueue(imported)
        }
    }
}

// MARK: - Previews

#Preview("Play Queue") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let titles = MediaTitlesStore(backend: demo)
    let resume = ResumePromptStore(backend: demo)
    let _ = {
        app.queue.play(Array(app.library.videos.prefix(5)), startAt: 1)
        titles.titles = [
            MediaTitle(id: 0, name: "Main Feature", duration: .seconds(5_400)),
            MediaTitle(id: 1, name: "Behind the Scenes", duration: .seconds(1_320)),
        ]
        titles.selectedIndex = 0
    }()
    NavigationStack {
        MacLCPlayQueueView()
            .navigationTitle("Play Queue")
    }
    .maclcEnvironment(app)
    .environment(titles)
    .environment(resume)
}

#Preview("Inspector Sidebar (Empty)") {
    let app = MacLCDemoBackend.makeApp()
    MacLCPlayQueueView()
        .frame(width: 320, height: 560)
        .maclcEnvironment(app)
}
