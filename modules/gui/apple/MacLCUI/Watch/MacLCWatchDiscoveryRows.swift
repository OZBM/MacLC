/*****************************************************************************
 * MacLCWatchDiscoveryRows.swift: Watch home rows that help choose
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

/* Rows placed between the catalog shelves of the Watch home so that it offers
 * choices instead of an endless scroll: a collection of this week's Edit shown
 * as its titles, "Because You Watched" from the latest title's genre, and a
 * card that picks one title for the person. */

import SwiftUI

/// A collection of The Edit as a poster shelf; "See All" opens the collection.
struct MacLCWatchSpotlightShelf: View {
    @Environment(WatchStore.self) private var watch
    var collection: WatchCollection
    var posterWidth: CGFloat

    @State private var titles: [WatchTitle] = []
    @State private var loading = true

    var body: some View {
        if loading || !titles.isEmpty {
            MacLCWatchShelf(
                String(localized: "From The Edit: \(collection.title)"),
                subtitle: collection.subtitle,
                items: titles,
                isLoading: loading,
                placeholderSize: CGSize(width: posterWidth, height: posterWidth / MacLCMetrics.posterAspect),
                seeAll: .collection(collection)
            ) { title in
                MacLCWatchPoster(title: title, width: posterWidth)
            }
            .task(id: collection.id) {
                titles = await watch.titles(in: collection)
                loading = false
            }
        }
    }
}

/// Titles in the genre of the latest one watched, without what was seen.
struct MacLCWatchBecauseYouWatchedShelf: View {
    @Environment(WatchStore.self) private var watch
    var mediaType: WatchMediaType?
    var posterWidth: CGFloat

    @State private var titles: [WatchTitle] = []
    @State private var loadedKey: String?

    private var source: (entry: WatchEntry, genre: String, catalog: WatchCatalog)? {
        let recent = watch.history
            .filter { mediaType == nil || $0.title.type == mediaType }
            .max { ($0.lastPlayed ?? .distantPast) < ($1.lastPlayed ?? .distantPast) }
        guard let recent, let genre = recent.title.genres.first,
              let catalog = watch.topCatalog(for: recent.title.type) else { return nil }
        return (recent, genre, catalog)
    }

    var body: some View {
        if let source {
            let key = "\(source.entry.id)|\(source.genre)"
            // Shown while loading, hidden once nothing new was found.
            if loadedKey != key || !titles.isEmpty {
                MacLCWatchShelf(
                    String(localized: "Because You Watched \(source.entry.title.name)"),
                    subtitle: String(localized: "More \(source.genre)"),
                    items: titles,
                    isLoading: loadedKey != key,
                    placeholderSize: CGSize(width: posterWidth, height: posterWidth / MacLCMetrics.posterAspect),
                    seeAll: .catalog(source.catalog, genre: source.genre,
                                     heading: maclcWatchGenreHeading(source.genre, type: source.catalog.type))
                ) { title in
                    MacLCWatchPoster(title: title, width: posterWidth)
                }
                .task(id: key) {
                    let seen = Set(watch.history.map(\.id))
                    let found = (try? await watch.titles(in: source.catalog, genre: source.genre)) ?? []
                    titles = Array(found.filter { !seen.contains($0.id) }.prefix(20))
                    loadedKey = key
                }
            }
        }
    }
}

/// "Can't decide?": opens the page of one unwatched title from this week's Edit.
struct MacLCWatchSurpriseCard: View {
    @Environment(WatchStore.self) private var watch
    var collections: [WatchCollection]
    var onOpen: (WatchTitle) -> Void

    @State private var picking = false

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "dice.fill")
                .font(.title)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Can’t decide?").font(.headline)
                Text("Let MacLC pick a title from this week’s Edit.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                Task { await pick() }
            } label: {
                if picking {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Surprise Me", systemImage: "sparkles")
                }
            }
            .maclcGlassButton(prominent: true)
            .disabled(picking || collections.isEmpty)
        }
        .padding(16)
        .maclcGlass(in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
        .padding(.horizontal, MacLCMetrics.sideInset)
        .accessibilityElement(children: .combine)
    }

    private func pick() async {
        picking = true
        defer { picking = false }
        let seen = Set(watch.history.map(\.id))
        for collection in collections.shuffled() {
            let unseen = await watch.titles(in: collection).filter { !seen.contains($0.id) }
            if let title = unseen.randomElement() {
                onOpen(title)
                return
            }
        }
    }
}
