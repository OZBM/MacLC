/*****************************************************************************
 * MacLCAlbumViews.swift: album, artist and genre detail pages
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

/* Ports MacLCAlbumDetailViewController, MacLCArtistDetailViewController,
 * MacLCGenreDetailViewController, MacLCDetailHeaderView,
 * MacLCLibraryDetailScaffold, MacLCTrackListController,
 * VLCLibraryAlbumTableCellView, VLCLibrarySongTableCellView,
 * VLCLibrarySongsTableViewSongPlayingTableCellView, and
 * VLCLibraryCollectionViewAudioGroupSupplementaryDetailView. */

import Observation
import SwiftUI

// MARK: - Music metadata store

/// Track metadata beyond MediaItem's single subtitle (for sortable Songs columns).
public struct AudioTrackMetadata: Hashable, Sendable {
    public var artist: String?
    public var album: String?
    public var genre: String?

    public init(artist: String? = nil, album: String? = nil, genre: String? = nil) {
        self.artist = artist
        self.album = album
        self.genre = genre
    }
}

/// Supplies audio relationships and per-track tags that LibraryStore does not carry.
public protocol MusicLibraryBackend: AnyObject {
    func attach(_ store: MusicLibraryStore)
    func metadata(for track: MediaItem) -> AudioTrackMetadata
    func genre(forAlbum album: MediaGroup) -> String?
    func artist(forAlbum album: MediaGroup) -> MediaGroup?
    func albums(forArtist artist: MediaGroup) async -> [MediaGroup]
    func albums(forGenre genre: MediaGroup) async -> [MediaGroup]
}

@Observable
public final class MusicLibraryStore {
    @ObservationIgnored let backend: any MusicLibraryBackend

    public init(backend: any MusicLibraryBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func metadata(for track: MediaItem) -> AudioTrackMetadata {
        backend.metadata(for: track)
    }

    public func genre(forAlbum album: MediaGroup) -> String? {
        backend.genre(forAlbum: album)
    }

    public func artist(forAlbum album: MediaGroup) -> MediaGroup? {
        backend.artist(forAlbum: album)
    }

    public func albums(forArtist artist: MediaGroup) async -> [MediaGroup] {
        await backend.albums(forArtist: artist)
    }

    public func albums(forGenre genre: MediaGroup) async -> [MediaGroup] {
        await backend.albums(forGenre: genre)
    }
}

extension MacLCDemoBackend: MusicLibraryBackend {
    private static let demoGenres = ["Rock", "Jazz", "Electronic"]

    public func attach(_ store: MusicLibraryStore) {}

    public func metadata(for track: MediaItem) -> AudioTrackMetadata {
        if track.id.hasPrefix("song-"), let index = Int(track.id.dropFirst(5)) {
            let artistName = track.subtitle ?? "Artist \(index % 4 + 1)"
            let albumTitle = "Album \((index - 1) % 6 + 1)"
            let genreName = Self.demoGenres[index % Self.demoGenres.count]
            return AudioTrackMetadata(artist: artistName, album: albumTitle, genre: genreName)
        }
        return AudioTrackMetadata(artist: track.subtitle, album: nil, genre: nil)
    }

    public func genre(forAlbum album: MediaGroup) -> String? {
        if album.id.hasPrefix("album-"), let index = Int(album.id.dropFirst(6)) {
            return Self.demoGenres[index % Self.demoGenres.count]
        }
        return nil
    }

    public func artist(forAlbum album: MediaGroup) -> MediaGroup? {
        if album.id.hasPrefix("album-"), let index = Int(album.id.dropFirst(6)) {
            let artistIndex = index % 4 + 1
            return MediaGroup(
                id: "artist-\(artistIndex)",
                kind: .artist,
                title: "Artist \(artistIndex)",
                itemCount: 5
            )
        }
        if let artistTitle = album.subtitle {
            return library?.artists.first { $0.title == artistTitle }
        }
        return nil
    }

    public func albums(forArtist artist: MediaGroup) async -> [MediaGroup] {
        let source = library?.albums ?? Self.albums
        return source.filter {
            self.artist(forAlbum: $0)?.id == artist.id || $0.subtitle == artist.title
        }
    }

    public func albums(forGenre genre: MediaGroup) async -> [MediaGroup] {
        let source = library?.albums ?? Self.albums
        return source.filter { self.genre(forAlbum: $0) == genre.title }
    }
}

// MARK: - Formatting helpers

enum MacLCAudioFormatting {
    static func count(_ value: Int, singular: String, plural: String) -> String {
        let formatted = value.formatted(.number)
        let key = "%@ " + (value == 1 ? singular : plural)
        return String.localizedStringWithFormat(Bundle.main.localizedString(forKey: key, value: nil, table: nil), formatted)
    }

    static func summaryDuration(_ duration: Duration) -> String {
        let seconds = Int(duration.seconds)
        guard seconds > 0 else { return "" }
        if seconds < 60 { return String(localized: "Less than a minute") }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? String(localized: "\(hours) hr, \(minutes) min") : String(localized: "\(hours) hr")
        }
        return String(localized: "\(minutes) min")
    }

    static func joinedDetails(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func matches(_ query: String, fields: [String?]) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return fields.contains { field in
            guard let field, !field.isEmpty else { return false }
            return field.localizedStandardContains(trimmed)
        }
    }
}

// MARK: - Sortable song row model

/// Flat sortable model for SwiftUI Table columns (KeyPathComparator requires Sendable KeyPaths).
nonisolated struct MacLCSongRow: Identifiable, Sendable {
    let item: MediaItem
    let id: String
    let title: String
    let artist: String
    let album: String
    let genre: String
    let trackNumber: Int
    let durationSeconds: Double
    let durationClock: String
    let playCount: Int
    let isFavorite: Bool

    @MainActor
    init(item: MediaItem, metadata: AudioTrackMetadata) {
        self.item = item
        self.id = item.id
        self.title = item.title
        self.artist = metadata.artist ?? item.subtitle ?? ""
        self.album = metadata.album ?? ""
        self.genre = metadata.genre ?? ""
        self.trackNumber = item.trackNumber ?? 0
        self.durationSeconds = item.duration?.seconds ?? 0
        self.durationClock = item.duration?.clock ?? ""
        self.playCount = item.playCount
        self.isFavorite = item.isFavorite
    }
}

// MARK: - Detail header (MacLCDetailHeaderView)

struct MacLCDetailHeaderView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var artworkURL: URL?
    var symbol: String
    var isCircular: Bool
    var title: String
    var subtitle: String?
    var subtitleGroup: MediaGroup?
    var detail: String
    /// Shown before `detail` as a link (an album's genre).
    var detailGroup: MediaGroup? = nil
    var onPlay: () -> Void
    var onShuffle: () -> Void
    var groupForMenu: MediaGroup

    var body: some View {
        Group {
            if sizeClass == .compact {
                VStack(spacing: 14) {
                    artwork(size: 168)
                    VStack(spacing: 4) {
                        titleView.multilineTextAlignment(.center)
                        subtitleView
                        if !detail.isEmpty {
                            detailView.multilineTextAlignment(.center)
                        }
                    }
                    actionButtons
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(alignment: .center, spacing: 24) {
                    artwork(size: 200)
                    VStack(alignment: .leading, spacing: 4) {
                        titleView
                        subtitleView
                        if !detail.isEmpty {
                            detailView
                        }
                        actionButtons.padding(.top, 12)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    private func artwork(size: CGFloat) -> some View {
        MacLCArtwork(
            url: artworkURL,
            symbol: symbol,
            cornerRadius: isCircular ? size / 2 : MacLCMetrics.corner
        )
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private var titleView: some View {
        Text(title)
            .font(.title.bold())
            .lineLimit(2)
    }

    @ViewBuilder
    private var subtitleView: some View {
        if let subtitle, !subtitle.isEmpty {
            if let subtitleGroup {
                NavigationLink(value: subtitleGroup) {
                    Text(subtitle)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .maclcHover()
                .accessibilityHint("Opens artist")
            } else {
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var detailView: some View {
        HStack(spacing: 4) {
            if let detailGroup {
                NavigationLink(value: detailGroup) {
                    Text(detailGroup.title).foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                .maclcHover()
                if !detail.isEmpty { Text("·") }
            }
            Text(detail).lineLimit(2)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private var actionButtons: some View {
        MacLCGlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onPlay) {
                    Label("Play", systemImage: "play.fill")
                        .font(.headline)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .maclcGlassButton(prominent: true)

                Button(action: onShuffle) {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.headline)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                }
                .maclcGlassButton()

                Menu {
                    MacLCGroupMenu(group: groupForMenu)
                } label: {
                    Image(systemName: "ellipsis")
                        .maclcHitTarget()
                }
                .menuIndicator(.hidden)
                .buttonBorderShape(.circle)
                .maclcGlassButton()
                .accessibilityLabel("More")
            }
        }
    }
}

// MARK: - Album detail (MacLCAlbumDetailViewController)

public struct MacLCAlbumDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(MusicLibraryStore.self) private var music

    let album: MediaGroup
    @State private var tracks: [MediaItem] = []
    @State private var isLoading = true
    @State private var selectedTrackID: MediaItem.ID?

    public init(album: MediaGroup) {
        self.album = album
    }

    private var filteredTracks: [MediaItem] {
        tracks.filter {
            let meta = music.metadata(for: $0)
            return MacLCAudioFormatting.matches(
                app.searchText,
                fields: [$0.title, $0.subtitle, meta.artist, meta.album]
            )
        }
    }

    private var artistGroup: MediaGroup? {
        music.artist(forAlbum: album)
    }

    private var genreGroup: MediaGroup? {
        guard let title = music.genre(forAlbum: album) else { return nil }
        return library.genres.first { $0.title == title }
            ?? MediaGroup(id: "genre-\(title)", kind: .genre, title: title)
    }

    private var detailText: String {
        let totalDuration = tracks.compactMap(\.duration).reduce(.zero, +)
        let songsPart = tracks.isEmpty
            ? ""
            : MacLCAudioFormatting.joinedDetails([
                MacLCAudioFormatting.count(tracks.count, singular: "song", plural: "songs"),
                MacLCAudioFormatting.summaryDuration(totalDuration),
            ])
        return MacLCAudioFormatting.joinedDetails([
            album.year.map(String.init) ?? "",
            songsPart,
        ])
    }

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                MacLCDetailHeaderView(
                    artworkURL: album.artworkURL,
                    symbol: "square.stack",
                    isCircular: false,
                    title: album.title,
                    subtitle: album.subtitle,
                    subtitleGroup: artistGroup,
                    detail: detailText,
                    detailGroup: genreGroup,
                    onPlay: { playAlbum(shuffled: false) },
                    onShuffle: { playAlbum(shuffled: true) },
                    groupForMenu: album
                )

                Divider().padding(.horizontal, 24)

                if isLoading && tracks.isEmpty {
                    ProgressView()
                        .padding(48)
                } else if filteredTracks.isEmpty {
                    if app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView(
                            "No Songs",
                            systemImage: "music.note",
                            description: Text("This album has no tracks.")
                        )
                        .padding(.top, 36)
                    } else {
                        ContentUnavailableView.search(text: app.searchText)
                            .padding(.top, 36)
                    }
                } else {
                    trackRows
                }
            }
        }
        .navigationTitle(album.title)
        .task(id: album.id) {
            isLoading = true
            tracks = await library.items(in: album)
            isLoading = false
        }
        .refreshable {
            tracks = await library.items(in: album)
        }
    }

    private var trackRows: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(filteredTracks.enumerated()), id: \.element.id) { index, track in
                let isPlaying = player.current?.id == track.id
                let showArtist = track.subtitle != nil && track.subtitle != album.subtitle
                MacLCSongCell(
                    track: track,
                    fallbackNumber: index + 1,
                    subtitle: showArtist ? track.subtitle : nil,
                    isCurrent: isPlaying,
                    isActivelyPlaying: isPlaying && player.state == .playing,
                    isSelected: selectedTrackID == track.id,
                    onPlay: {
                        selectedTrackID = track.id
                        app.play(filteredTracks, startAt: index)
                    }
                )
                .padding(.horizontal, 16)
                if index < filteredTracks.count - 1 {
                    Divider().padding(.leading, 64).padding(.trailing, 16)
                }
            }
        }
        .padding(.vertical, 8)
        .focusable()
        .onKeyPress(.return) {
            guard let id = selectedTrackID,
                  let index = filteredTracks.firstIndex(where: { $0.id == id }) else {
                return .ignored
            }
            app.play(filteredTracks, startAt: index)
            return .handled
        }
    }

    private func playAlbum(shuffled: Bool) {
        let list = tracks
        guard !list.isEmpty else { return }
        app.play(shuffled ? list.shuffled() : list, startAt: 0)
    }
}

// MARK: - Artist detail (MacLCArtistDetailViewController / library.AudioDetailGroup)

public struct MacLCArtistDetailView: View {
    enum ArtistTab: String, CaseIterable {
        case albums = "Albums"
        case songs = "Songs"
    }

    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(MusicLibraryStore.self) private var music

    let artist: MediaGroup
    var showAlbumTracksInline: Bool

    @State private var albums: [MediaGroup] = []
    @State private var songs: [MediaItem] = []
    @State private var tab: ArtistTab = .albums
    @State private var isLoading = true

    public init(artist: MediaGroup, showAlbumTracksInline: Bool = false) {
        self.artist = artist
        self.showAlbumTracksInline = showAlbumTracksInline
    }

    private var filteredAlbums: [MediaGroup] {
        albums.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var filteredSongs: [MediaItem] {
        songs.filter {
            let meta = music.metadata(for: $0)
            return MacLCAudioFormatting.matches(
                app.searchText,
                fields: [$0.title, $0.subtitle, meta.artist, meta.album]
            )
        }
    }

    private var detailText: String {
        MacLCAudioFormatting.joinedDetails([
            albums.isEmpty ? "" : MacLCAudioFormatting.count(albums.count, singular: "album", plural: "albums"),
            songs.isEmpty ? "" : MacLCAudioFormatting.count(songs.count, singular: "song", plural: "songs"),
        ])
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MacLCDetailHeaderView(
                    artworkURL: artist.artworkURL,
                    symbol: "music.mic",
                    isCircular: true,
                    title: artist.title,
                    subtitle: nil,
                    subtitleGroup: nil,
                    detail: detailText,
                    onPlay: { playArtist(shuffled: false) },
                    onShuffle: { playArtist(shuffled: true) },
                    groupForMenu: artist
                )

                Picker("Show", selection: $tab) {
                    ForEach(ArtistTab.allCases, id: \.self) { choice in
                        Text(LocalizedStringKey(choice.rawValue)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 260)
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

                Divider().padding(.horizontal, 24)

                if isLoading && albums.isEmpty && songs.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(48)
                } else if tab == .albums {
                    albumsBody
                } else {
                    songsBody
                }
            }
        }
        .navigationTitle(artist.title)
        .task(id: artist.id) {
            isLoading = true
            async let loadedAlbums = music.albums(forArtist: artist)
            async let loadedSongs = library.items(in: artist)
            albums = await loadedAlbums
            songs = await loadedSongs
            isLoading = false
        }
        .refreshable {
            albums = await music.albums(forArtist: artist)
            songs = await library.items(in: artist)
        }
    }

    @ViewBuilder
    private var albumsBody: some View {
        if filteredAlbums.isEmpty {
            emptyPlaceholder(emptyTitle: "No Albums", symbol: "square.stack")
        } else if showAlbumTracksInline {
            LazyVStack(spacing: 20) {
                ForEach(filteredAlbums) { album in
                    MacLCAlbumListCell(album: album)
                    if album.id != filteredAlbums.last?.id {
                        Divider().padding(.horizontal, 24)
                    }
                }
            }
            .padding(.vertical, 16)
        } else {
            MacLCMediaGrid(filteredAlbums, minWidth: 160) { album in
                NavigationLink(value: album) {
                    MacLCGroupCard(group: album)
                }
                .buttonStyle(.plain)
                .contextMenu { MacLCGroupMenu(group: album) }
            }
            .padding(.vertical, 20)
        }
    }

    @ViewBuilder
    private var songsBody: some View {
        if filteredSongs.isEmpty {
            emptyPlaceholder(emptyTitle: "No Songs", symbol: "music.note")
        } else {
            MacLCSongsCollectionBody(
                songs: filteredSongs,
                showArtistColumn: false,
                showAlbumColumn: true,
                showGenreColumn: false
            )
            .frame(minHeight: 360)
        }
    }

    @ViewBuilder
    private func emptyPlaceholder(emptyTitle: String, symbol: String) -> some View {
        if app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: symbol)
                .frame(maxWidth: .infinity)
                .padding(.top, 36)
        } else {
            ContentUnavailableView.search(text: app.searchText)
                .frame(maxWidth: .infinity)
                .padding(.top, 36)
        }
    }

    private func playArtist(shuffled: Bool) {
        let list = songs
        guard !list.isEmpty else { return }
        app.play(shuffled ? list.shuffled() : list, startAt: 0)
    }
}

// MARK: - Genre detail (MacLCGenreDetailViewController / library.AudioDetailGroup)

public struct MacLCGenreDetailView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(MusicLibraryStore.self) private var music

    let genre: MediaGroup
    var showAlbumTracksInline: Bool

    @State private var albums: [MediaGroup] = []
    @State private var songs: [MediaItem] = []
    @State private var isLoading = true

    public init(genre: MediaGroup, showAlbumTracksInline: Bool = false) {
        self.genre = genre
        self.showAlbumTracksInline = showAlbumTracksInline
    }

    private var filteredAlbums: [MediaGroup] {
        albums.filter {
            MacLCAudioFormatting.matches(app.searchText, fields: [$0.title, $0.subtitle])
        }
    }

    private var filteredSongs: [MediaItem] {
        songs.filter {
            let meta = music.metadata(for: $0)
            return MacLCAudioFormatting.matches(
                app.searchText,
                fields: [$0.title, $0.subtitle, meta.artist, meta.album]
            )
        }
    }

    private var detailText: String {
        let songCount = max(songs.count, genre.itemCount)
        return MacLCAudioFormatting.joinedDetails([
            albums.isEmpty ? "" : MacLCAudioFormatting.count(albums.count, singular: "album", plural: "albums"),
            songCount > 0 ? MacLCAudioFormatting.count(songCount, singular: "song", plural: "songs") : "",
        ])
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MacLCDetailHeaderView(
                    artworkURL: genre.artworkURL,
                    symbol: "guitars",
                    isCircular: false,
                    title: genre.title,
                    subtitle: nil,
                    subtitleGroup: nil,
                    detail: detailText,
                    onPlay: { playGenre(shuffled: false) },
                    onShuffle: { playGenre(shuffled: true) },
                    groupForMenu: genre
                )

                Divider().padding(.horizontal, 24)

                if isLoading && albums.isEmpty && songs.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(48)
                } else if !filteredAlbums.isEmpty {
                    if showAlbumTracksInline {
                        LazyVStack(spacing: 20) {
                            ForEach(filteredAlbums) { album in
                                MacLCAlbumListCell(album: album)
                                if album.id != filteredAlbums.last?.id {
                                    Divider().padding(.horizontal, 24)
                                }
                            }
                        }
                        .padding(.vertical, 16)
                    } else {
                        MacLCMediaGrid(filteredAlbums, minWidth: 160) { album in
                            NavigationLink(value: album) {
                                MacLCGroupCard(group: album)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { MacLCGroupMenu(group: album) }
                        }
                        .padding(.vertical, 20)
                    }
                } else if !filteredSongs.isEmpty {
                    MacLCSongsCollectionBody(
                        songs: filteredSongs,
                        showArtistColumn: true,
                        showAlbumColumn: true,
                        showGenreColumn: false
                    )
                    .frame(minHeight: 360)
                } else if app.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView("No Albums", systemImage: "square.stack")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                } else {
                    ContentUnavailableView.search(text: app.searchText)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                }
            }
        }
        .navigationTitle(genre.title)
        .task(id: genre.id) {
            isLoading = true
            async let loadedAlbums = music.albums(forGenre: genre)
            async let loadedSongs = library.items(in: genre)
            albums = await loadedAlbums
            songs = await loadedSongs
            isLoading = false
        }
        .refreshable {
            albums = await music.albums(forGenre: genre)
            songs = await library.items(in: genre)
        }
    }

    private func playGenre(shuffled: Bool) {
        let list = songs
        guard !list.isEmpty else { return }
        app.play(shuffled ? list.shuffled() : list, startAt: 0)
    }
}

// MARK: - Album list cell (VLCLibraryAlbumTableCellView)

/// Album row with square artwork, clickable artist & genre links, year,
/// duration, play button, and embedded numbered track rows.
struct MacLCAlbumListCell: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(MusicLibraryStore.self) private var music

    let album: MediaGroup
    @State private var tracks: [MediaItem] = []
    @State private var hoveringArtwork = false

    private var artistGroup: MediaGroup? {
        music.artist(forAlbum: album)
    }

    private var genreGroup: MediaGroup? {
        guard let title = music.genre(forAlbum: album) else { return nil }
        return library.genres.first { $0.title == title }
            ?? MediaGroup(id: "genre-\(title)", kind: .genre, title: title)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    playAlbum()
                } label: {
                    MacLCArtwork(url: album.artworkURL, symbol: "square.stack")
                        .frame(width: 112, height: 112)
                        .overlay {
                            if hoveringArtwork {
                                Image(systemName: "play.fill")
                                    .font(.title2)
                                    .padding(12)
                                    .maclcGlass(in: Circle())
                            }
                        }
                }
                .buttonStyle(.plain)
                .onHover { hoveringArtwork = $0 }
                .maclcHover()
                .accessibilityLabel("Play \(album.title)")

                if let duration = album.duration {
                    Text(MacLCAudioFormatting.summaryDuration(duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let year = album.year {
                    Text(String(year))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    NavigationLink(value: album) {
                        Text(album.title)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        playAlbum()
                    } label: {
                        Image(systemName: "play.fill")
                            .maclcHitTarget()
                    }
                    .maclcGlassButton()
                    .accessibilityLabel("Play \(album.title)")
                }

                HStack(spacing: 8) {
                    if let artistName = album.subtitle, !artistName.isEmpty {
                        if let artistGroup {
                            NavigationLink(value: artistGroup) {
                                Text(artistName)
                                    .font(.subheadline)
                                    .foregroundStyle(.tint)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(artistName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let genreGroup {
                        Text("·").foregroundStyle(.tertiary)
                        NavigationLink(value: genreGroup) {
                            Text(genreGroup.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        let isCurrent = player.current?.id == track.id
                        MacLCSongCell(
                            track: track,
                            fallbackNumber: index + 1,
                            subtitle: nil,
                            isCurrent: isCurrent,
                            isActivelyPlaying: isCurrent && player.state == .playing,
                            isSelected: false,
                            onPlay: { app.play(tracks, startAt: index) }
                        )
                        if index < tracks.count - 1 {
                            Divider().padding(.leading, 40)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
        .contextMenu { MacLCGroupMenu(group: album) }
        .task(id: album.id) {
            tracks = await library.items(in: album)
        }
    }

    private func playAlbum() {
        guard !tracks.isEmpty else {
            Task {
                let loaded = await library.items(in: album)
                if !loaded.isEmpty { app.play(loaded, startAt: 0) }
            }
            return
        }
        app.play(tracks, startAt: 0)
    }
}

// MARK: - Song cell & now-playing indicator (VLCLibrarySongTableCellView / SongPlayingCell)

struct MacLCNowPlayingIndicator: View {
    var isPlaying: Bool

    var body: some View {
        Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
            .foregroundStyle(.tint)
            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            .accessibilityLabel(isPlaying ? "Now playing" : "Paused")
    }
}

struct MacLCSongCell: View {
    @Environment(MacLCAppModel.self) private var app
    let track: MediaItem
    let fallbackNumber: Int
    var subtitle: String?
    var isCurrent: Bool
    var isActivelyPlaying: Bool
    var isSelected: Bool
    var onPlay: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                leadingColumn
                    .frame(width: 32, alignment: .trailing)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if track.isFavorite {
                    Image(systemName: "heart.fill")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Favorite")
                }

                if let duration = track.duration {
                    Text(duration.clock)
                        .font(.callout.monospacedDigit())
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: MacLCMetrics.hitTarget)
            .background(isSelected ? Color.accentColor.opacity(0.14) : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .maclcHover()
        .contextMenu { MacLCMediaMenu(items: [track]) }
        .swipeActions(edge: .trailing) {
            Button {
                app.queue.enqueue([track], next: true)
            } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .tint(.accentColor)

            Button {
                app.library.setFavorite(track, !track.isFavorite)
            } label: {
                Label(
                    track.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: track.isFavorite ? "heart.slash" : "heart"
                )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays")
    }

    @ViewBuilder
    private var leadingColumn: some View {
        if hovering {
            Image(systemName: "play.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tint)
        } else if isCurrent {
            MacLCNowPlayingIndicator(isPlaying: isActivelyPlaying)
                .font(.caption)
        } else {
            let number = track.trackNumber ?? fallbackNumber
            Text(number > 0 ? "\(number)" : "—")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Group context menu (MacLCLibraryActions.contextMenuForItems)

struct MacLCGroupMenu: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    let group: MediaGroup

    var body: some View {
        Button {
            runWithItems { app.play($0, startAt: 0) }
        } label: {
            Label("Play", systemImage: "play")
        }

        Button {
            runWithItems { app.play($0.shuffled(), startAt: 0) }
        } label: {
            Label("Shuffle", systemImage: "shuffle")
        }

        Button {
            runWithItems { app.queue.enqueue($0, next: true) }
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            runWithItems { app.queue.enqueue($0) }
        } label: {
            Label("Add to Play Queue", systemImage: "text.append")
        }

        Divider()

        Menu {
            Button("New Playlist…") {
                runWithItems { app.prompt = .newPlaylist($0, suggestedName: group.title) }
            }
            if !library.playlists.isEmpty {
                Divider()
                ForEach(library.playlists) { playlist in
                    Button(playlist.title) {
                        runWithItems { library.add($0, toPlaylist: playlist) }
                    }
                }
            }
        } label: {
            Label("Add to Playlist", systemImage: "music.note.list")
        }
    }

    private func runWithItems(_ action: @escaping ([MediaItem]) -> Void) {
        Task {
            let items = await library.items(in: group)
            if !items.isEmpty {
                action(items)
            }
        }
    }
}

// MARK: - Previews

#Preview("Album Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCAlbumDetailView(album: app.library.albums[0])
            .navigationDestination(for: MediaGroup.self) { group in
                MacLCMusicGroupDestination(group: group)
            }
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Artist Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCArtistDetailView(artist: app.library.artists[0])
            .navigationDestination(for: MediaGroup.self) { group in
                MacLCMusicGroupDestination(group: group)
            }
    }
    .maclcEnvironment(app)
    .environment(music)
}

#Preview("Genre Detail") {
    let demo = MacLCDemoBackend()
    let app = MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: demo, browse: demo, settings: demo))
    let music = MusicLibraryStore(backend: demo)
    NavigationStack {
        MacLCGenreDetailView(genre: app.library.genres[0])
            .navigationDestination(for: MediaGroup.self) { group in
                MacLCMusicGroupDestination(group: group)
            }
    }
    .maclcEnvironment(app)
    .environment(music)
}
