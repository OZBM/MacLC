/*****************************************************************************
 * MacLCMediaComponents.swift: cards, rows, grids and menus every screen uses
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

/* In the place of VLCLibraryCollectionViewItem (card with artwork, badge,
 * progress, hover play button), VLCLibraryTableCellView (row),
 * VLCLibraryCollectionView (grid) and VLCLibraryMenuController (context
 * menu). Content is solid, never glass. Context menus open on right click
 * and on long press, so no action is right-click only. */

import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Grid or list, as VLCLibraryWindow's view-mode segmented control.
public enum MacLCViewMode: String, CaseIterable, Sendable {
    case grid, list
    public var symbol: String { self == .grid ? "square.grid.2x2" : "list.bullet" }
    public var title: String { self == .grid ? String(localized: "Grid") : String(localized: "List") }
}

/// An adaptive grid of cards; columns follow the width on every platform.
public struct MacLCMediaGrid<Item: Identifiable, Cell: View>: View {
    var items: [Item]
    var minWidth: CGFloat
    @ViewBuilder var cell: (Item) -> Cell
    public init(_ items: [Item], minWidth: CGFloat = 160, @ViewBuilder cell: @escaping (Item) -> Cell) {
        self.items = items; self.minWidth = minWidth; self.cell = cell
    }
    public var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: 20, alignment: .top)],
                  alignment: .leading, spacing: 28) {
            ForEach(items) { cell($0) }
        }
        .padding(.horizontal, MacLCMetrics.sideInset)
    }
}

/// A media card: artwork (poster for video, square for audio), duration
/// badge, resume bar, title and subtitle; play button on hover.
public struct MacLCMediaCard: View {
    @Environment(MacLCAppModel.self) private var app
    var item: MediaItem
    /// The list the item belongs to, so playing it queues its neighbours.
    var context: [MediaItem]
    @State private var hovering = false

    public init(item: MediaItem, context: [MediaItem] = []) { self.item = item; self.context = context }

    public var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 6) {
                MacLCArtwork(url: item.artworkURL, symbol: item.kind.symbol)
                    .aspectRatio(item.kind == .audio ? 1 : 16.0 / 9.0, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) {
                        if let duration = item.duration {
                            Text(duration.clock).font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.black.opacity(0.6), in: Capsule())
                                .foregroundStyle(.white).padding(6)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let progress = item.progress, progress > 0, progress < 1 {
                            ProgressView(value: progress).tint(.accentColor).padding(.horizontal, 8).padding(.bottom, 4)
                        }
                    }
                    .overlay {
                        if hovering {
                            Image(systemName: "play.fill").font(.title2).padding(14)
                                .maclcGlass(in: Circle())
                        }
                    }
                Text(item.title).font(.callout.weight(.medium)).lineLimit(2)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .maclcHover()
        .contextMenu { MacLCMediaMenu(items: [item]) }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays")
    }

    private func play() {
        let list = context.isEmpty ? [item] : context
        app.play(list, startAt: list.firstIndex(of: item) ?? 0)
    }
}

/// A group card (album, artist, show, playlist...): artwork, title, count.
public struct MacLCGroupCard: View {
    var group: MediaGroup
    public init(group: MediaGroup) { self.group = group }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MacLCArtwork(url: group.artworkURL, symbol: Self.symbol(group.kind),
                         cornerRadius: group.kind == .artist ? 200 : MacLCMetrics.corner)
                .aspectRatio(1, contentMode: .fit)
            Text(group.title).font(.callout.weight(.medium)).lineLimit(2)
            Text(group.subtitle ?? String(localized: "\(group.itemCount) items")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
        .maclcHover()
        .accessibilityElement(children: .combine)
    }

    public static func symbol(_ kind: MediaGroup.Kind) -> String {
        switch kind {
        case .album: "square.stack"
        case .artist: "music.mic"
        case .genre: "guitars"
        case .show, .season: "tv"
        case .playlist: "music.note.list"
        case .videoGroup: "rectangle.3.group"
        case .folder: "folder"
        }
    }
}

/// A list row: thumbnail, title, subtitle, duration.
public struct MacLCMediaRow: View {
    var item: MediaItem
    var showsArtwork = true
    public init(item: MediaItem, showsArtwork: Bool = true) { self.item = item; self.showsArtwork = showsArtwork }
    public var body: some View {
        HStack(spacing: 12) {
            if showsArtwork {
                MacLCArtwork(url: item.artworkURL, symbol: item.kind.symbol, cornerRadius: 6)
                    .frame(width: item.kind == .audio ? 40 : 64, height: 40)
            } else if let number = item.trackNumber {
                Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if item.isFavorite { Image(systemName: "heart.fill").foregroundStyle(.secondary).imageScale(.small) }
            if let duration = item.duration {
                Text(duration.clock).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: MacLCMetrics.hitTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// VLCLibraryMenuController's actions for one or more items.
public struct MacLCMediaMenu: View {
    @Environment(MacLCAppModel.self) private var app
    var items: [MediaItem]
    public init(items: [MediaItem]) { self.items = items }

    public var body: some View {
        Button { app.play(items) } label: { Label("Play", systemImage: "play") }
        Button { app.queue.enqueue(items, next: true) } label: { Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { app.queue.enqueue(items) } label: { Label("Add to Play Queue", systemImage: "text.append") }
        Divider()
        Menu {
            Button("New Playlist…") { app.prompt = .newPlaylist(items, suggestedName: "") }
            ForEach(app.library.playlists) { playlist in
                Button(playlist.title) { app.library.add(items, toPlaylist: playlist) }
            }
        } label: { Label("Add to Playlist", systemImage: "music.note.list") }
        if items.count == 1, let item = items.first {
            Button { app.library.setFavorite(item, !item.isFavorite) } label: {
                Label(item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                      systemImage: item.isFavorite ? "heart.slash" : "heart")
            }
            if item.kind == .video {
                Button { app.library.markWatched(item, item.progress != 1) } label: {
                    Label(item.progress == 1 ? "Mark as Unwatched" : "Mark as Watched", systemImage: "eye")
                }
            }
            Button { app.prompt = .info(item) } label: { Label("Get Info", systemImage: "info.circle") }
            if let url = item.url { ShareLink(item: url) }
            #if os(macOS)
            if let url = item.url, url.isFileURL {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
            }
            #endif
        }
        Divider()
        Button(role: .destructive) { app.prompt = .delete(items) } label: { Label("Delete…", systemImage: "trash") }
    }
}

/// Section header with an optional "See All" link, as the Home carousels.
public struct MacLCShelfHeader<Destination: View>: View {
    var title: String
    @ViewBuilder var destination: () -> Destination
    public init(_ title: String, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title; self.destination = destination
    }
    public var body: some View {
        HStack {
            Text(title).font(.title2.bold())
            Spacer()
            NavigationLink("See All") { destination().maclcPushedScreen() }
        }
        .padding(.horizontal, MacLCMetrics.sideInset)
    }
}

/// A horizontal shelf of cards (Home carousels).
public struct MacLCShelf: View {
    var items: [MediaItem]
    var cardWidth: CGFloat
    public init(items: [MediaItem], cardWidth: CGFloat = 220) { self.items = items; self.cardWidth = cardWidth }
    public var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(items) { MacLCMediaCard(item: $0, context: items).frame(width: cardWidth) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, MacLCMetrics.sideInset)
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
    }
}
