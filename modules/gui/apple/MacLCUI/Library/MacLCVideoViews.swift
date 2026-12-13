/*****************************************************************************
 * MacLCVideoViews.swift: videos, shows, movies and video detail screens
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

/* Replaces VLCLibraryVideoViewController, VLCLibraryVideoDataSource,
 * VLCLibraryMoviesDataSource, VLCLibraryShowsDataSource,
 * VLCLibraryVideoGroupDescriptor, VLCLibraryVideoTableViewDelegate,
 * MacLCLibraryVideosViewController, VLCLibraryCollectionView,
 * VLCLibraryCollectionViewMediaItemSupplementaryDetailView (+ .xib),
 * VLCLibraryTableView, VLCLibraryTableCellView (+ VLCLibraryVideoTableCellView.xib),
 * and VLCLibraryHeaderView for the Videos, Shows and Movies sections. */

import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

// MARK: - Sort Key

public enum MacLCVideoSortKey: String, CaseIterable, Identifiable, Sendable {
    case title
    case dateAdded
    case duration
    case year

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .title: "Title"
        case .dateAdded: "Date added"
        case .duration: "Duration"
        case .year: "Year"
        }
    }
}

// MARK: - Route Destination

struct MacLCVideoRouteDestination: View {
    var route: MacLCVideoRoute

    var body: some View {
        switch route {
        case .video(let item):
            MacLCVideoDetailView(item: item)
        case .show(let show):
            if show.id.hasPrefix(MacLCVideoLibraryView.folderShowIDPrefix) {
                MacLCFolderShowDetailView(show: show)
            } else {
                MacLCShowDetailView(show: show)
            }
        case .season(let show, let season):
            MacLCSeasonDetailView(show: show, season: season)
        case .group(let group):
            MacLCVideoGroupDetailView(group: group)
        case .recents:
            MacLCRecentVideosView()
        }
    }
}

/// The AppKit-hosted library can lose its value-based destination when its
/// window is hidden for playback and shown again. Keep the destination on
/// the link itself, including the links inside a show or season.
struct MacLCVideoLink<Label: View>: View {
    let route: MacLCVideoRoute
    @ViewBuilder var label: () -> Label

    var body: some View {
        #if os(macOS)
        NavigationLink {
            MacLCVideoRouteDestination(route: route).maclcPushedScreen()
        } label: {
            label()
        }
        #else
        NavigationLink(value: route, label: label)
        #endif
    }
}

// MARK: - Main Video Library View (Videos / Shows / Movies)

public struct MacLCVideoLibraryView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(VideoLibraryStore.self) private var videoLibrary: VideoLibraryStore?

    var section: MacLCSection

    @AppStorage private var viewMode: MacLCViewMode
    @AppStorage private var sortKey: MacLCVideoSortKey
    @AppStorage private var sortAscending: Bool
    @AppStorage private var cardMinWidth: Double

    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var showingNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistItems: [MediaItem] = []
    @State private var showingDeleteConfirmation = false
    @State private var pendingDeleteItems: [MediaItem] = []
    @State private var importingFolder = false

    public init(section: MacLCSection) {
        self.section = section
        self._viewMode = AppStorage(wrappedValue: .grid, "MacLC.viewMode.\(section.rawValue)")
        self._sortKey = AppStorage(wrappedValue: .title, "MacLC.sortKey.\(section.rawValue)")
        self._sortAscending = AppStorage(wrappedValue: true, "MacLC.sortAscending.\(section.rawValue)")
        self._cardMinWidth = AppStorage(wrappedValue: 220, "MacLC.cardMinWidth.\(section.rawValue)")
    }

    // MARK: Derived Data

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let folderShowIDPrefix = "folder-show:"

    static func folderShowName(for group: MediaGroup) -> String? {
        guard group.id.hasPrefix(folderShowIDPrefix) else { return nil }
        return String(group.id.dropFirst(folderShowIDPrefix.count))
    }

    static func episodes(forShow showName: String, in videos: [MediaItem]) -> [MediaItem] {
        let location = MacLCLibraryLocation.shared
        return videos.filter { item in
            guard let url = item.url else { return false }
            if case .episode(let show) = location.kind(of: url) {
                return show == showName
            }
            return false
        }
        .sorted { lhs, rhs in
            let lPath = lhs.url?.path(percentEncoded: false) ?? lhs.title
            let rPath = rhs.url?.path(percentEncoded: false) ?? rhs.title
            return lPath.localizedStandardCompare(rPath) == .orderedAscending
        }
    }

    private var rawVideosForSection: [MediaItem] {
        switch section {
        case .movies:
            let location = MacLCLibraryLocation.shared
            let base: [MediaItem]
            // An engine without a movie index (MacLCBasicExtras) has none: guess.
            if let videoLibrary, !videoLibrary.movies.isEmpty {
                base = videoLibrary.movies
            } else {
                let movieMatches = library.videos.filter {
                    $0.subtitle?.localizedCaseInsensitiveContains("movie") == true
                }
                base = movieMatches.isEmpty ? library.videos : movieMatches
            }
            let folderMovies = library.videos.filter { item in
                guard let url = item.url else { return false }
                return location.kind(of: url) == .movie
            }
            var seen = Set<String>()
            return (base + folderMovies).filter { item in
                if let url = item.url, location.isUnderTVShows(url) { return false }
                return seen.insert(item.id).inserted
            }
        default:
            return library.videos
        }
    }

    private var folderGroupedShows: [MediaGroup] {
        let location = MacLCLibraryLocation.shared
        var grouped: [String: [MediaItem]] = [:]
        for item in library.videos {
            guard let url = item.url,
                  case .episode(let show) = location.kind(of: url) else {
                continue
            }
            grouped[show, default: []].append(item)
        }
        return grouped.map { showName, items in
            let sorted = items.sorted {
                let lPath = $0.url?.path(percentEncoded: false) ?? $0.title
                let rPath = $1.url?.path(percentEncoded: false) ?? $1.title
                return lPath.localizedStandardCompare(rPath) == .orderedAscending
            }
            let totalDuration = sorted.compactMap(\.duration).reduce(.zero, +)
            return MediaGroup(
                id: Self.folderShowIDPrefix + showName,
                kind: .show,
                title: showName,
                subtitle: countLabel(sorted.count, singular: "episode", plural: "episodes"),
                artworkURL: sorted.first(where: { $0.artworkURL != nil })?.artworkURL,
                itemCount: sorted.count,
                duration: totalDuration > .zero ? totalDuration : nil,
                year: sorted.compactMap(\.year).min()
            )
        }
    }

    private var rawShowsForSection: [MediaGroup] {
        library.shows.isEmpty ? folderGroupedShows : library.shows
    }

    private var filteredVideos: [MediaItem] {
        sortMediaItems(filterMediaItems(rawVideosForSection))
    }

    private var filteredRecents: [MediaItem] {
        guard section == .videos else { return [] }
        return filterMediaItems(library.recentVideos)
    }

    private var filteredVideoGroups: [MediaGroup] {
        guard section == .videos else { return [] }
        return sortGroups(filterGroups(library.videoGroups))
    }

    private var filteredShows: [MediaGroup] {
        sortGroups(filterGroups(rawShowsForSection))
    }

    private var availableSortKeys: [MacLCVideoSortKey] {
        section == .shows ? [.title, .duration, .year] : MacLCVideoSortKey.allCases
    }

    private var selectedMediaItems: [MediaItem] {
        filteredVideos.filter { selectedIDs.contains($0.id) }
    }

    private var selectedShows: [MediaGroup] {
        filteredShows.filter { selectedIDs.contains($0.id) }
    }

    private var allSelectableIDs: [String] {
        section == .shows ? filteredShows.map(\.id) : filteredVideos.map(\.id)
    }

    private var sectionIsEmpty: Bool {
        switch section {
        case .shows: rawShowsForSection.isEmpty
        case .movies: rawVideosForSection.isEmpty
        default: library.videos.isEmpty && library.recentVideos.isEmpty && library.videoGroups.isEmpty
        }
    }

    private var searchYieldedNothing: Bool {
        guard !searchQuery.isEmpty else { return false }
        switch section {
        case .shows: return filteredShows.isEmpty
        case .movies: return filteredVideos.isEmpty
        default: return filteredVideos.isEmpty && filteredRecents.isEmpty && filteredVideoGroups.isEmpty
        }
    }

    // MARK: Body

    public var body: some View {
        Group {
            if sectionIsEmpty {
                emptyStateView
            } else if searchYieldedNothing {
                ContentUnavailableView.search(text: app.searchText)
            } else if section == .shows {
                showsContent
            } else {
                videosOrMoviesContent
            }
        }
        #if !os(macOS)
        .navigationDestination(for: MacLCVideoRoute.self) { route in
            MacLCVideoRouteDestination(route: route).maclcPushedScreen()
        }
        #endif
        .toolbar {
            toolbarItems
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                batchActionBar
                    .padding(.horizontal, MacLCMetrics.sideInset)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: isSelecting)
        .onChange(of: section) {
            isSelecting = false
            selectedIDs.removeAll()
        }
        .onChange(of: isSelecting) {
            if !isSelecting { selectedIDs.removeAll() }
        }
        .fileImporter(isPresented: $importingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                library.addFolder(url)
                library.refresh()
                videoLibrary?.refresh()
            }
        }
        .alert("New playlist", isPresented: $showingNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) {
                newPlaylistName = ""
                pendingPlaylistItems = []
            }
            Button("Create") {
                let trimmed = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                library.createPlaylist(named: trimmed.isEmpty ? "New playlist" : trimmed,
                                       with: pendingPlaylistItems)
                newPlaylistName = ""
                pendingPlaylistItems = []
                isSelecting = false
            }
        }
        .confirmationDialog(
            pendingDeleteItems.count == 1
                ? "Delete “\(pendingDeleteItems[0].title)”?"
                : "Delete \(pendingDeleteItems.count) videos?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                library.delete(pendingDeleteItems)
                pendingDeleteItems = []
                selectedIDs.removeAll()
                isSelecting = false
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteItems = []
            }
        } message: {
            Text("The selected items will be removed from your library.")
        }
    }

    // MARK: Empty State

    private var emptyStateView: some View {
        let title: String
        let symbol: String
        let message: String
        switch section {
        case .shows:
            title = "No shows"
            symbol = "tv"
            message = "Name episodes like “Show Name S01E02” and they are grouped here."
        case .movies:
            title = "No movies"
            symbol = "movieclapper"
            message = "Movies in your library folders appear here."
        default:
            title = "No videos"
            symbol = "film"
            message = "Videos in your library folders appear here."
        }
        return ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            MacLCGlassGroup(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        importingFolder = true
                    } label: {
                        Label("Add folder…", systemImage: "folder.badge.plus")
                    }
                    .maclcGlassButton(prominent: true)

                    Button {
                        library.refresh()
                        videoLibrary?.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .maclcGlassButton()
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Picker("View mode", selection: $viewMode) {
                ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("View mode")
        }

        ToolbarItem(placement: .automatic) {
            Menu {
                Picker("Sort by", selection: $sortKey) {
                    ForEach(availableSortKeys) { key in
                        Text(key.title).tag(key)
                    }
                }
                Divider()
                Picker("Order", selection: $sortAscending) {
                    Label("Ascending", systemImage: "arrow.up").tag(true)
                    Label("Descending", systemImage: "arrow.down").tag(false)
                }
                if viewMode == .grid {
                    Divider()
                    Button {
                        cardMinWidth = min(cardMinWidth + 30, 340)
                    } label: {
                        Label("Larger items", systemImage: "plus.magnifyingglass")
                    }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(cardMinWidth >= 340)

                    Button {
                        cardMinWidth = max(cardMinWidth - 30, 150)
                    } label: {
                        Label("Smaller items", systemImage: "minus.magnifyingglass")
                    }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(cardMinWidth <= 150)
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityLabel("Sort options")
        }

        ToolbarItem(placement: .primaryAction) {
            if isSelecting {
                Button("Done") {
                    isSelecting = false
                }
                .keyboardShortcut(.cancelAction)
            } else {
                Button("Select") {
                    isSelecting = true
                }
                .disabled(allSelectableIDs.isEmpty)
            }
        }
    }

    // MARK: Videos & Movies Content

    @ViewBuilder
    private var videosOrMoviesContent: some View {
        if viewMode == .grid {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if section == .videos, !isSelecting, searchQuery.isEmpty, !filteredRecents.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            MacLCShelfHeader("Recents") {
                                MacLCRecentVideosView()
                            }
                            MacLCShelf(items: filteredRecents, cardWidth: 240)
                        }
                    }

                    if section == .videos, !filteredVideoGroups.isEmpty {
                        videoGroupsShelf
                    }

                    if !filteredVideos.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            if section == .videos, (!filteredRecents.isEmpty || !filteredVideoGroups.isEmpty) {
                                HStack {
                                    Text("Library")
                                        .font(.title2.bold())
                                        .accessibilityAddTraits(.isHeader)
                                    Spacer()
                                    Text(countLabel(filteredVideos.count, singular: "video", plural: "videos"))
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, MacLCMetrics.sideInset)
                            }
                            MacLCMediaGrid(filteredVideos, minWidth: CGFloat(cardMinWidth)) { item in
                                MacLCVideoGridCell(
                                    item: item,
                                    context: filteredVideos,
                                    isSelecting: isSelecting,
                                    isSelected: selectedIDs.contains(item.id),
                                    onToggleSelect: { toggleSelection(item.id) }
                                )
                            }
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .refreshable {
                library.refresh()
                videoLibrary?.refresh()
            }
        } else {
            VStack(spacing: 0) {
                if section == .videos, !filteredVideoGroups.isEmpty {
                    compactGroupsBar
                    Divider()
                }
                MacLCVideoTableView(
                    videos: filteredVideos,
                    recents: (section == .videos && searchQuery.isEmpty && !isSelecting) ? filteredRecents : [],
                    isSelecting: isSelecting,
                    selectedIDs: $selectedIDs,
                    onRefresh: {
                        library.refresh()
                        videoLibrary?.refresh()
                    }
                )
            }
        }
    }

    private var videoGroupsShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Groups")
                .font(.title2.bold())
                .padding(.horizontal, MacLCMetrics.sideInset)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(filteredVideoGroups) { group in
                        MacLCVideoLink(route: .group(group)) {
                            MacLCGroupCard(group: group)
                                .frame(width: 170)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            videoGroupMenu(group)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, MacLCMetrics.sideInset)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private var compactGroupsBar: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(filteredVideoGroups) { group in
                    MacLCVideoLink(route: .group(group)) {
                        Label(group.title, systemImage: "rectangle.3.group")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.quaternary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { videoGroupMenu(group) }
                }
            }
            .padding(.horizontal, MacLCMetrics.sideInset)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func videoGroupMenu(_ group: MediaGroup) -> some View {
        Button {
            Task {
                let items = await items(in: group)
                app.play(items)
            }
        } label: {
            Label("Play", systemImage: "play")
        }
        Button {
            Task {
                let items = await items(in: group)
                app.queue.enqueue(items, next: true)
            }
        } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button {
            Task {
                let items = await items(in: group)
                app.queue.enqueue(items)
            }
        } label: {
            Label("Add to play queue", systemImage: "text.append")
        }
    }

    // MARK: Shows Content

    @ViewBuilder
    private var showsContent: some View {
        if viewMode == .grid {
            ScrollView {
                MacLCMediaGrid(filteredShows, minWidth: CGFloat(cardMinWidth)) { show in
                    if isSelecting {
                        Button {
                            toggleSelection(show.id)
                        } label: {
                            MacLCShowLabel(show: show, grid: true)
                                .overlay(alignment: .topTrailing) {
                                    MacLCSelectionBadge(isSelected: selectedIDs.contains(show.id))
                                        .padding(8)
                                }
                                .overlay {
                                    if selectedIDs.contains(show.id) {
                                        RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                                            .strokeBorder(.tint, lineWidth: 3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selectedIDs.contains(show.id) ? .isSelected : [])
                    } else {
                        MacLCVideoLink(route: .show(show)) {
                            MacLCShowLabel(show: show, grid: true)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            videoGroupMenu(show)
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .refreshable {
                library.refresh()
                videoLibrary?.refresh()
            }
        } else {
            List {
                ForEach(filteredShows) { show in
                    if isSelecting {
                        Button {
                            toggleSelection(show.id)
                        } label: {
                            HStack(spacing: 12) {
                                MacLCSelectionBadge(isSelected: selectedIDs.contains(show.id))
                                MacLCShowLabel(show: show, grid: false)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        MacLCVideoLink(route: .show(show)) {
                            MacLCShowLabel(show: show, grid: false)
                        }
                        .contextMenu {
                            videoGroupMenu(show)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                Task {
                                    let items = await items(in: show)
                                    app.queue.enqueue(items, next: true)
                                }
                            } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
            .refreshable {
                library.refresh()
                videoLibrary?.refresh()
            }
        }
    }

    // MARK: Batch Action Bar

    private var batchActionBar: some View {
        let count = selectedIDs.count
        let allSelected = !allSelectableIDs.isEmpty && count == allSelectableIDs.count

        return HStack(spacing: 12) {
            Button {
                if allSelected {
                    selectedIDs.removeAll()
                } else {
                    selectedIDs = Set(allSelectableIDs)
                }
            } label: {
                Text(allSelected ? "Deselect all" : "Select all")
                    .font(.callout.weight(.medium))
            }
            .maclcGlassButton()
            .keyboardShortcut("a", modifiers: .command)

            Text(count == 1 ? "1 selected" : "\(count) selected")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        playSelected()
                    } label: {
                        Image(systemName: "play.fill").maclcHitTarget()
                    }
                    .maclcGlassButton(prominent: true)
                    .accessibilityLabel("Play selected")
                    .disabled(count == 0)

                    Button {
                        enqueueSelected(next: false)
                    } label: {
                        Image(systemName: "text.append").maclcHitTarget()
                    }
                    .maclcGlassButton()
                    .accessibilityLabel("Add selected to play queue")
                    .disabled(count == 0)

                    if section != .shows {
                        Menu {
                            Button("New playlist…") {
                                pendingPlaylistItems = selectedMediaItems
                                newPlaylistName = ""
                                showingNewPlaylistAlert = true
                            }
                            ForEach(library.playlists) { playlist in
                                Button(playlist.title) {
                                    library.add(selectedMediaItems, toPlaylist: playlist)
                                    isSelecting = false
                                }
                            }
                        } label: {
                            Image(systemName: "music.note.list").maclcHitTarget()
                        }
                        .menuIndicator(.hidden)
                        .maclcGlassButton()
                        .accessibilityLabel("Add selected to playlist")
                        .disabled(selectedMediaItems.isEmpty)

                        Menu {
                            Button {
                                enqueueSelected(next: true)
                            } label: {
                                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Divider()
                            Button {
                                for item in selectedMediaItems { library.markWatched(item, true) }
                                isSelecting = false
                            } label: {
                                Label("Mark as watched", systemImage: "eye")
                            }
                            Button {
                                for item in selectedMediaItems { library.markWatched(item, false) }
                                isSelecting = false
                            } label: {
                                Label("Mark as unwatched", systemImage: "eye.slash")
                            }
                            Divider()
                            Button {
                                for item in selectedMediaItems { library.setFavorite(item, true) }
                                isSelecting = false
                            } label: {
                                Label("Add to favorites", systemImage: "heart")
                            }
                            Button {
                                for item in selectedMediaItems { library.setFavorite(item, false) }
                                isSelecting = false
                            } label: {
                                Label("Remove from favorites", systemImage: "heart.slash")
                            }
                        } label: {
                            Image(systemName: "ellipsis").maclcHitTarget()
                        }
                        .menuIndicator(.hidden)
                        .maclcGlassButton()
                        .accessibilityLabel("More batch actions")
                        .disabled(selectedMediaItems.isEmpty)

                        Button(role: .destructive) {
                            pendingDeleteItems = selectedMediaItems
                            showingDeleteConfirmation = true
                        } label: {
                            Image(systemName: "trash").maclcHitTarget()
                        }
                        .maclcGlassButton()
                        .accessibilityLabel("Delete selected")
                        .disabled(selectedMediaItems.isEmpty)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .maclcGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Batch Helpers

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func items(in group: MediaGroup) async -> [MediaItem] {
        if let showName = Self.folderShowName(for: group) {
            return Self.episodes(forShow: showName, in: library.videos)
        }
        return await library.items(in: group)
    }

    private func playSelected() {
        if section == .shows {
            let shows = selectedShows
            Task {
                var allEpisodes: [MediaItem] = []
                for show in shows {
                    allEpisodes.append(contentsOf: await items(in: show))
                }
                if !allEpisodes.isEmpty { app.play(allEpisodes) }
                isSelecting = false
            }
        } else if !selectedMediaItems.isEmpty {
            app.play(selectedMediaItems)
            isSelecting = false
        }
    }

    private func enqueueSelected(next: Bool) {
        if section == .shows {
            let shows = selectedShows
            Task {
                var allEpisodes: [MediaItem] = []
                for show in shows {
                    allEpisodes.append(contentsOf: await items(in: show))
                }
                if !allEpisodes.isEmpty { app.queue.enqueue(allEpisodes, next: next) }
                isSelecting = false
            }
        } else if !selectedMediaItems.isEmpty {
            app.queue.enqueue(selectedMediaItems, next: next)
            isSelecting = false
        }
    }

    // MARK: Filtering & Sorting

    private func filterMediaItems(_ items: [MediaItem]) -> [MediaItem] {
        guard !searchQuery.isEmpty else { return items }
        return items.filter { item in
            item.title.localizedCaseInsensitiveContains(searchQuery)
            || (item.subtitle?.localizedCaseInsensitiveContains(searchQuery) ?? false)
            || (item.url?.lastPathComponent.localizedCaseInsensitiveContains(searchQuery) ?? false)
            || (item.year.map(String.init)?.localizedCaseInsensitiveContains(searchQuery) ?? false)
        }
    }

    private func filterGroups(_ groups: [MediaGroup]) -> [MediaGroup] {
        guard !searchQuery.isEmpty else { return groups }
        return groups.filter { group in
            group.title.localizedCaseInsensitiveContains(searchQuery)
            || (group.subtitle?.localizedCaseInsensitiveContains(searchQuery) ?? false)
            || (group.year.map(String.init)?.localizedCaseInsensitiveContains(searchQuery) ?? false)
        }
    }

    private func sortMediaItems(_ items: [MediaItem]) -> [MediaItem] {
        items.sorted { lhs, rhs in
            let comparison: ComparisonResult = switch sortKey {
            case .title:
                lhs.title.localizedStandardCompare(rhs.title)
            case .dateAdded:
                compareOptional(lhs.addedDate, rhs.addedDate)
            case .duration:
                compareOptional(lhs.duration, rhs.duration)
            case .year:
                compareOptional(lhs.year, rhs.year)
            }
            if comparison == .orderedSame {
                let tieBreak = lhs.title.localizedStandardCompare(rhs.title)
                return sortAscending ? tieBreak == .orderedAscending : tieBreak == .orderedDescending
            }
            return sortAscending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    private func sortGroups(_ groups: [MediaGroup]) -> [MediaGroup] {
        groups.sorted { lhs, rhs in
            let comparison: ComparisonResult = switch sortKey {
            case .title, .dateAdded:
                lhs.title.localizedStandardCompare(rhs.title)
            case .duration:
                compareOptional(lhs.duration, rhs.duration)
            case .year:
                compareOptional(lhs.year, rhs.year)
            }
            if comparison == .orderedSame {
                let tieBreak = lhs.title.localizedStandardCompare(rhs.title)
                return sortAscending ? tieBreak == .orderedAscending : tieBreak == .orderedDescending
            }
            return sortAscending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    private func compareOptional<T: Comparable>(_ lhs: T?, _ rhs: T?) -> ComparisonResult {
        switch (lhs, rhs) {
        case let (a?, b?):
            if a < b { return .orderedAscending }
            if a > b { return .orderedDescending }
            return .orderedSame
        case (_?, nil): return .orderedAscending
        case (nil, _?): return .orderedDescending
        case (nil, nil): return .orderedSame
        }
    }

    private func countLabel(_ count: Int, singular: String, plural: String) -> String {
        count == 1 ? "1 \(singular)" : "\(count) \(plural)"
    }
}

// MARK: - Grid Card Wrapper (Reuses MacLCMediaCard)

/// Wraps MacLCMediaCard with an accessible details button (so video details are
/// reachable without right-click or hover on every platform) and selection chrome
/// in Edit/Select mode.
struct MacLCVideoGridCell: View {
    var item: MediaItem
    var context: [MediaItem]
    var isSelecting: Bool
    var isSelected: Bool
    var onToggleSelect: () -> Void

    var body: some View {
        if isSelecting {
            Button(action: onToggleSelect) {
                MacLCMediaCard(item: item, context: context)
                    .allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) {
                        MacLCSelectionBadge(isSelected: isSelected)
                            .padding(8)
                    }
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                                .strokeBorder(.tint, lineWidth: 3)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            MacLCMediaCard(item: item, context: context)
                .overlay(alignment: .topTrailing) {
                    MacLCVideoLink(route: .video(item)) {
                        Image(systemName: "info.circle")
                            .font(.body.weight(.semibold))
                            .padding(6)
                            .maclcGlass(in: Circle(), interactive: true)
                            .maclcHitTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Details for \(item.title)")
                    .padding(4)
                }
        }
    }
}

/// Circular checkmark badge for grid and list multi-selection.
struct MacLCSelectionBadge: View {
    var isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .symbolRenderingMode(.palette)
            .foregroundStyle(isSelected ? .white : .secondary, isSelected ? Color.accentColor : Color.secondary.opacity(0.3))
            .accessibilityHidden(true)
    }
}

// MARK: - Video Table / List View (VLCLibraryTableView + VLCLibraryTableCellView)

/// Multi-column Table on macOS, iPadOS and visionOS (automatically adapts to a
/// rich single-column list on compact iPhone widths).
struct MacLCVideoTableView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var videos: [MediaItem]
    var recents: [MediaItem]
    var isSelecting: Bool
    @Binding var selectedIDs: Set<String>
    var onRefresh: () -> Void

    private var isCompact: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    var body: some View {
        if isCompact || !recents.isEmpty {
            sectionedList
        } else {
            desktopTable
        }
    }

    /// Table used for flat Videos/Movies lists on regular widths (macOS, iPad, visionOS).
    private var desktopTable: some View {
        Table(videos, selection: $selectedIDs) {
            TableColumn("Title") { item in
                HStack(spacing: 10) {
                    if isSelecting {
                        Button {
                            if selectedIDs.contains(item.id) {
                                selectedIDs.remove(item.id)
                            } else {
                                selectedIDs.insert(item.id)
                            }
                        } label: {
                            MacLCSelectionBadge(isSelected: selectedIDs.contains(item.id))
                                .maclcHitTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(selectedIDs.contains(item.id) ? "Deselect \(item.title)" : "Select \(item.title)")
                    }

                    MacLCArtwork(url: item.artworkURL, symbol: item.kind.symbol, cornerRadius: 6)
                        .frame(width: 64, height: 36)
                        .overlay(alignment: .bottom) {
                            if let progress = item.progress, progress > 0, progress < 1 {
                                ProgressView(value: progress)
                                    .tint(.accentColor)
                                    .padding(.horizontal, 3)
                                    .padding(.bottom, 2)
                            }
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.secondary)
                            .imageScale(.small)
                            .accessibilityLabel("Favorite")
                    }
                    if item.progress == 1 {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .imageScale(.small)
                            .accessibilityLabel("Watched")
                    }
                }
                .padding(.vertical, 2)
            }

            TableColumn("Year") { item in
                Text(item.year.map { String($0) } ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 54, ideal: 64, max: 80)

            TableColumn("Added") { item in
                if let added = item.addedDate {
                    Text(added, format: .dateTime.month(.abbreviated).day().year())
                        .foregroundStyle(.secondary)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .width(min: 96, ideal: 116, max: 140)

            TableColumn("Duration") { item in
                Text(item.duration?.clock ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 64, ideal: 76, max: 96)

            TableColumn("Actions") { item in
                if !isSelecting {
                    HStack(spacing: 4) {
                        Button {
                            app.play(videos, startAt: videos.firstIndex(of: item) ?? 0)
                        } label: {
                            Image(systemName: "play.fill").maclcHitTarget()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Play \(item.title)")

                        MacLCVideoLink(route: .video(item)) {
                            Image(systemName: "info.circle").maclcHitTarget()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Details for \(item.title)")
                    }
                }
            }
            .width(min: 68, ideal: 76, max: 90)
        }
        .contextMenu(forSelectionType: MediaItem.ID.self) { ids in
            let targets = videos.filter { ids.contains($0.id) }
            if !targets.isEmpty {
                MacLCMediaMenu(items: targets)
            }
        } primaryAction: { ids in
            if let firstID = ids.first,
               let index = videos.firstIndex(where: { $0.id == firstID }) {
                app.play(videos, startAt: index)
            }
        }
    }

    /// Sectioned list used on compact widths and when the Recents section is visible.
    private var sectionedList: some View {
        List {
            if !recents.isEmpty {
                Section("Recents") {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, item in
                        videoListRow(item: item, context: recents, index: index)
                    }
                }
            }

            Section(recents.isEmpty ? "" : "Library") {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, item in
                    videoListRow(item: item, context: videos, index: index)
                }
            }
        }
        .refreshable { onRefresh() }
    }

    @ViewBuilder
    private func videoListRow(item: MediaItem, context: [MediaItem], index: Int) -> some View {
        if isSelecting {
            Button {
                if selectedIDs.contains(item.id) {
                    selectedIDs.remove(item.id)
                } else {
                    selectedIDs.insert(item.id)
                }
            } label: {
                HStack(spacing: 12) {
                    MacLCSelectionBadge(isSelected: selectedIDs.contains(item.id))
                    MacLCMediaRow(item: item)
                }
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 8) {
                MacLCVideoLink(route: .video(item)) {
                    MacLCMediaRow(item: item)
                }
                Button {
                    app.play(context, startAt: index)
                } label: {
                    Image(systemName: "play.fill")
                        .maclcHitTarget()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Play \(item.title)")
            }
            .contextMenu {
                MacLCMediaMenu(items: [item])
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    app.queue.enqueue([item], next: true)
                } label: {
                    Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                .tint(.blue)
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    app.prompt = .delete([item])
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    library.markWatched(item, item.progress != 1)
                } label: {
                    Label(item.progress == 1 ? "Unwatched" : "Watched",
                          systemImage: item.progress == 1 ? "eye.slash" : "eye")
                }
                .tint(.orange)
            }
        }
    }
}

/// The media library can have episode thumbnails without a show poster.
/// Only ask for seasons for visible shows that need a fallback. Folder
/// groups already pick their artwork from the files in the group.
private struct MacLCShowLabel: View {
    @Environment(VideoLibraryStore.self) private var videoLibrary: VideoLibraryStore?
    let show: MediaGroup
    let grid: Bool
    @State private var fallback: URL?

    private var displayedShow: MediaGroup {
        var group = show
        group.artworkURL = show.artworkURL ?? fallback
        return group
    }

    var body: some View {
        Group {
            if grid {
                MacLCGroupCard(group: displayedShow)
            } else {
                MacLCShowListRow(show: displayedShow)
            }
        }
        .task(id: show) {
            guard show.artworkURL == nil, let videoLibrary,
                  !show.id.hasPrefix(MacLCVideoLibraryView.folderShowIDPrefix) else { return }
            let seasons = await videoLibrary.seasons(of: show)
            guard !Task.isCancelled else { return }
            fallback = show.showArtwork(seasons: seasons)
        }
    }
}

/// Show row for Shows section List mode.
struct MacLCShowListRow: View {
    var show: MediaGroup

    var body: some View {
        HStack(spacing: 12) {
            MacLCArtwork(url: show.artworkURL, symbol: "tv", cornerRadius: 6)
                .frame(width: 64, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(show.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(show.subtitle ?? "\(show.itemCount) episodes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let year = show.year {
                Text(String(year))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let duration = show.duration {
                Text(duration.clock)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: MacLCMetrics.hitTarget)
    }
}

// MARK: - Recents "See All" Page

public struct MacLCRecentVideosView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @AppStorage("MacLC.recents.viewMode") private var viewMode: MacLCViewMode = .grid

    public init() {}

    private var visibleItems: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return library.recentVideos }
        return library.recentVideos.filter {
            $0.title.localizedCaseInsensitiveContains(query)
            || ($0.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    public var body: some View {
        Group {
            if library.recentVideos.isEmpty {
                ContentUnavailableView("No recent videos", systemImage: "clock",
                                       description: Text("Videos you watch or add recently will appear here."))
            } else if visibleItems.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    MacLCMediaGrid(visibleItems, minWidth: 220) { item in
                        MacLCVideoGridCell(
                            item: item,
                            context: visibleItems,
                            isSelecting: false,
                            isSelected: false,
                            onToggleSelect: {}
                        )
                    }
                    .padding(.vertical, 16)
                }
            } else {
                List {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 8) {
                            MacLCVideoLink(route: .video(item)) {
                                MacLCMediaRow(item: item)
                            }
                            Button {
                                app.play(visibleItems, startAt: index)
                            } label: {
                                Image(systemName: "play.fill").maclcHitTarget()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Play \(item.title)")
                        }
                        .contextMenu { MacLCMediaMenu(items: [item]) }
                    }
                }
            }
        }
        .navigationTitle("Recents")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("View mode")
            }
        }
        .refreshable { library.refresh() }
    }
}

// MARK: - Single Video Detail Page (library.DetailMediaItem)

/// Detail page for a single video (replaces VLCLibraryCollectionViewMediaItemSupplementaryDetailView):
/// artwork, title, year, duration, progress, Play/Resume prominent glass button,
/// add to playlist, favorite, mark watched, rating, metadata and file path.
public struct MacLCVideoDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(VideoLibraryStore.self) private var videoLibrary: VideoLibraryStore?
    @Environment(\.dismiss) private var dismiss
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var initialItem: MediaItem

    @State private var optimisticFavorite: Bool?
    @State private var optimisticWatched: Bool?
    @State private var showingNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var showingDeleteConfirmation = false

    public init(item: MediaItem) {
        self.initialItem = item
    }

    private var item: MediaItem {
        if let found = library.videos.first(where: { $0.id == initialItem.id }) {
            return found
        }
        if let found = videoLibrary?.movies.first(where: { $0.id == initialItem.id }) {
            return found
        }
        return initialItem
    }

    private var details: VideoDetails? {
        videoLibrary?.details(for: item)
    }

    private var isFavorite: Bool {
        optimisticFavorite ?? item.isFavorite
    }

    private var isWatched: Bool {
        optimisticWatched ?? (item.progress == 1)
    }

    private var isResumable: Bool {
        guard !isWatched, let progress = item.progress else { return false }
        return progress > 0 && progress < 1
    }

    private var isCompact: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let year = item.year { parts.append(String(year)) }
        if let duration = item.duration { parts.append(duration.clock) }
        if item.playCount > 0 {
            parts.append(item.playCount == 1 ? "Played once" : "Played \(item.playCount) times")
        }
        return parts.joined(separator: " · ")
    }

    private var progressDescription: String? {
        guard let progress = item.progress, progress > 0, progress < 1 else { return nil }
        let percent = Int((progress * 100).rounded())
        if let duration = item.duration {
            let remaining = Duration.seconds(max(0, duration.seconds * (1 - progress)))
            return "\(percent)% watched · \(remaining.clock) left"
        }
        return "\(percent)% watched"
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                heroHeader
                if let summary = details?.summary, !summary.isEmpty {
                    summaryCard(summary)
                }
                informationCard
            }
            .padding(.horizontal, MacLCMetrics.sideInset)
            .padding(.vertical, 20)
            .frame(maxWidth: 960, alignment: .leading)
        }
        .navigationTitle(item.title)
        .onChange(of: item.progress) {
            optimisticWatched = nil
        }
        .onChange(of: item.isFavorite) {
            optimisticFavorite = nil
        }
        .alert("New playlist", isPresented: $showingNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
            Button("Create") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                library.createPlaylist(named: name.isEmpty ? "New playlist" : name, with: [item])
                newPlaylistName = ""
            }
        }
        .confirmationDialog("Delete “\(item.title)”?", isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                library.delete([item])
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This video will be removed from your library.")
        }
    }

    // MARK: Hero Header

    private var heroHeader: some View {
        Group {
            if isCompact {
                VStack(alignment: .leading, spacing: 16) {
                    artworkView.frame(maxWidth: .infinity)
                    headerDetails
                }
            } else {
                HStack(alignment: .top, spacing: 24) {
                    artworkView.frame(width: 340)
                    headerDetails
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var artworkView: some View {
        MacLCArtwork(url: item.artworkURL, symbol: item.kind.symbol)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                if let duration = item.duration {
                    Text(duration.clock)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .maclcGlassCapsule()
                        .padding(8)
                }
            }
            .overlay(alignment: .bottom) {
                if isResumable, let progress = item.progress {
                    ProgressView(value: progress)
                        .tint(.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                }
            }
    }

    private var headerDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
                .font(.title.bold())

            if let subtitle = item.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if !metadataLine.isEmpty {
                    Text(metadataLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if isWatched {
                    Label("Watched", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            if let badges = details?.formatBadges, !badges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(badges, id: \.self) { badge in
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }

            if isResumable, let progress = item.progress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                        .tint(.accentColor)
                        .frame(maxWidth: 280)
                    if let progressDescription {
                        Text(progressDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            }

            primaryActions
                .padding(.top, 6)

            secondaryActions
        }
    }

    private var primaryActions: some View {
        MacLCGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    app.play([item])
                } label: {
                    Label(isResumable ? "Resume" : "Play", systemImage: "play.fill")
                }
                .maclcGlassButton(prominent: true)
                .keyboardShortcut(.return, modifiers: [])

                if isResumable {
                    Button {
                        app.library.markWatched(item, false)
                        app.startOver(item)
                    } label: {
                        Label("Start over", systemImage: "arrow.counterclockwise")
                    }
                    .maclcGlassButton()
                }
            }
        }
    }

    private var secondaryActions: some View {
        MacLCGlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Button("New playlist…") {
                        newPlaylistName = ""
                        showingNewPlaylistAlert = true
                    }
                    ForEach(library.playlists) { playlist in
                        Button(playlist.title) {
                            library.add([item], toPlaylist: playlist)
                        }
                    }
                } label: {
                    Label("Add to playlist", systemImage: "music.note.list")
                        .maclcHitTarget()
                }
                .maclcGlassButton()

                Button {
                    let next = !isFavorite
                    optimisticFavorite = next
                    library.setFavorite(item, next)
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .maclcHitTarget()
                }
                .maclcGlassButton()
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")

                Button {
                    let next = !isWatched
                    optimisticWatched = next
                    library.markWatched(item, next)
                } label: {
                    Image(systemName: isWatched ? "eye.slash" : "eye")
                        .maclcHitTarget()
                }
                .maclcGlassButton()
                .accessibilityLabel(isWatched ? "Mark as unwatched" : "Mark as watched")

                Menu {
                    Button {
                        app.queue.enqueue([item], next: true)
                    } label: {
                        Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    Button {
                        app.queue.enqueue([item])
                    } label: {
                        Label("Add to play queue", systemImage: "text.append")
                    }
                    if let url = item.url {
                        Divider()
                        ShareLink(item: url)
                        #if os(macOS)
                        if url.isFileURL {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Label("Show in Finder", systemImage: "folder")
                            }
                        }
                        #endif
                    }
                    Divider()
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .maclcHitTarget()
                }
                .menuIndicator(.hidden)
                .maclcGlassButton()
                .accessibilityLabel("More actions")
            }
        }
    }

    // MARK: Summary & Metadata Cards (Solid Content)

    private func summaryCard(_ summary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Summary")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(summary)
                .font(.body)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    private var informationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let videoLibrary {
                LabeledContent("Rating") {
                    MacLCRatingControl(rating: Binding(
                        get: { videoLibrary.details(for: item)?.rating ?? 0 },
                        set: { videoLibrary.setRating($0, for: item) }
                    ))
                }
                Divider()
            }

            if let year = item.year {
                LabeledContent("Year", value: String(year))
            }
            if let duration = item.duration {
                LabeledContent("Duration", value: duration.clock)
            }
            if let addedDate = item.addedDate {
                LabeledContent("Date added") {
                    Text(addedDate, format: .dateTime.month(.abbreviated).day().year())
                }
            }
            if let lastPlayed = details?.lastPlayedDate {
                LabeledContent("Last played") {
                    Text(lastPlayed, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                }
            }
            LabeledContent("Play count", value: "\(item.playCount)")

            if let director = details?.director, !director.isEmpty {
                LabeledContent("Director", value: director)
            }
            if let actors = details?.actors, !actors.isEmpty {
                LabeledContent("Cast", value: actors)
            }
            if let labels = details?.labels, !labels.isEmpty {
                LabeledContent("Labels", value: labels.joined(separator: ", "))
            }
            if let copyright = details?.copyright, !copyright.isEmpty {
                LabeledContent("Copyright", value: copyright)
            }

            if let url = item.url {
                Divider()
                LabeledContent("File name", value: url.lastPathComponent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("File path")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 8) {
                        Text(url.isFileURL ? url.path : url.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        #if os(macOS)
                        if url.isFileURL {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Label("Show in Finder", systemImage: "folder")
                            }
                            .buttonStyle(.borderless)
                        }
                        #endif
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }
}

/// Interactive 5-star rating control replacing VLCLibraryRatingIndicator.
struct MacLCRatingControl: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    rating = (rating == star) ? 0 : star
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .foregroundStyle(star <= rating ? Color.accentColor : Color.secondary)
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(star == 1 ? "1 star" : "\(star) stars")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating == 0 ? "Unrated" : "\(rating) of 5 stars")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = min(5, rating + 1)
            case .decrement: rating = max(0, rating - 1)
            @unknown default: break
            }
        }
    }
}

// MARK: - Folder-Grouped Show Detail

private struct MacLCFolderShowDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var show: MediaGroup

    private var episodes: [MediaItem] {
        let name = MacLCVideoLibraryView.folderShowName(for: show) ?? show.title
        return MacLCVideoLibraryView.episodes(forShow: name, in: library.videos)
    }

    private var visibleEpisodes: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return episodes }
        return episodes.filter { item in
            item.title.localizedCaseInsensitiveContains(query)
            || (item.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var headerDetail: String {
        var parts: [String] = []
        let count = episodes.count
        if count > 0 {
            parts.append(count == 1 ? "1 episode" : "\(count) episodes")
        }
        let total = episodes.compactMap(\.duration).reduce(.zero, +)
        if total > .zero {
            parts.append(total.clock)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Group {
            if episodes.isEmpty {
                ContentUnavailableView("No episodes", systemImage: "tv",
                                       description: Text("Episodes for this show will appear here."))
            } else if visibleEpisodes.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        MacLCGroupHeaderBar(
                            title: show.title,
                            detail: headerDetail,
                            onPlay: { app.play(visibleEpisodes) },
                            onQueue: { app.queue.enqueue(visibleEpisodes) },
                            disabled: visibleEpisodes.isEmpty
                        )

                        LazyVStack(spacing: 0) {
                            ForEach(Array(visibleEpisodes.enumerated()), id: \.element.id) { index, episode in
                                MacLCEpisodeRow(
                                    item: episode,
                                    episodeNumber: episode.trackNumber ?? (index + 1),
                                    onPlay: { app.play(visibleEpisodes, startAt: index) }
                                )
                                if index < visibleEpisodes.count - 1 {
                                    Divider()
                                        .padding(.leading, MacLCMetrics.sideInset + 84)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 16)
                }
                .refreshable {
                    library.refresh()
                }
            }
        }
        .navigationTitle(show.title)
    }
}

// MARK: - Previews

#Preview("Videos") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    app.library.videoGroups = MacLCDemoBackend.sampleVideoGroups
    return NavigationStack {
        MacLCVideoLibraryView(section: .videos)
            .navigationTitle("Videos")
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}

#Preview("Movies") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    return NavigationStack {
        MacLCVideoLibraryView(section: .movies)
            .navigationTitle("Movies")
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}

#Preview("Shows") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    return NavigationStack {
        MacLCVideoLibraryView(section: .shows)
            .navigationTitle("Shows")
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}

#Preview("Video Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCDemoBackend.makeApp()
    let video = app.library.videos.first ?? MediaItem(id: "video-1", title: "Sample Video 1", kind: .video)
    return NavigationStack {
        MacLCVideoDetailView(item: video)
    }
    .maclcEnvironment(app)
    .environment(VideoLibraryStore(backend: demo))
}
