/*****************************************************************************
 * MacLCMusicViews.swift: artists, albums, songs and genres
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

/* Ports VLCLibraryAudioViewController, MacLCLibraryArtistsViewController,
 * MacLCLibraryAlbumsViewController, MacLCLibrarySongsViewController,
 * MacLCLibraryGenresViewController, MacLCLibraryGridSection,
 * MacLCLibraryGridViewController, and MacLCTrackListController. */

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Navigation destination

struct MacLCMusicGroupDestination: View {
    let group: MediaGroup

    var body: some View {
        switch group.kind {
        case .album:
            MacLCAlbumDetailView(album: group)
        case .artist:
            MacLCArtistDetailView(artist: group)
        case .genre:
            MacLCGenreDetailView(genre: group)
        default:
            ContentUnavailableView(group.title, systemImage: MacLCGroupCard.symbol(group.kind))
        }
    }
}

// MARK: - Music root router

public struct MacLCMusicLibraryView: View {
    var section: MacLCSection

    public init(section: MacLCSection) {
        self.section = section
    }

    public var body: some View {
        Group {
            switch section {
            case .music:
                MacLCMusicOverviewView()
            case .artists:
                MacLCGroupCollectionSectionView(kind: .artist)
            case .albums:
                MacLCGroupCollectionSectionView(kind: .album)
            case .songs:
                MacLCSongsSectionView()
            case .genres:
                MacLCGroupCollectionSectionView(kind: .genre)
            default:
                MacLCMusicOverviewView()
            }
        }
        .navigationDestination(for: MediaGroup.self) { group in
            MacLCMusicGroupDestination(group: group).maclcPushedScreen()
        }
    }
}

// MARK: - Music overview (.music)

struct MacLCMusicOverviewView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @State private var importingFolder = false

    /// A search looks through every song; otherwise the recent ones, or the
    /// first songs when the engine reports no recent list.
    private var recentSongs: [MediaItem] {
        let source = isSearchActive ? library.songs
            : (library.recentSongs.isEmpty ? Array(library.songs.prefix(12)) : library.recentSongs)
        return source.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var albums: [MediaGroup] {
        library.albums.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var artists: [MediaGroup] {
        library.artists.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var genres: [MediaGroup] {
        library.genres.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var isLibraryEmpty: Bool {
        library.songs.isEmpty && library.albums.isEmpty && library.artists.isEmpty && library.genres.isEmpty
    }

    private var isSearchActive: Bool {
        !app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Group {
            if isLibraryEmpty {
                MacLCMusicEmptyState(
                    symbol: "music.note",
                    title: String(localized: "No Music"),
                    message: String(localized: "Music in your library folders appears here."),
                    importingFolder: $importingFolder
                )
            } else if isSearchActive && recentSongs.isEmpty && albums.isEmpty && artists.isEmpty && genres.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        if !recentSongs.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                MacLCShelfHeader("Recent Songs") {
                                    MacLCSongsSectionView()
                                        .navigationTitle("Songs")
                                }
                                MacLCShelf(items: recentSongs, cardWidth: 164)
                            }
                        }

                        if !albums.isEmpty {
                            groupShelf(title: String(localized: "Albums"), groups: albums) {
                                MacLCGroupCollectionSectionView(kind: .album)
                                    .navigationTitle("Albums")
                            }
                        }

                        if !artists.isEmpty {
                            groupShelf(title: String(localized: "Artists"), groups: artists) {
                                MacLCGroupCollectionSectionView(kind: .artist)
                                    .navigationTitle("Artists")
                            }
                        }

                        if !genres.isEmpty {
                            groupShelf(title: String(localized: "Genres"), groups: genres) {
                                MacLCGroupCollectionSectionView(kind: .genre)
                                    .navigationTitle("Genres")
                            }
                        }
                    }
                    .padding(.vertical, 20)
                }
                .refreshable {
                    library.refresh()
                }
            }
        }
        .musicFolderImporter(isPresented: $importingFolder)
    }

    private func groupShelf<Destination: View>(
        title: String,
        groups: [MediaGroup],
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MacLCShelfHeader(title, destination: destination)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(groups) { group in
                        NavigationLink(value: group) {
                            MacLCGroupCard(group: group)
                                .frame(width: group.kind == .artist ? 148 : 164)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { MacLCGroupMenu(group: group) }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, MacLCMetrics.sideInset)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

// MARK: - Artists, Albums, Genres sections

enum MusicSortKey: String, CaseIterable, Sendable {
    case title, artist, year

    var label: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .year: String(localized: "Year")
        }
    }
}

struct MacLCGroupCollectionSectionView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass

    let kind: MediaGroup.Kind

    @AppStorage private var viewMode: MacLCViewMode
    @AppStorage private var sortKey: MusicSortKey
    @AppStorage private var sortDescending: Bool
    @State private var selectedGroupID: MediaGroup.ID?
    @State private var importingFolder = false

    init(kind: MediaGroup.Kind) {
        self.kind = kind
        let keyPrefix = "MacLC.music.\(kind.rawValue)"
        _viewMode = AppStorage(wrappedValue: .grid, "\(keyPrefix).viewMode")
        _sortKey = AppStorage(wrappedValue: .title, "\(keyPrefix).sortKey")
        _sortDescending = AppStorage(wrappedValue: false, "\(keyPrefix).sortDescending")
    }

    private var sortOptions: [MusicSortKey] {
        kind == .album ? [.title, .artist, .year] : [.title]
    }

    private var rawGroups: [MediaGroup] {
        switch kind {
        case .artist: library.artists
        case .album: library.albums
        case .genre: library.genres
        default: []
        }
    }

    private var visibleGroups: [MediaGroup] {
        let filtered = rawGroups.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
        return filtered.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch sortKey {
            case .artist:
                let la = lhs.subtitle ?? ""
                let ra = rhs.subtitle ?? ""
                let primary = la.localizedStandardCompare(ra)
                comparison = primary == .orderedSame
                    ? lhs.title.localizedStandardCompare(rhs.title)
                    : primary
            case .year:
                let ly = lhs.year ?? 0
                let ry = rhs.year ?? 0
                if ly == ry {
                    comparison = lhs.title.localizedStandardCompare(rhs.title)
                } else {
                    // Most recent year first when ascending, matching MacLCLibraryGridSection.
                    comparison = ly > ry ? .orderedAscending : .orderedDescending
                }
            case .title:
                comparison = lhs.title.localizedStandardCompare(rhs.title)
            }
            return sortDescending ? (comparison == .orderedDescending) : (comparison == .orderedAscending)
        }
    }

    private var emptySymbol: String {
        MacLCGroupCard.symbol(kind)
    }

    private var emptyTitle: String {
        switch kind {
        case .artist: String(localized: "No Artists")
        case .album: String(localized: "No Albums")
        case .genre: String(localized: "No Genres")
        default: String(localized: "No Items")
        }
    }

    private var emptyMessage: String {
        kind == .genre
            ? "Genres come from the tags of your music."
            : "Music in your library folders appears here."
    }

    private var subtitleCount: String {
        guard !rawGroups.isEmpty else { return "" }
        switch kind {
        case .artist: return MacLCAudioFormatting.count(rawGroups.count, singular: "artist", plural: "artists")
        case .album: return MacLCAudioFormatting.count(rawGroups.count, singular: "album", plural: "albums")
        case .genre: return MacLCAudioFormatting.count(rawGroups.count, singular: "genre", plural: "genres")
        default: return ""
        }
    }

    var body: some View {
        Group {
            if rawGroups.isEmpty {
                MacLCMusicEmptyState(
                    symbol: emptySymbol,
                    title: emptyTitle,
                    message: emptyMessage,
                    importingFolder: $importingFolder
                )
            } else if visibleGroups.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                gridBody
            } else {
                listBody
            }
        }
        .musicSubtitle(subtitleCount)
        .toolbar {
            ToolbarItemGroup {
                Picker("View Mode", selection: $viewMode) {
                    ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("View mode")

                Menu {
                    Picker("Sort By", selection: $sortKey) {
                        ForEach(sortOptions, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    Divider()
                    Picker("Order", selection: $sortDescending) {
                        Text("Ascending").tag(false)
                        Text("Descending").tag(true)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort")
            }
        }
        .musicFolderImporter(isPresented: $importingFolder)
        .onAppear {
            if selectedGroupID == nil {
                selectedGroupID = visibleGroups.first?.id
            }
        }
        .onChange(of: visibleGroups) { _, updated in
            if let current = selectedGroupID, !updated.contains(where: { $0.id == current }) {
                selectedGroupID = updated.first?.id
            } else if selectedGroupID == nil {
                selectedGroupID = updated.first?.id
            }
        }
    }

    private var gridBody: some View {
        ScrollView {
            MacLCMediaGrid(visibleGroups, minWidth: kind == .artist ? 148 : 164) { group in
                NavigationLink(value: group) {
                    MacLCGroupCard(group: group)
                }
                .buttonStyle(.plain)
                .contextMenu { MacLCGroupMenu(group: group) }
            }
            .padding(.vertical, 20)
        }
        .refreshable {
            library.refresh()
        }
    }

    @ViewBuilder
    private var listBody: some View {
        if sizeClass == .compact {
            List(visibleGroups) { group in
                NavigationLink(value: group) {
                    masterRow(group)
                }
                .contextMenu { MacLCGroupMenu(group: group) }
            }
            .refreshable {
                library.refresh()
            }
        } else {
            // Master-detail without NavigationSplitView so navigationDestination pushes cleanly.
            HStack(spacing: 0) {
                List(visibleGroups, selection: $selectedGroupID) { group in
                    masterRow(group)
                        .tag(group.id)
                        .contextMenu { MacLCGroupMenu(group: group) }
                }
                .listStyle(.sidebar)
                .frame(width: 260)
                .refreshable {
                    library.refresh()
                }

                Divider()

                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func masterRow(_ group: MediaGroup) -> some View {
        HStack(spacing: 12) {
            MacLCArtwork(
                url: group.artworkURL,
                symbol: MacLCGroupCard.symbol(group.kind),
                cornerRadius: group.kind == .artist ? 18 : 6
            )
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(group.subtitle ?? MacLCAudioFormatting.count(group.itemCount, singular: "item", plural: "items"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: MacLCMetrics.hitTarget)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var detailPane: some View {
        if let selected = visibleGroups.first(where: { $0.id == selectedGroupID }) ?? visibleGroups.first {
            switch selected.kind {
            case .album:
                MacLCAlbumDetailView(album: selected)
            case .artist:
                MacLCArtistDetailView(artist: selected, showAlbumTracksInline: true)
            case .genre:
                MacLCGenreDetailView(genre: selected, showAlbumTracksInline: true)
            default:
                ContentUnavailableView(selected.title, systemImage: emptySymbol)
            }
        } else {
            ContentUnavailableView("Select an Item", systemImage: emptySymbol)
        }
    }
}

// MARK: - Songs section (MacLCLibrarySongsViewController + MacLCTrackListController)

struct MacLCSongsSectionView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(MusicLibraryStore.self) private var music
    @State private var importingFolder = false

    private var filteredSongs: [MediaItem] {
        library.songs.filter {
            let meta = music.metadata(for: $0)
            return MacLCAudioFormatting.matches(
                app.searchText,
                fields: [$0.title, $0.subtitle, meta.artist, meta.album, meta.genre]
            )
        }
    }

    private var subtitleCount: String {
        library.songs.isEmpty ? "" : MacLCAudioFormatting.count(library.songs.count, singular: "song", plural: "songs")
    }

    var body: some View {
        Group {
            if library.songs.isEmpty {
                MacLCMusicEmptyState(
                    symbol: "music.note",
                    title: String(localized: "No Songs"),
                    message: String(localized: "Music in your library folders appears here."),
                    importingFolder: $importingFolder
                )
            } else if filteredSongs.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else {
                MacLCSongsCollectionBody(
                    songs: filteredSongs,
                    showArtistColumn: true,
                    showAlbumColumn: true,
                    showGenreColumn: true
                )
                .refreshable {
                    library.refresh()
                }
            }
        }
        .musicSubtitle(subtitleCount)
        .musicFolderImporter(isPresented: $importingFolder)
    }
}

enum SongSortField: String, CaseIterable, Sendable {
    case title, artist, album, duration, plays

    var label: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .duration: String(localized: "Time")
        case .plays: String(localized: "Plays")
        }
    }
}

struct MacLCSongsCollectionBody: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(PlayerStore.self) private var player
    @Environment(MusicLibraryStore.self) private var music
    @Environment(\.horizontalSizeClass) private var sizeClass

    let songs: [MediaItem]
    var showArtistColumn: Bool
    var showAlbumColumn: Bool
    var showGenreColumn: Bool

    @State private var selection: Set<MediaItem.ID> = []
    @State private var sortOrder: [KeyPathComparator<MacLCSongRow>] = [
        KeyPathComparator(\MacLCSongRow.title)
    ]
    @State private var compactSortField: SongSortField = .title
    @State private var compactSortDescending = false
    @State private var hoveredRowID: MediaItem.ID?

    private var rows: [MacLCSongRow] {
        let mapped = songs.map { MacLCSongRow(item: $0, metadata: music.metadata(for: $0)) }
        if sizeClass == .compact {
            return mapped.sorted { lhs, rhs in
                let result: ComparisonResult
                switch compactSortField {
                case .title:
                    result = lhs.title.localizedStandardCompare(rhs.title)
                case .artist:
                    result = lhs.artist.localizedStandardCompare(rhs.artist)
                case .album:
                    result = lhs.album.localizedStandardCompare(rhs.album)
                case .duration:
                    result = lhs.durationSeconds == rhs.durationSeconds
                        ? .orderedSame
                        : (lhs.durationSeconds < rhs.durationSeconds ? .orderedAscending : .orderedDescending)
                case .plays:
                    result = lhs.playCount == rhs.playCount
                        ? .orderedSame
                        : (lhs.playCount < rhs.playCount ? .orderedAscending : .orderedDescending)
                }
                return compactSortDescending ? (result == .orderedDescending) : (result == .orderedAscending)
            }
        }
        return mapped.sorted(using: sortOrder)
    }

    var body: some View {
        let sorted = rows
        Group {
            if sizeClass == .compact {
                compactList(sorted)
            } else {
                regularTable(sorted)
            }
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Menu {
                    Picker("Sort By", selection: sortFieldBinding) {
                        ForEach(SongSortField.allCases, id: \.self) { field in
                            Text(field.label).tag(field)
                        }
                    }
                    Divider()
                    Picker("Order", selection: sortDescendingBinding) {
                        Text("Ascending").tag(false)
                        Text("Descending").tag(true)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort")
            }
        }
    }

    private var sortFieldBinding: Binding<SongSortField> {
        Binding(
            get: {
                if sizeClass == .compact { return compactSortField }
                switch sortOrder.first?.keyPath {
                case \MacLCSongRow.artist: return .artist
                case \MacLCSongRow.album: return .album
                case \MacLCSongRow.durationSeconds: return .duration
                case \MacLCSongRow.playCount: return .plays
                default: return .title
                }
            },
            set: { field in
                compactSortField = field
                let order: SortOrder = (sortOrder.first?.order == .reverse || compactSortDescending) ? .reverse : .forward
                sortOrder = [comparator(for: field, order: order)]
            }
        )
    }

    private var sortDescendingBinding: Binding<Bool> {
        Binding(
            get: {
                sizeClass == .compact ? compactSortDescending : (sortOrder.first?.order == .reverse)
            },
            set: { descending in
                compactSortDescending = descending
                let field = sortFieldBinding.wrappedValue
                sortOrder = [comparator(for: field, order: descending ? .reverse : .forward)]
            }
        )
    }

    private func comparator(for field: SongSortField, order: SortOrder) -> KeyPathComparator<MacLCSongRow> {
        switch field {
        case .title: KeyPathComparator(\MacLCSongRow.title, order: order)
        case .artist: KeyPathComparator(\MacLCSongRow.artist, order: order)
        case .album: KeyPathComparator(\MacLCSongRow.album, order: order)
        case .duration: KeyPathComparator(\MacLCSongRow.durationSeconds, order: order)
        case .plays: KeyPathComparator(\MacLCSongRow.playCount, order: order)
        }
    }

    private func regularTable(_ sorted: [MacLCSongRow]) -> some View {
        Table(sorted, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("") { row in
                tableLeadingCell(row, in: sorted)
            }
            .width(32)

            TableColumn("Title", value: \.title) { row in
                let isCurrent = player.current?.id == row.id
                HStack(spacing: 6) {
                    Text(row.title)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if row.item.isFavorite {
                        Image(systemName: "heart.fill")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .width(min: 140, ideal: 240)

            if showArtistColumn {
                TableColumn("Artist", value: \.artist) { row in
                    Text(row.artist)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 90, ideal: 160)
            }

            if showAlbumColumn {
                TableColumn("Album", value: \.album) { row in
                    Text(row.album)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 90, ideal: 160)
            }

            if showGenreColumn {
                TableColumn("Genre", value: \.genre) { row in
                    Text(row.genre)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 70, ideal: 110)
            }

            TableColumn("Time", value: \.durationSeconds) { row in
                Text(row.item.duration?.clock ?? "")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 52, ideal: 64, max: 80)

            TableColumn("Plays", value: \.playCount) { row in
                Text(row.playCount > 0 ? "\(row.playCount)" : "")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 44, ideal: 56, max: 72)
        }
        .contextMenu(forSelectionType: MediaItem.ID.self) { ids in
            let chosen = selectedItems(for: ids, in: sorted)
            if !chosen.isEmpty {
                MacLCMediaMenu(items: chosen)
            }
        } primaryAction: { ids in
            playSelection(ids, in: sorted)
        }
        .onKeyPress(.return) {
            guard !selection.isEmpty else { return .ignored }
            playSelection(selection, in: sorted)
            return .handled
        }
    }

    @ViewBuilder
    private func tableLeadingCell(_ row: MacLCSongRow, in sorted: [MacLCSongRow]) -> some View {
        let isCurrent = player.current?.id == row.id
        Button {
            if let index = sorted.firstIndex(where: { $0.id == row.id }) {
                app.play(sorted.map(\.item), startAt: index)
            }
        } label: {
            if hoveredRowID == row.id {
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
            } else if isCurrent {
                MacLCNowPlayingIndicator(isPlaying: player.state == .playing)
                    .font(.caption)
            } else if row.trackNumber > 0 {
                Text("\(row.trackNumber)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            } else {
                Image(systemName: "music.note")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .center)
        .onHover { inside in
            hoveredRowID = inside ? row.id : (hoveredRowID == row.id ? nil : hoveredRowID)
        }
        .accessibilityLabel("Play \(row.title)")
    }

    private func compactList(_ sorted: [MacLCSongRow]) -> some View {
        List {
            ForEach(Array(sorted.enumerated()), id: \.element.id) { index, row in
                let isCurrent = player.current?.id == row.id
                Button {
                    app.play(sorted.map(\.item), startAt: index)
                } label: {
                    HStack(spacing: 12) {
                        if isCurrent {
                            MacLCNowPlayingIndicator(isPlaying: player.state == .playing)
                                .frame(width: 28)
                        } else {
                            MacLCArtwork(url: row.item.artworkURL, symbol: "music.note", cornerRadius: 6)
                                .frame(width: 40, height: 40)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                .lineLimit(1)
                            let detail = MacLCAudioFormatting.joinedDetails([row.artist, row.album])
                            if !detail.isEmpty {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 8)

                        if row.item.isFavorite {
                            Image(systemName: "heart.fill")
                                .imageScale(.small)
                                .foregroundStyle(.secondary)
                        }
                        if let duration = row.item.duration {
                            Text(duration.clock)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: MacLCMetrics.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { MacLCMediaMenu(items: [row.item]) }
                .swipeActions(edge: .trailing) {
                    Button {
                        app.queue.enqueue([row.item], next: true)
                    } label: {
                        Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    .tint(.accentColor)

                    Button {
                        app.library.setFavorite(row.item, !row.item.isFavorite)
                    } label: {
                        Label(
                            row.item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: row.item.isFavorite ? "heart.slash" : "heart"
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func selectedItems(for ids: Set<MediaItem.ID>, in sorted: [MacLCSongRow]) -> [MediaItem] {
        sorted.filter { ids.contains($0.id) }.map(\.item)
    }

    private func playSelection(_ ids: Set<MediaItem.ID>, in sorted: [MacLCSongRow]) {
        guard let firstID = ids.first,
              let index = sorted.firstIndex(where: { $0.id == firstID }) else { return }
        app.play(sorted.map(\.item), startAt: index)
    }
}

// MARK: - Empty state & folder importer

private struct MacLCMusicEmptyState: View {
    var symbol: String
    var title: String
    var message: String
    @Binding var importingFolder: Bool

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            Button {
                importingFolder = true
            } label: {
                Label("Add Music Folder…", systemImage: "folder.badge.plus")
            }
            .maclcGlassButton(prominent: true)
        }
    }
}

private extension View {
    func musicFolderImporter(isPresented: Binding<Bool>) -> some View {
        modifier(MusicFolderImporterModifier(isPresented: isPresented))
    }

    @ViewBuilder
    func musicSubtitle(_ subtitle: String) -> some View {
        #if os(macOS)
        navigationSubtitle(subtitle)
        #else
        self
        #endif
    }
}

private struct MusicFolderImporterModifier: ViewModifier {
    @Environment(LibraryStore.self) private var library
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $isPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                library.addFolder(url)
            }
        }
    }
}

// MARK: - Previews

#Preview("Music") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCMusicLibraryView(section: .music)
            .navigationTitle("Music")
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Artists") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCMusicLibraryView(section: .artists)
            .navigationTitle("Artists")
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Albums") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCMusicLibraryView(section: .albums)
            .navigationTitle("Albums")
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Songs") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCMusicLibraryView(section: .songs)
            .navigationTitle("Songs")
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Genres") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCMusicLibraryView(section: .genres)
            .navigationTitle("Genres")
    }
    .maclcEnvironment(app)
    .environment(music)
}
