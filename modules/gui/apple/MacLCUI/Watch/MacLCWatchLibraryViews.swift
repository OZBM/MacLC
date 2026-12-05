/*****************************************************************************
 * MacLCWatchLibraryViews.swift: Watch Favorites and History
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

/* Watch Favorites (adaptive poster grid with sort menu) and Watch History
 * (day-grouped list with progress, swipe/context removal and Clear History).
 * Each screen owns a NavigationStack resolving MacLCWatchRoute destinations. */

import Foundation
import SwiftUI

// MARK: - Route Destination

private struct MacLCWatchLibraryRouteDestination: View {
    var route: MacLCWatchRoute

    var body: some View {
        switch route {
        case .title(let title, let playNow):
            MacLCWatchTitleView(title: title, playNow: playNow)
        case .catalog(_, _, let heading):
            ContentUnavailableView(
                heading,
                systemImage: "film.stack",
                description: Text("Browse this catalog from Watch.")
            )
        case .collection(let collection):
            ContentUnavailableView(
                collection.title,
                systemImage: collection.symbolName,
                description: Text(collection.subtitle)
            )
        }
    }
}

// MARK: - Favorites

private enum MacLCWatchFavoritesSort: String, CaseIterable, Identifiable {
    case dateAdded = "Date Added"
    case name = "Name"

    var id: String { rawValue }
}

public struct MacLCWatchFavoritesView: View {
    @Environment(WatchStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @AppStorage("MacLCWatchFavoritesSort")
    private var sortRaw: String = MacLCWatchFavoritesSort.dateAdded.rawValue

    public init() {}

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }
    private var posterWidth: CGFloat { isCompact ? 112 : 150 }

    private var sortOrder: MacLCWatchFavoritesSort {
        MacLCWatchFavoritesSort(rawValue: sortRaw) ?? .dateAdded
    }

    private var sortBinding: Binding<MacLCWatchFavoritesSort> {
        Binding(
            get: { sortOrder },
            set: { sortRaw = $0.rawValue }
        )
    }

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayedFavorites: [WatchEntry] {
        let filtered: [WatchEntry]
        if searchQuery.isEmpty {
            filtered = store.favorites
        } else {
            filtered = store.favorites.filter { entry in
                entry.title.name.localizedCaseInsensitiveContains(searchQuery)
            }
        }

        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .dateAdded:
                let lhsDate = lhs.favoriteDate ?? .distantPast
                let rhsDate = rhs.favoriteDate ?? .distantPast
                if lhsDate != rhsDate { return lhsDate > rhsDate }
                return lhs.title.name.localizedStandardCompare(rhs.title.name) == .orderedAscending
            case .name:
                return lhs.title.name.localizedStandardCompare(rhs.title.name) == .orderedAscending
            }
        }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.favorites.isEmpty {
                    ContentUnavailableView(
                        "No Favorites",
                        systemImage: "heart",
                        description: Text("Tap the heart on a movie or show to keep it here.")
                    )
                } else if displayedFavorites.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: posterWidth), spacing: isCompact ? 12 : 18)],
                            spacing: isCompact ? 16 : 24
                        ) {
                            ForEach(displayedFavorites) { entry in
                                MacLCWatchPoster(title: entry.title, width: posterWidth)
                            }
                        }
                        .padding(.horizontal, sideInset)
                        .padding(.vertical, 16)
                    }
                    #if !os(visionOS)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    #endif
                }
            }
            .navigationTitle("Favorites")
            .navigationDestination(for: MacLCWatchRoute.self) { route in
                MacLCWatchLibraryRouteDestination(route: route)
            }
            .toolbar {
                if !store.favorites.isEmpty {
                    ToolbarItem(placement: .automatic) {
                        Menu {
                            Picker("Sort By", selection: sortBinding) {
                                ForEach(MacLCWatchFavoritesSort.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                        .accessibilityLabel("Sort Favorites")
                    }
                }
            }
        }
    }
}

// MARK: - History

private enum MacLCWatchHistoryBucket: String, CaseIterable, Identifiable {
    case today = "Today"
    case yesterday = "Yesterday"
    case thisWeek = "This Week"
    case earlier = "Earlier"

    var id: String { rawValue }
}

private struct MacLCWatchHistoryGroup: Identifiable {
    var bucket: MacLCWatchHistoryBucket
    var entries: [WatchEntry]
    var id: String { bucket.id }
}

public struct MacLCWatchHistoryView: View {
    @Environment(WatchStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var showingClearConfirmation = false

    public init() {}

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredHistory: [WatchEntry] {
        let base: [WatchEntry]
        if searchQuery.isEmpty {
            base = store.history
        } else {
            base = store.history.filter { entry in
                entry.title.name.localizedCaseInsensitiveContains(searchQuery)
            }
        }
        return base.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    private var groupedHistory: [MacLCWatchHistoryGroup] {
        let calendar = Calendar.current
        let now = Date()
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start

        var buckets: [MacLCWatchHistoryBucket: [WatchEntry]] = [:]
        for entry in filteredHistory {
            let bucket: MacLCWatchHistoryBucket
            if let date = entry.lastPlayed {
                if calendar.isDateInToday(date) {
                    bucket = .today
                } else if calendar.isDateInYesterday(date) {
                    bucket = .yesterday
                } else if let startOfWeek, date >= startOfWeek {
                    bucket = .thisWeek
                } else {
                    bucket = .earlier
                }
            } else {
                bucket = .earlier
            }
            buckets[bucket, default: []].append(entry)
        }

        return MacLCWatchHistoryBucket.allCases.compactMap { bucket in
            guard let items = buckets[bucket], !items.isEmpty else { return nil }
            return MacLCWatchHistoryGroup(bucket: bucket, entries: items)
        }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    ContentUnavailableView(
                        "No History",
                        systemImage: "clock",
                        description: Text("Movies and shows you play appear here.")
                    )
                } else if groupedHistory.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                } else {
                    List {
                        ForEach(groupedHistory) { group in
                            Section(group.bucket.rawValue) {
                                ForEach(group.entries) { entry in
                                    NavigationLink(value: MacLCWatchRoute.title(entry.title)) {
                                        MacLCWatchHistoryRow(
                                            entry: entry,
                                            bucket: group.bucket,
                                            isCompact: isCompact
                                        )
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            removeFromHistory(entry.title)
                                        } label: {
                                            Label("Remove from History", systemImage: "clock.badge.xmark")
                                        }
                                    }
                                    .contextMenu {
                                        MacLCWatchTitleMenu(title: entry.title)
                                        if entry.lastPlayed == nil {
                                            Divider()
                                            Button(role: .destructive) {
                                                removeFromHistory(entry.title)
                                            } label: {
                                                Label("Remove from History", systemImage: "clock.badge.xmark")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    #if !os(visionOS)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    #endif
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: MacLCWatchRoute.self) { route in
                MacLCWatchLibraryRouteDestination(route: route)
            }
            .toolbar {
                if !store.history.isEmpty {
                    ToolbarItem(placement: .automatic) {
                        Button("Clear History…") {
                            showingClearConfirmation = true
                        }
                        .accessibilityLabel("Clear Watch History")
                    }
                }
            }
            .alert("Clear Watch History?", isPresented: $showingClearConfirmation) {
                Button("Clear History", role: .destructive) {
                    if reduceMotion {
                        store.clearHistory()
                    } else {
                        withAnimation(.snappy) { store.clearHistory() }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Resume points and watched marks for all movies and shows will be removed. Your favorites will stay.")
            }
        }
    }

    private func removeFromHistory(_ title: WatchTitle) {
        if reduceMotion {
            store.removeFromHistory(title)
        } else {
            withAnimation(.snappy) { store.removeFromHistory(title) }
        }
    }
}

// MARK: - History Row

private struct MacLCWatchHistoryRow: View {
    var entry: WatchEntry
    var bucket: MacLCWatchHistoryBucket
    var isCompact: Bool

    private var latestProgress: WatchProgress? {
        entry.progress.first
    }

    private var statusInfo: (text: String?, isWatched: Bool, fraction: Double?) {
        if entry.title.isSeries {
            if let latest = latestProgress {
                let epTag = (latest.season > 0 || latest.episode > 0)
                    ? "S\(latest.season), E\(latest.episode)"
                    : nil
                if latest.isWatched {
                    let text = epTag.map { "\($0) · Watched" } ?? "Watched"
                    return (text, true, nil)
                }
                if latest.fraction > 0.01 {
                    let remaining = latest.remaining > 0 ? maclcWatchFormatRemaining(latest.remaining) : nil
                    let text = [epTag, remaining].compactMap { $0 }.joined(separator: " · ")
                    return (text.isEmpty ? "In progress" : text, false, min(latest.fraction, 1))
                }
            }
            if let resume = entry.resume {
                let frac = (resume.kind == .resume && entry.fraction > 0.01) ? min(entry.fraction, 1) : nil
                return (resume.detailText, false, frac)
            }
            if entry.isWatched {
                return ("Watched", true, nil)
            }
            return (entry.title.releaseInfo, false, nil)
        } else {
            if entry.isWatched || latestProgress?.isWatched == true {
                return ("Watched", true, nil)
            }
            if let latest = latestProgress, latest.fraction > 0.01 {
                let remaining = latest.remaining > 0
                    ? maclcWatchFormatRemaining(latest.remaining)
                    : (entry.resume?.detailText ?? "In progress")
                return (remaining, false, min(latest.fraction, 1))
            }
            if entry.fraction > 0.01 {
                let text = entry.resume?.detailText ?? "In progress"
                return (text, false, min(entry.fraction, 1))
            }
            return (entry.title.releaseInfo, false, nil)
        }
    }

    private var lastPlayedText: String? {
        guard let date = entry.lastPlayed else { return nil }
        switch bucket {
        case .today:
            return date.formatted(date: .omitted, time: .shortened)
        case .yesterday:
            return "Yesterday, \(date.formatted(date: .omitted, time: .shortened))"
        case .thisWeek:
            return date.formatted(.dateTime.weekday(.wide).hour().minute())
        case .earlier:
            return date.formatted(date: .abbreviated, time: .shortened)
        }
    }

    var body: some View {
        let status = statusInfo
        HStack(spacing: 12) {
            MacLCArtwork(
                url: entry.title.posterURL,
                symbol: entry.title.isSeries ? "tv" : "film",
                cornerRadius: 8
            )
            .frame(width: isCompact ? 46 : 52, height: isCompact ? 69 : 78)

            VStack(alignment: .leading, spacing: 5) {
                Text(entry.title.name)
                    .font(.headline)
                    .lineLimit(2)

                if let fraction = status.fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: isCompact ? .infinity : 220)
                }

                if let text = status.text, !text.isEmpty {
                    HStack(spacing: 4) {
                        if status.isWatched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.tint)
                        }
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let lastPlayedText {
                    Text(lastPlayedText)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityLabelText: String {
        let status = statusInfo
        var parts = [entry.title.name]
        if let text = status.text, !text.isEmpty { parts.append(text) }
        if let lastPlayedText { parts.append("Last played \(lastPlayedText)") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Previews

#Preview("Watch Favorites") {
    let app = MacLCDemoBackend.makeApp()
    let sampleMovie = WatchTitle(
        id: "tt0111161",
        type: "movie",
        name: "The Shawshank Redemption",
        releaseInfo: "1994",
        genres: ["Drama"]
    )
    let sampleShow = WatchTitle(
        id: "tt0944947",
        type: "series",
        name: "Northwind Chronicles",
        releaseInfo: "2019–2024",
        genres: ["Sci-Fi", "Drama"]
    )
    app.watch.favorites = [
        WatchEntry(title: sampleMovie, isFavorite: true, favoriteDate: .now),
        WatchEntry(title: sampleShow, isFavorite: true, favoriteDate: .now.addingTimeInterval(-86_400)),
    ]
    app.watch.entries = Dictionary(uniqueKeysWithValues: app.watch.favorites.map { ($0.id, $0) })
    return MacLCWatchFavoritesView()
        .maclcEnvironment(app)
}

#Preview("Watch History") {
    let app = MacLCDemoBackend.makeApp()
    let sampleMovie = WatchTitle(
        id: "tt0111161",
        type: "movie",
        name: "The Shawshank Redemption",
        releaseInfo: "1994",
        genres: ["Drama"]
    )
    let sampleShow = WatchTitle(
        id: "tt0944947",
        type: "series",
        name: "Northwind Chronicles",
        releaseInfo: "2019–2024",
        genres: ["Sci-Fi", "Drama"]
    )
    let movieEntry = WatchEntry(
        title: sampleMovie,
        lastPlayed: .now.addingTimeInterval(-3_600),
        progress: [WatchProgress(videoID: sampleMovie.id, position: 5_400, duration: 6_780)],
        fraction: 5_400.0 / 6_780.0
    )
    let showEntry = WatchEntry(
        title: sampleShow,
        lastPlayed: .now.addingTimeInterval(-90_000),
        progress: [WatchProgress(videoID: "tt0944947:2:4", season: 2, episode: 4, position: 3_000, duration: 3_000, isWatched: true)],
        isWatched: true
    )
    app.watch.history = [movieEntry, showEntry]
    app.watch.entries = Dictionary(uniqueKeysWithValues: app.watch.history.map { ($0.id, $0) })
    return MacLCWatchHistoryView()
        .maclcEnvironment(app)
}
