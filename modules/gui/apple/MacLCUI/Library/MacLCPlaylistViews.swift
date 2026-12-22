/*****************************************************************************
 * MacLCPlaylistViews.swift: playlists and media groups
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

/* Replaces VLCLibraryPlaylistViewController, VLCLibraryPlaylistDataSource,
 * MacLCLibraryPlaylistsViewController, MacLCPlaylistDetailViewController,
 * VLCLibraryGroupsViewController, VLCLibraryGroupsDataSource, and the
 * playlist/library alerts in VLCLibraryController and MacLCLibraryActions. */

import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Playlist editing store (actions LibraryBackend does not yet expose)

/// Reordering and removing items inside a playlist, plus media-library
/// availability reporting for the startup warning alert.
public protocol PlaylistEditingBackend: AnyObject {
    func attach(_ store: PlaylistEditingStore)
    func playlistItems(in playlist: MediaGroup) async -> [MediaItem]
    func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int)
    func removeItems(in playlist: MediaGroup, at offsets: IndexSet)
    func libraryUnavailableReason() -> String?
    /// False where the engine cannot edit playlists (MacLCBasicExtras): the
    /// screens then read playlists from the library store.
    var editsPlaylists: Bool { get }
}

public extension PlaylistEditingBackend {
    var editsPlaylists: Bool { true }
}

@Observable
public final class PlaylistEditingStore {
    public var itemsByPlaylist: [String: [MediaItem]] = [:]
    public var libraryUnavailableReason: String?

    @ObservationIgnored let backend: any PlaylistEditingBackend

    public init(backend: any PlaylistEditingBackend) {
        self.backend = backend
        backend.attach(self)
        libraryUnavailableReason = backend.libraryUnavailableReason()
    }

    public func loadItems(in playlist: MediaGroup) async -> [MediaItem] {
        let loaded = await backend.playlistItems(in: playlist)
        itemsByPlaylist[playlist.id] = loaded
        return loaded
    }

    public func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int) {
        backend.moveItems(in: playlist, from: offsets, to: destination)
    }

    public func removeItems(in playlist: MediaGroup, at offsets: IndexSet) {
        backend.removeItems(in: playlist, at: offsets)
    }
}

/// In-memory playlist item storage for MacLCDemoBackend so previews and tests
/// can reorder and remove playlist tracks without a libvlc media library.
private enum DemoPlaylistStorage {
    static var itemsByBackend: [ObjectIdentifier: [String: [MediaItem]]] = [:]
    static var storesByBackend: [ObjectIdentifier: PlaylistEditingStore] = [:]
}

extension MacLCDemoBackend: PlaylistEditingBackend {
    public func attach(_ store: PlaylistEditingStore) {
        DemoPlaylistStorage.storesByBackend[ObjectIdentifier(self)] = store
    }

    public func playlistItems(in playlist: MediaGroup) async -> [MediaItem] {
        let key = ObjectIdentifier(self)
        if let cached = DemoPlaylistStorage.itemsByBackend[key]?[playlist.id] {
            return cached
        }
        let initial = await items(in: playlist)
        DemoPlaylistStorage.itemsByBackend[key, default: [:]][playlist.id] = initial
        return initial
    }

    public func moveItems(in playlist: MediaGroup, from offsets: IndexSet, to destination: Int) {
        let key = ObjectIdentifier(self)
        var list = DemoPlaylistStorage.itemsByBackend[key]?[playlist.id]
            ?? Array(Self.songs.prefix(playlist.itemCount))
        list.move(fromOffsets: offsets, toOffset: destination)
        DemoPlaylistStorage.itemsByBackend[key, default: [:]][playlist.id] = list
        DemoPlaylistStorage.storesByBackend[key]?.itemsByPlaylist[playlist.id] = list
    }

    public func removeItems(in playlist: MediaGroup, at offsets: IndexSet) {
        let key = ObjectIdentifier(self)
        var list = DemoPlaylistStorage.itemsByBackend[key]?[playlist.id]
            ?? Array(Self.songs.prefix(playlist.itemCount))
        list.remove(atOffsets: offsets)
        DemoPlaylistStorage.itemsByBackend[key, default: [:]][playlist.id] = list
        DemoPlaylistStorage.storesByBackend[key]?.itemsByPlaylist[playlist.id] = list
        if let library, let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
            library.playlists[index].itemCount = list.count
        }
    }

    public func libraryUnavailableReason() -> String? { nil }
}

// MARK: - Sorting & formatting helpers

private enum GroupSortKey: String, CaseIterable, Sendable {
    case title, itemCount, duration

    var label: String {
        switch self {
        case .title: String(localized: "Title")
        case .itemCount: String(localized: "Item count")
        case .duration: String(localized: "Duration")
        }
    }
}

private func sortedGroups(_ groups: [MediaGroup], by key: GroupSortKey, ascending: Bool) -> [MediaGroup] {
    // A strict order both ways: "!ordered" would call equal elements smaller
    // than each other, which sorted(by:) does not allow. Ties go by title.
    func compare(_ a: MediaGroup, _ b: MediaGroup) -> ComparisonResult {
        let result: ComparisonResult = switch key {
        case .title: a.title.localizedStandardCompare(b.title)
        case .itemCount: a.itemCount == b.itemCount ? .orderedSame : (a.itemCount < b.itemCount ? .orderedAscending : .orderedDescending)
        case .duration:
            (a.duration ?? .zero) == (b.duration ?? .zero) ? .orderedSame
                : ((a.duration ?? .zero) < (b.duration ?? .zero) ? .orderedAscending : .orderedDescending)
        }
        return result == .orderedSame && key != .title ? a.title.localizedStandardCompare(b.title) : result
    }
    return groups.sorted { compare($0, $1) == (ascending ? .orderedAscending : .orderedDescending) }
}

private func matchesSearch(_ group: MediaGroup, query: String) -> Bool {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return true }
    if group.title.localizedStandardContains(trimmed) { return true }
    if let subtitle = group.subtitle, subtitle.localizedStandardContains(trimmed) { return true }
    return false
}

private func matchesSearch(_ item: MediaItem, query: String) -> Bool {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return true }
    if item.title.localizedStandardContains(trimmed) { return true }
    if let subtitle = item.subtitle, subtitle.localizedStandardContains(trimmed) { return true }
    return false
}

private func groupSummaryText(count: Int, duration: Duration?) -> String {
    let countText = count == 1 ? String(localized: "1 item") : String(localized: "\(count) items")
    if let duration, duration > .zero {
        return "\(countText) · \(duration.clock)"
    }
    return countText
}

// MARK: - Playlists section

/// The Playlists library section: Grid or List of user playlists, create,
/// rename and delete alerts, and navigation into each playlist's track list.
public struct MacLCPlaylistsView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(PlaylistEditingStore.self) private var editingStore: PlaylistEditingStore?
    private var playlistEditor: PlaylistEditingStore? { editingStore?.backend.editsPlaylists == true ? editingStore : nil }

    @State private var viewMode: MacLCViewMode = .grid
    @State private var sortKey: GroupSortKey = .title
    @State private var sortAscending = true

    @State private var showingNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var renamingPlaylist: MediaGroup?
    @State private var renameText = ""
    @State private var deletingPlaylist: MediaGroup?
    @State private var showingLibraryUnavailable = false

    @AppStorage("MacLCSuppressMediaLibraryFailedAlert")
    private var suppressLibraryUnavailableAlert = false

    public init() {}

    private var displayedPlaylists: [MediaGroup] {
        let filtered = library.playlists.filter { matchesSearch($0, query: app.searchText) }
        return sortedGroups(filtered, by: sortKey, ascending: sortAscending)
    }

    public var body: some View {
        Group {
            if library.playlists.isEmpty {
                ContentUnavailableView {
                    Label("No playlists", systemImage: "music.note.list")
                } description: {
                    Text("Playlists keep songs and videos in the order you choose.")
                } actions: {
                    Button {
                        beginNewPlaylist()
                    } label: {
                        Label("New playlist…", systemImage: "plus")
                    }
                    .maclcGlassButton(prominent: true)
                }
            } else if displayedPlaylists.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    MacLCMediaGrid(displayedPlaylists, minWidth: 160) { playlist in
                        NavigationLink(value: playlist) {
                            MacLCGroupCard(group: playlist)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { playlistMenu(for: playlist) }
                    }
                    .padding(.vertical, 16)
                }
                .refreshable { library.refresh() }
            } else {
                List {
                    ForEach(displayedPlaylists) { playlist in
                        NavigationLink(value: playlist) {
                            MacLCGroupListRow(group: playlist) {
                                playlistMenu(for: playlist)
                            }
                        }
                        .contextMenu { playlistMenu(for: playlist) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deletingPlaylist = playlist
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                beginRename(playlist)
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                        }
                    }
                }
                .refreshable { library.refresh() }
            }
        }
        .navigationDestination(for: MediaGroup.self) { group in
            MacLCPlaylistDetailView(playlist: group).maclcPushedScreen()
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("View mode")

                Menu {
                    Picker("Sort by", selection: $sortKey) {
                        ForEach(GroupSortKey.allCases, id: \.self) { key in
                            Text(key.label).tag(key)
                        }
                    }
                    Divider()
                    Picker("Order", selection: $sortAscending) {
                        Text("Ascending").tag(true)
                        Text("Descending").tag(false)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    beginNewPlaylist()
                } label: {
                    Label("New playlist", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
        .alert("New playlist", isPresented: $showingNewPlaylist) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    library.createPlaylist(named: name)
                }
            }
            .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a name for the new playlist.")
        }
        .alert(
            "Rename playlist",
            isPresented: Binding(
                get: { renamingPlaylist != nil },
                set: { if !$0 { renamingPlaylist = nil } }
            ),
            presenting: renamingPlaylist
        ) { playlist in
            TextField("Playlist name", text: $renameText)
            Button("Rename") {
                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, trimmed != playlist.title {
                    library.rename(playlist, to: trimmed)
                }
                renamingPlaylist = nil
            }
            .disabled(isRenameDisabled(for: playlist))
            Button("Cancel", role: .cancel) { renamingPlaylist = nil }
        } message: { _ in
            Text("Enter a new name for this playlist.")
        }
        .confirmationDialog(
            deletingPlaylist.map { String(localized: "Delete “\($0.title)”?") } ?? String(localized: "Delete playlist?"),
            isPresented: Binding(
                get: { deletingPlaylist != nil },
                set: { if !$0 { deletingPlaylist = nil } }
            ),
            titleVisibility: .visible,
            presenting: deletingPlaylist
        ) { playlist in
            Button("Delete", role: .destructive) {
                library.delete(playlist)
                deletingPlaylist = nil
            }
            Button("Cancel", role: .cancel) { deletingPlaylist = nil }
        } message: { _ in
            Text("The songs and videos stay in your library.")
        }
        .alert("Media library unavailable", isPresented: $showingLibraryUnavailable) {
            Button("OK", role: .cancel) {}
            Button("Don't show again") {
                suppressLibraryUnavailableAlert = true
            }
        } message: {
            Text(playlistEditor?.libraryUnavailableReason
                 ?? "The media library could not be loaded. Library features will not be available.")
        }
        .onAppear {
            if playlistEditor?.libraryUnavailableReason != nil, !suppressLibraryUnavailableAlert {
                showingLibraryUnavailable = true
            }
        }
    }

    @ViewBuilder
    private func playlistMenu(for playlist: MediaGroup) -> some View {
        Button { playPlaylist(playlist, shuffled: false) } label: {
            Label("Play", systemImage: "play")
        }
        Button { playPlaylist(playlist, shuffled: true) } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        Button { enqueuePlaylist(playlist, next: true) } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { enqueuePlaylist(playlist, next: false) } label: {
            Label("Add to play queue", systemImage: "text.append")
        }
        Divider()
        Button { beginRename(playlist) } label: {
            Label("Rename…", systemImage: "pencil")
        }
        Button(role: .destructive) { deletingPlaylist = playlist } label: {
            Label("Delete playlist…", systemImage: "trash")
        }
    }

    private func beginNewPlaylist() {
        newPlaylistName = "Untitled Playlist"
        showingNewPlaylist = true
    }

    private func beginRename(_ playlist: MediaGroup) {
        renameText = playlist.title
        renamingPlaylist = playlist
    }

    private func isRenameDisabled(for playlist: MediaGroup) -> Bool {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == playlist.title
    }

    private func playPlaylist(_ playlist: MediaGroup, shuffled: Bool) {
        Task {
            let items = await loadItems(for: playlist)
            guard !items.isEmpty else { return }
            app.play(shuffled ? items.shuffled() : items)
        }
    }

    private func enqueuePlaylist(_ playlist: MediaGroup, next: Bool) {
        Task {
            let items = await loadItems(for: playlist)
            guard !items.isEmpty else { return }
            app.queue.enqueue(items, next: next)
        }
    }

    private func loadItems(for playlist: MediaGroup) async -> [MediaItem] {
        if let playlistEditor {
            return await playlistEditor.loadItems(in: playlist)
        }
        return await library.items(in: playlist)
    }
}

// MARK: - Playlist detail page

/// Detail screen for a single playlist: header with artwork, count, total
/// duration, Play/Shuffle/more controls, and a reorderable track list.
public struct MacLCPlaylistDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(PlaylistEditingStore.self) private var editingStore: PlaylistEditingStore?
    private var playlistEditor: PlaylistEditingStore? { editingStore?.backend.editsPlaylists == true ? editingStore : nil }
    @Environment(\.dismiss) private var dismiss

    private let initialPlaylist: MediaGroup
    @State private var localItems: [MediaItem] = []
    @State private var hasLoaded = false
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var showingDelete = false

    public init(playlist: MediaGroup) {
        self.initialPlaylist = playlist
    }

    private var currentPlaylist: MediaGroup {
        library.playlists.first { $0.id == initialPlaylist.id } ?? initialPlaylist
    }

    private var items: [MediaItem] {
        playlistEditor?.itemsByPlaylist[currentPlaylist.id] ?? localItems
    }

    private var isFiltering: Bool {
        !app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayedItems: [MediaItem] {
        items.filter { matchesSearch($0, query: app.searchText) }
    }

    /// Rows keep their position in the playlist: the same song can be in it
    /// twice, so the position, not the item's id, identifies a row.
    private var displayedEntries: [(offset: Int, item: MediaItem)] {
        items.enumerated().filter { matchesSearch($0.element, query: app.searchText) }.map { ($0.offset, $0.element) }
    }

    private var totalDuration: Duration {
        items.compactMap(\.duration).reduce(.zero, +)
    }

    public var body: some View {
        List {
            Section {
                MacLCGroupDetailHeader(
                    group: currentPlaylist,
                    detailText: groupSummaryText(count: items.count, duration: totalDuration),
                    canPlay: !items.isEmpty,
                    onPlay: { app.play(items) },
                    onShuffle: { app.play(items.shuffled()) }
                ) {
                    Button { app.queue.enqueue(items, next: true) } label: {
                        Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    .disabled(items.isEmpty)
                    Button { app.queue.enqueue(items) } label: {
                        Label("Add to play queue", systemImage: "text.append")
                    }
                    .disabled(items.isEmpty)
                    Divider()
                    Button {
                        renameText = currentPlaylist.title
                        showingRename = true
                    } label: {
                        Label("Rename…", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showingDelete = true
                    } label: {
                        Label("Delete playlist…", systemImage: "trash")
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if !hasLoaded {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 32)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else if items.isEmpty {
                Section {
                    ContentUnavailableView(
                        "This playlist is empty",
                        systemImage: "music.note.list",
                        description: Text("Add songs and videos with Add to Playlist in their menu.")
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else if displayedItems.isEmpty {
                Section {
                    ContentUnavailableView.search(text: app.searchText)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    playlistRowsSection
                }
            }
        }
        .navigationTitle(currentPlaylist.title)
        .toolbar {
            #if os(iOS)
            if !items.isEmpty && !isFiltering {
                ToolbarItem(placement: .automatic) {
                    EditButton()
                }
            }
            #endif
            ToolbarItem(placement: .automatic) {
                Menu {
                    Button {
                        renameText = currentPlaylist.title
                        showingRename = true
                    } label: {
                        Label("Rename…", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showingDelete = true
                    } label: {
                        Label("Delete playlist…", systemImage: "trash")
                    }
                } label: {
                    Label("Playlist options", systemImage: "ellipsis.circle")
                }
            }
        }
        .task(id: currentPlaylist.id) {
            await loadItems()
        }
        .refreshable {
            await loadItems()
        }
        .alert("Rename playlist", isPresented: $showingRename) {
            TextField("Playlist name", text: $renameText)
            Button("Rename") {
                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, trimmed != currentPlaylist.title {
                    library.rename(currentPlaylist, to: trimmed)
                }
            }
            .disabled(isRenameDisabled)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a new name for this playlist.")
        }
        .confirmationDialog(
            "Delete “\(currentPlaylist.title)”?",
            isPresented: $showingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                library.delete(currentPlaylist)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The songs and videos stay in your library.")
        }
    }

    private var isRenameDisabled: Bool {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == currentPlaylist.title
    }

    private var playlistRowsSection: some View {
        let moveAction: ((IndexSet, Int) -> Void)? = isFiltering ? nil : { offsets, destination in
            moveItems(from: offsets, to: destination)
        }
        return ForEach(Array(displayedEntries.enumerated()), id: \.element.offset) { index, entry in
            playlistRow(item: entry.item, position: entry.offset, displayIndex: index)
        }
        .onMove(perform: moveAction)
        .onDelete { offsets in
            removeDisplayedItems(at: offsets)
        }
    }

    @ViewBuilder
    private func playlistRow(item: MediaItem, position: Int, displayIndex: Int) -> some View {
        let isCurrent = player.current?.id == item.id
        HStack(spacing: 10) {
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .frame(width: 24)
                    .accessibilityLabel("Now playing")
            } else {
                Text("\(displayIndex + 1)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
            }
            Button {
                app.play(items, startAt: position)
            } label: {
                MacLCMediaRow(item: item, showsArtwork: true)
                    .fontWeight(isCurrent ? .semibold : .regular)
            }
            .buttonStyle(.plain)

            Menu {
                playlistItemMenu(item: item, position: position)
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
            playlistItemMenu(item: item, position: position)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                removeItem(at: position)
            } label: {
                Label("Remove", systemImage: "minus.circle")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                app.queue.enqueue([item], next: true)
            } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .tint(.accentColor)
        }
    }

    @ViewBuilder
    private func playlistItemMenu(item: MediaItem, position: Int) -> some View {
        Button {
            app.play(items, startAt: position)
        } label: {
            Label("Play", systemImage: "play")
        }
        Button { app.queue.enqueue([item], next: true) } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { app.queue.enqueue([item]) } label: {
            Label("Add to play queue", systemImage: "text.append")
        }
        Divider()
        Button { library.setFavorite(item, !item.isFavorite) } label: {
            Label(
                item.isFavorite ? "Remove from favorites" : "Add to favorites",
                systemImage: item.isFavorite ? "heart.slash" : "heart"
            )
        }
        if let url = item.url {
            ShareLink(item: url)
        }
        #if os(macOS)
        if let url = item.url, url.isFileURL {
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Label("Show in Finder", systemImage: "folder")
            }
        }
        #endif
        Divider()
        Button(role: .destructive) {
            removeItem(at: position)
        } label: {
            Label("Remove from playlist", systemImage: "minus.circle")
        }
    }

    private func loadItems() async {
        let fetched: [MediaItem]
        if let playlistEditor {
            fetched = await playlistEditor.loadItems(in: currentPlaylist)
        } else {
            fetched = await library.items(in: currentPlaylist)
        }
        localItems = fetched
        hasLoaded = true
    }

    private func moveItems(from offsets: IndexSet, to destination: Int) {
        if let playlistEditor {
            playlistEditor.moveItems(in: currentPlaylist, from: offsets, to: destination)
        }
        localItems.move(fromOffsets: offsets, toOffset: destination)
    }

    private func removeDisplayedItems(at offsets: IndexSet) {
        let entries = displayedEntries
        let realOffsets = IndexSet(offsets.filter { entries.indices.contains($0) }.map { entries[$0].offset })
        guard !realOffsets.isEmpty else { return }
        if let playlistEditor {
            playlistEditor.removeItems(in: currentPlaylist, at: realOffsets)
        }
        localItems.remove(atOffsets: realOffsets)
    }

    private func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        let offsets = IndexSet(integer: index)
        if let playlistEditor {
            playlistEditor.removeItems(in: currentPlaylist, at: offsets)
        }
        if localItems.indices.contains(index) {
            localItems.remove(atOffsets: offsets)
        }
    }
}

// MARK: - Media Groups section

/// The Groups library section: video/media groups in Grid or List mode,
/// pushing into each group's media list.
public struct MacLCGroupsView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    @State private var viewMode: MacLCViewMode = .grid
    @State private var sortKey: GroupSortKey = .title
    @State private var sortAscending = true

    public init() {}

    private var displayedGroups: [MediaGroup] {
        let filtered = library.videoGroups.filter { matchesSearch($0, query: app.searchText) }
        return sortedGroups(filtered, by: sortKey, ascending: sortAscending)
    }

    public var body: some View {
        Group {
            if library.videoGroups.isEmpty {
                ContentUnavailableView(
                    "No media groups",
                    systemImage: "rectangle.3.group",
                    description: Text("Your media groups will appear here.")
                )
            } else if displayedGroups.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    MacLCMediaGrid(displayedGroups, minWidth: 160) { group in
                        NavigationLink(value: group) {
                            MacLCGroupCard(group: group)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { groupMenu(for: group) }
                    }
                    .padding(.vertical, 16)
                }
                .refreshable { library.refresh() }
            } else {
                List {
                    ForEach(displayedGroups) { group in
                        NavigationLink(value: group) {
                            MacLCGroupListRow(group: group) {
                                groupMenu(for: group)
                            }
                        }
                        .contextMenu { groupMenu(for: group) }
                    }
                }
                .refreshable { library.refresh() }
            }
        }
        .navigationDestination(for: MediaGroup.self) { group in
            MacLCGroupDetailView(group: group).maclcPushedScreen()
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("View mode")

                Menu {
                    Picker("Sort by", selection: $sortKey) {
                        ForEach(GroupSortKey.allCases, id: \.self) { key in
                            Text(key.label).tag(key)
                        }
                    }
                    Divider()
                    Picker("Order", selection: $sortAscending) {
                        Text("Ascending").tag(true)
                        Text("Descending").tag(false)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
            }
        }
    }

    @ViewBuilder
    private func groupMenu(for group: MediaGroup) -> some View {
        Button { playGroup(group, shuffled: false) } label: {
            Label("Play", systemImage: "play")
        }
        Button { playGroup(group, shuffled: true) } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        Button { enqueueGroup(group, next: true) } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { enqueueGroup(group, next: false) } label: {
            Label("Add to play queue", systemImage: "text.append")
        }
    }

    private func playGroup(_ group: MediaGroup, shuffled: Bool) {
        Task {
            let items = await library.items(in: group)
            guard !items.isEmpty else { return }
            app.play(shuffled ? items.shuffled() : items)
        }
    }

    private func enqueueGroup(_ group: MediaGroup, next: Bool) {
        Task {
            let items = await library.items(in: group)
            guard !items.isEmpty else { return }
            app.queue.enqueue(items, next: next)
        }
    }
}

/// Detail screen for a media group: header with Play/Shuffle and the group's
/// items in Grid or List mode.
public struct MacLCGroupDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    public let group: MediaGroup
    @State private var items: [MediaItem] = []
    @State private var hasLoaded = false
    @State private var viewMode: MacLCViewMode = .grid

    public init(group: MediaGroup) {
        self.group = group
    }

    private var displayedItems: [MediaItem] {
        items.filter { matchesSearch($0, query: app.searchText) }
    }

    private var totalDuration: Duration {
        items.compactMap(\.duration).reduce(.zero, +)
    }

    public var body: some View {
        Group {
            if viewMode == .grid {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                            .padding(.horizontal, MacLCMetrics.sideInset)
                            .padding(.top, 12)
                        if !hasLoaded {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else if items.isEmpty {
                            ContentUnavailableView(
                                "This group is empty",
                                systemImage: "rectangle.3.group",
                                description: Text("No media items are in this group.")
                            )
                        } else if displayedItems.isEmpty {
                            ContentUnavailableView.search(text: app.searchText)
                        } else {
                            MacLCMediaGrid(displayedItems, minWidth: 200) { item in
                                MacLCMediaCard(item: item, context: items)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .refreshable { await loadItems() }
            } else {
                List {
                    Section {
                        header
                            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    if !hasLoaded {
                        Section {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, 32)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    } else if items.isEmpty {
                        Section {
                            ContentUnavailableView(
                                "This group is empty",
                                systemImage: "rectangle.3.group",
                                description: Text("No media items are in this group.")
                            )
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    } else if displayedItems.isEmpty {
                        Section {
                            ContentUnavailableView.search(text: app.searchText)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    } else {
                        Section {
                            ForEach(displayedItems) { item in
                                Button {
                                    app.play(items, startAt: items.firstIndex(of: item) ?? 0)
                                } label: {
                                    MacLCMediaRow(item: item)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { MacLCMediaMenu(items: [item]) }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        app.queue.enqueue([item], next: true)
                                    } label: {
                                        Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                                    }
                                    .tint(.accentColor)
                                }
                            }
                        }
                    }
                }
                .refreshable { await loadItems() }
            }
        }
        .navigationTitle(group.title)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("View mode")
            }
        }
        .task(id: group.id) {
            await loadItems()
        }
    }

    private var header: some View {
        MacLCGroupDetailHeader(
            group: group,
            detailText: groupSummaryText(count: items.count, duration: totalDuration),
            canPlay: !items.isEmpty,
            onPlay: { app.play(items) },
            onShuffle: { app.play(items.shuffled()) }
        ) {
            Button { app.queue.enqueue(items, next: true) } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .disabled(items.isEmpty)
            Button { app.queue.enqueue(items) } label: {
                Label("Add to play queue", systemImage: "text.append")
            }
            .disabled(items.isEmpty)
        }
    }

    private func loadItems() async {
        items = await library.items(in: group)
        hasLoaded = true
    }
}

// MARK: - Shared group header & list row

private struct MacLCGroupListRow<MenuContent: View>: View {
    let group: MediaGroup
    @ViewBuilder let menuContent: () -> MenuContent

    var body: some View {
        HStack(spacing: 12) {
            MacLCArtwork(
                url: group.artworkURL,
                symbol: MacLCGroupCard.symbol(group.kind),
                cornerRadius: 8
            )
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(group.subtitle ?? groupSummaryText(count: group.itemCount, duration: group.duration))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Menu {
                menuContent()
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .maclcHitTarget()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Options for \(group.title)")
        }
        .frame(minHeight: MacLCMetrics.hitTarget)
    }
}

/// Responsive detail header mirroring MacLCDetailHeaderView: side-by-side when
/// wide, stacked on compact screens, with glass Play/Shuffle/More controls.
private struct MacLCGroupDetailHeader<MoreMenu: View>: View {
    let group: MediaGroup
    let detailText: String
    let canPlay: Bool
    let onPlay: () -> Void
    let onShuffle: () -> Void
    @ViewBuilder let moreMenu: () -> MoreMenu

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 20) {
                artwork(size: 148)
                infoStack(alignment: .leading)
                Spacer(minLength: 0)
            }
            VStack(alignment: .center, spacing: 14) {
                artwork(size: 164)
                infoStack(alignment: .center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func artwork(size: CGFloat) -> some View {
        MacLCArtwork(
            url: group.artworkURL,
            symbol: MacLCGroupCard.symbol(group.kind),
            cornerRadius: MacLCMetrics.corner
        )
        .frame(width: size, height: size)
        .shadow(radius: 10, y: 4)
    }

    private func infoStack(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            Text(group.title)
                .font(.title2.bold())
                .lineLimit(2)
                .multilineTextAlignment(alignment == .center ? .center : .leading)
            Text(detailText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            MacLCGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onPlay) {
                        Label("Play", systemImage: "play.fill")
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(!canPlay)

                    Button(action: onShuffle) {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .maclcGlassButton()
                    .disabled(!canPlay)

                    Menu {
                        moreMenu()
                    } label: {
                        Image(systemName: "ellipsis")
                            .maclcHitTarget()
                    }
                    .menuIndicator(.hidden)
                    .maclcGlassButton()
                    .accessibilityLabel("More options")
                }
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Previews

#Preview("Playlists") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let editor = PlaylistEditingStore(backend: demo)
    NavigationStack {
        MacLCPlaylistsView()
            .navigationTitle("Playlists")
    }
    .maclcEnvironment(app)
    .environment(editor)
}

#Preview("Playlist Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let editor = PlaylistEditingStore(backend: demo)
    let playlist = app.library.playlists.first ?? MediaGroup(id: "playlist-1", kind: .playlist, title: "Favourites Mix", itemCount: 8)
    NavigationStack {
        MacLCPlaylistDetailView(playlist: playlist)
    }
    .maclcEnvironment(app)
    .environment(editor)
}

#Preview("Groups") {
    let app = MacLCDemoBackend.makeApp()
    let _ = {
        app.library.videoGroups = [
            MediaGroup(id: "group-1", kind: .videoGroup, title: "Documentaries", itemCount: 4, duration: .seconds(14_400)),
            MediaGroup(id: "group-2", kind: .videoGroup, title: "Travel Clips", itemCount: 6, duration: .seconds(5_400)),
            MediaGroup(id: "group-3", kind: .videoGroup, title: "Conference Talks", itemCount: 3, duration: .seconds(7_200)),
        ]
    }()
    NavigationStack {
        MacLCGroupsView()
            .navigationTitle("Groups")
    }
    .maclcEnvironment(app)
}
