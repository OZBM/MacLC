/*****************************************************************************
 * MacLCHomeViews.swift: home and favorites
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

/* In the place of VLCLibraryHomeViewController,
 * VLCLibraryHomeViewStackViewController, VLCLibraryHomeViewBaseCarouselContainerView,
 * VLCLibraryHomeViewVideoCarouselContainerView, VLCLibraryHomeViewAudioCarouselContainerView,
 * VLCLibraryCarouselViewItemView, MacLCLibraryHomeViewController,
 * VLCLibraryFavoritesViewController, VLCLibraryFavoritesDataSource, and
 * MacLCLibraryFavoritesViewController. */

import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Home

public struct MacLCHomeView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    /// Optional macOS-only hooks for Open disc and Open capture device.
    public var onOpenDisc: (() -> Void)?
    public var onOpenCaptureDevice: (() -> Void)?

    @State private var showingFolderImporter = false

    public init(onOpenDisc: (() -> Void)? = nil, onOpenCaptureDevice: (() -> Void)? = nil) {
        self.onOpenDisc = onOpenDisc
        self.onOpenCaptureDevice = onOpenCaptureDevice
    }

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !searchQuery.isEmpty
    }

    private var continueWatching: [MediaItem] {
        let candidates = library.recentVideos.isEmpty ? library.videos : library.recentVideos
        return candidates.filter {
            guard let progress = $0.progress else { return false }
            return progress > 0.02 && progress < 0.95
        }
    }

    private var heroCandidate: (item: MediaItem, eyebrow: String)? {
        if let first = continueWatching.first {
            return (first, "Continue watching")
        }
        if let first = library.recentVideos.first {
            return (first, "Recently added")
        }
        if let first = library.videos.first {
            return (first, "From your library")
        }
        return nil
    }

    private var filteredVideos: [MediaItem] {
        library.videos.filter { $0.matches(searchQuery) }
    }

    private var filteredSongs: [MediaItem] {
        library.songs.filter { $0.matches(searchQuery) }
    }

    private var filteredAlbums: [MediaGroup] {
        library.albums.filter { $0.matches(searchQuery) }
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if !isSearching {
                    MacLCHomeActionsView(
                        onOpenDisc: onOpenDisc,
                        onOpenCaptureDevice: onOpenCaptureDevice
                    )

                    if library.isEmpty {
                        emptyLibraryView
                    } else {
                        homeShelves
                    }
                } else {
                    searchResultsView
                }
            }
            .padding(.vertical, 16)
        }
        .refreshable { library.refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingFolderImporter = true
                } label: {
                    Label("Add folder", systemImage: "folder.badge.plus")
                        .maclcHitTarget()
                }
                .accessibilityLabel("Add media folder")
            }
        }
        .fileImporter(
            isPresented: $showingFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    library.addFolder(url)
                }
            }
        }
        .navigationDestination(for: MediaGroup.self) { group in
            MacLCGroupItemsView(group: group)
        }
    }

    @ViewBuilder
    private var homeShelves: some View {
        if let hero = heroCandidate {
            MacLCHomeHeroView(item: hero.item, eyebrow: hero.eyebrow)
        }

        if !continueWatching.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                MacLCShelfHeader("Continue watching") {
                    MacLCItemsCollectionView(title: "Continue watching", items: continueWatching)
                }
                MacLCShelf(items: continueWatching)
            }
        }

        if !library.recentVideos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                MacLCShelfHeader("Recent videos") {
                    MacLCItemsCollectionView(title: "Videos", items: library.videos)
                }
                MacLCShelf(items: library.recentVideos)
            }
        }

        if !library.recentSongs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                MacLCShelfHeader("Recent audio") {
                    MacLCItemsCollectionView(title: "Songs", items: library.songs)
                }
                MacLCShelf(items: library.recentSongs, cardWidth: 160)
            }
        }

        if !library.albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                MacLCShelfHeader("Albums") {
                    MacLCGroupsCollectionView(title: "Albums", groups: library.albums)
                }
                albumsShelf(library.albums)
            }
        }
    }

    @ViewBuilder
    private var searchResultsView: some View {
        if filteredVideos.isEmpty && filteredSongs.isEmpty && filteredAlbums.isEmpty {
            ContentUnavailableView.search(text: app.searchText)
                .frame(maxWidth: .infinity, minHeight: 320)
        } else {
            if !filteredVideos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MacLCShelfHeader("Videos") {
                        MacLCItemsCollectionView(title: "Videos", items: filteredVideos)
                    }
                    MacLCShelf(items: filteredVideos)
                }
            }

            if !filteredSongs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MacLCShelfHeader("Audio") {
                        MacLCItemsCollectionView(title: "Audio", items: filteredSongs)
                    }
                    MacLCShelf(items: filteredSongs, cardWidth: 160)
                }
            }

            if !filteredAlbums.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MacLCShelfHeader("Albums") {
                        MacLCGroupsCollectionView(title: "Albums", groups: filteredAlbums)
                    }
                    albumsShelf(filteredAlbums)
                }
            }
        }
    }

    private func albumsShelf(_ albums: [MediaGroup]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(albums) { album in
                    NavigationLink(value: album) {
                        MacLCGroupCard(group: album).frame(width: 160)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        MacLCGroupMenu(group: album)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, MacLCMetrics.sideInset)
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
    }

    @ViewBuilder
    private var emptyLibraryView: some View {
        if library.isScanning {
            ContentUnavailableView {
                Label("Scanning folders", systemImage: "rectangle.stack.badge.play")
            } description: {
                VStack(spacing: 12) {
                    Text("Adding your movies, shows, and music.")
                    if let progress = library.scanProgress {
                        ProgressView(value: progress)
                            .frame(maxWidth: 240)
                    } else {
                        ProgressView()
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        } else {
            ContentUnavailableView {
                Label("Your media will appear here", systemImage: "rectangle.stack.badge.play")
            } description: {
                Text("Add a folder of movies, shows, or music, or open a file or stream above.")
            } actions: {
                MacLCGlassGroup(spacing: 12) {
                    HStack(spacing: 12) {
                        Button("Add folder…") {
                            showingFolderImporter = true
                        }
                        .maclcGlassButton(prominent: true)

                        Button("Browse") {
                            app.section = .browse
                        }
                        .maclcGlassButton()
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        }
    }
}

// MARK: - Favorites

public struct MacLCFavoritesView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    @State private var viewMode: MacLCViewMode = .grid

    public init() {}

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var allFavoriteVideos: [MediaItem] {
        library.videos.filter(\.isFavorite)
    }

    private var allFavoriteSongs: [MediaItem] {
        library.songs.filter(\.isFavorite)
    }

    private var favoriteVideos: [MediaItem] {
        allFavoriteVideos.filter { $0.matches(searchQuery) }
    }

    private var favoriteSongs: [MediaItem] {
        allFavoriteSongs.filter { $0.matches(searchQuery) }
    }

    private var hasAnyFavorites: Bool {
        !allFavoriteVideos.isEmpty || !allFavoriteSongs.isEmpty
    }

    public var body: some View {
        Group {
            if !hasAnyFavorites {
                ContentUnavailableView(
                    "No favorites",
                    systemImage: "heart",
                    description: Text("Choose Add to Favorites in the menu of a video or song to keep it here.")
                )
            } else if favoriteVideos.isEmpty && favoriteSongs.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                gridContent
            } else {
                listContent
            }
        }
        .toolbar {
            if hasAnyFavorites {
                ToolbarItem(placement: .primaryAction) {
                    Picker("View mode", selection: $viewMode) {
                        ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.symbol).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("View mode")
                }
            }
        }
    }

    private var gridContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if !favoriteVideos.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        MacLCShelfHeader("Favorite videos") {
                            MacLCItemsCollectionView(title: "Favorite videos", items: favoriteVideos)
                        }
                        MacLCShelf(items: favoriteVideos)
                    }
                }

                if !favoriteSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        MacLCShelfHeader("Favorite songs") {
                            MacLCItemsCollectionView(title: "Favorite songs", items: favoriteSongs)
                        }
                        MacLCShelf(items: favoriteSongs, cardWidth: 160)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .refreshable { library.refresh() }
    }

    private var listContent: some View {
        List {
            if !favoriteVideos.isEmpty {
                Section("Favorite videos") {
                    ForEach(favoriteVideos) { item in
                        favoriteRow(item, context: favoriteVideos)
                    }
                }
            }

            if !favoriteSongs.isEmpty {
                Section("Favorite songs") {
                    ForEach(favoriteSongs) { item in
                        favoriteRow(item, context: favoriteSongs)
                    }
                }
            }
        }
        .refreshable { library.refresh() }
    }

    private func favoriteRow(_ item: MediaItem, context: [MediaItem]) -> some View {
        Button {
            app.play(context, startAt: context.firstIndex(of: item) ?? 0)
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
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                library.setFavorite(item, false)
            } label: {
                Label("Unfavorite", systemImage: "heart.slash")
            }
        }
    }
}

// MARK: - See All & Group Detail Destinations

private struct MacLCItemsCollectionView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var title: String
    var items: [MediaItem]

    @State private var viewMode: MacLCViewMode = .grid

    private var filteredItems: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { $0.matches(query) }
    }

    private var cardMinWidth: CGFloat {
        filteredItems.first?.kind == .audio ? 150 : 210
    }

    var body: some View {
        Group {
            if filteredItems.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    MacLCMediaGrid(filteredItems, minWidth: cardMinWidth) { item in
                        MacLCMediaCard(item: item, context: filteredItems)
                    }
                    .padding(.vertical, 16)
                }
            } else {
                List(filteredItems) { item in
                    Button {
                        app.play(filteredItems, startAt: filteredItems.firstIndex(of: item) ?? 0)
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
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            library.setFavorite(item, !item.isFavorite)
                        } label: {
                            Label(
                                item.isFavorite ? "Unfavorite" : "Favorite",
                                systemImage: item.isFavorite ? "heart.slash" : "heart"
                            )
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !filteredItems.isEmpty {
                    Button {
                        app.play(filteredItems)
                    } label: {
                        Label("Play all", systemImage: "play.fill")
                            .maclcHitTarget()
                    }
                    .accessibilityLabel("Play all")

                    Button {
                        app.play(filteredItems.shuffled())
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .maclcHitTarget()
                    }
                    .accessibilityLabel("Shuffle")
                }

                Picker("View mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("View mode")
            }
        }
    }
}

private struct MacLCGroupsCollectionView: View {
    @Environment(MacLCAppModel.self) private var app

    var title: String
    var groups: [MediaGroup]

    private var filteredGroups: [MediaGroup] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return groups.filter { $0.matches(query) }
    }

    var body: some View {
        Group {
            if filteredGroups.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else {
                ScrollView {
                    MacLCMediaGrid(filteredGroups, minWidth: 160) { group in
                        NavigationLink(value: group) {
                            MacLCGroupCard(group: group)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            MacLCGroupMenu(group: group)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
        }
        .navigationTitle(title)
    }
}

private struct MacLCGroupItemsView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var group: MediaGroup
    @State private var items: [MediaItem] = []
    @State private var loaded = false

    private var filteredItems: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { $0.matches(query) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .bottom, spacing: 16) {
                        MacLCArtwork(
                            url: group.artworkURL,
                            symbol: MacLCGroupCard.symbol(group.kind),
                            cornerRadius: group.kind == .artist ? 200 : MacLCMetrics.corner
                        )
                        .frame(width: 112, height: 112)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.title)
                                .font(.title2.bold())
                            if let subtitle = group.subtitle {
                                Text(subtitle)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            Text(groupDetailLine)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !items.isEmpty {
                        MacLCGlassGroup(spacing: 12) {
                            HStack(spacing: 12) {
                                Button {
                                    app.play(items)
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                        .maclcHitTarget()
                                }
                                .maclcGlassButton(prominent: true)

                                Button {
                                    app.play(items.shuffled())
                                } label: {
                                    Label("Shuffle", systemImage: "shuffle")
                                        .maclcHitTarget()
                                }
                                .maclcGlassButton()
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
            }

            if loaded && filteredItems.isEmpty {
                ContentUnavailableView(
                    items.isEmpty ? "No items" : "No results",
                    systemImage: items.isEmpty ? MacLCGroupCard.symbol(group.kind) : "magnifyingglass"
                )
            } else {
                ForEach(filteredItems) { item in
                    Button {
                        app.play(filteredItems, startAt: filteredItems.firstIndex(of: item) ?? 0)
                    } label: {
                        MacLCMediaRow(item: item, showsArtwork: group.kind != .album)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { MacLCMediaMenu(items: [item]) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            app.queue.enqueue([item], next: true)
                        } label: {
                            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                    }
                }
            }
        }
        .navigationTitle(group.title)
        .task(id: group.id) {
            items = await library.items(in: group)
            loaded = true
        }
    }

    private var groupDetailLine: String {
        var parts: [String] = ["\(group.itemCount) \(group.itemCount == 1 ? "item" : "items")"]
        if let year = group.year {
            parts.append(String(year))
        }
        if let duration = group.duration {
            parts.append(duration.clock)
        }
        return parts.joined(separator: " · ")
    }
}

private struct MacLCGroupMenu: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var group: MediaGroup

    var body: some View {
        Button {
            Task {
                let items = await library.items(in: group)
                app.play(items)
            }
        } label: {
            Label("Play", systemImage: "play")
        }

        Button {
            Task {
                let items = await library.items(in: group)
                app.queue.enqueue(items, next: true)
            }
        } label: {
            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            Task {
                let items = await library.items(in: group)
                app.queue.enqueue(items)
            }
        } label: {
            Label("Add to Play Queue", systemImage: "text.append")
        }
    }
}

// MARK: - Search Matching

private extension MediaItem {
    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if title.localizedStandardContains(query) { return true }
        if let subtitle, subtitle.localizedStandardContains(query) { return true }
        return false
    }
}

private extension MediaGroup {
    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if title.localizedStandardContains(query) { return true }
        if let subtitle, subtitle.localizedStandardContains(query) { return true }
        return false
    }
}

// MARK: - Previews

#Preview("Home") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCHomeView()
            .navigationTitle("Home")
    }
    .maclcEnvironment(app)
}

#Preview("Favorites") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCFavoritesView()
            .navigationTitle("Favorites")
    }
    .maclcEnvironment(app)
}
