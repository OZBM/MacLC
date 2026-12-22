/*****************************************************************************
 * MacLCYouTubeFeedViews.swift: Home, account feeds and search results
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

import Foundation
import SwiftUI

// MARK: - Root Container (Feed + Search + Unavailable Banner)

struct MacLCYouTubeFeedRootView: View {
    @Environment(YouTubeStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var section: MacLCSection

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private var searchQuery: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        searchQuery.count >= 2
    }

    var body: some View {
        if let unavailable = store.unavailableReason {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MacLCYouTubeUnavailableBanner(error: unavailable) {
                        Task { _ = try? await store.home(category: nil, limit: 30) }
                    }
                }
                .padding(sideInset)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        } else {
            ZStack {
                MacLCYouTubeSectionFeedView(section: section)
                    .opacity(isSearching ? 0 : 1)
                    .allowsHitTesting(!isSearching)
                    .accessibilityHidden(isSearching)

                if isSearching {
                    MacLCYouTubeSearchView(query: searchQuery)
                }
            }
        }
    }
}

// MARK: - Home & Account Feeds

struct MacLCYouTubeSectionFeedView: View {
    @Environment(YouTubeStore.self) private var store
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var section: MacLCSection

    private enum HomeChip: Hashable {
        case forYou
        case category(YouTubeCategory)

        var title: String {
            switch self {
            case .forYou: String(localized: "For You")
            case .category(let cat): cat.title
            }
        }
    }

    private struct LoadKey: Equatable {
        var section: MacLCSection
        var chip: HomeChip?
        var limit: Int
        var isSignedIn: Bool
        var reloadToken: Int
    }

    @State private var selectedChip: HomeChip?
    @State private var videos: [YouTubeVideo] = []
    @State private var playlists: [YouTubePlaylist] = []
    @State private var mayHaveMore = false
    @State private var limit = 30
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var error: YouTubeError?
    @State private var reloadToken = 0
    @Namespace private var chipNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The last page of each feed, shown at once when the feed's view is
    /// rebuilt (switching sections) while the fresh page loads.
    private static var lastPages: [String: YouTubePage] = [:]

    private static func cacheKey(section: MacLCSection, chip: HomeChip?, isSignedIn: Bool) -> String {
        "\(section)|\(String(describing: chip))|\(isSignedIn)"
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private var homeChips: [HomeChip] {
        let categories = store.categories
        if store.isSignedIn {
            let topicChips = categories.filter { !$0.id.isEmpty }.map { HomeChip.category($0) }
            return [.forYou] + topicChips
        }
        return categories.map { HomeChip.category($0) }
    }

    private var activeHomeChip: HomeChip? {
        guard section == .youtubeHome else { return nil }
        if let selectedChip, homeChips.contains(selectedChip) {
            return selectedChip
        }
        return homeChips.first
    }

    var body: some View {
        Group {
            if requiresSignIn && !store.isSignedIn {
                MacLCYouTubeSignInPrompt(feedTitle: feedDisplayTitle)
            } else if let error, currentListIsEmpty {
                errorState(error)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if section == .youtubeHome && !homeChips.isEmpty {
                            homeChipsBar
                        }
                        feedBody
                    }
                    .padding(.vertical, 12)
                }
                .refreshable {
                    limit = 30
                    reloadToken += 1
                }
            }
        }
        .task(id: LoadKey(section: section, chip: activeHomeChip, limit: limit,
                          isSignedIn: store.isSignedIn, reloadToken: reloadToken)) {
            await loadFeed()
        }
        .onChange(of: store.isSignedIn) {
            selectedChip = nil
            limit = 30
            videos = []
            playlists = []
            mayHaveMore = false
            error = nil
        }
    }

    // MARK: Subviews

    private var homeChipsBar: some View {
        ScrollView(.horizontal) {
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(homeChips, id: \.self) { chip in
                        let isSelected = activeHomeChip == chip
                        Button {
                            guard activeHomeChip != chip else { return }
                            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.20, extraBounce: 0)) {
                                selectedChip = chip
                            }
                            limit = 30
                            let key = Self.cacheKey(section: section, chip: chip, isSignedIn: store.isSignedIn)
                            if let cached = Self.lastPages[key] {
                                show(cached)
                            } else {
                                videos = []
                                mayHaveMore = false
                            }
                            error = nil
                        } label: {
                            Text(chip.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        }
                        .maclcGlassButton(prominent: isSelected)
                        .buttonBorderShape(.capsule)
                        .maclcGlassID(isSelected ? "activeChip" : chip.title, in: chipNamespace)
                    }
                }
                .padding(.horizontal, sideInset)
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var feedBody: some View {
        if isLoading && currentListIsEmpty {
            loadingSkeleton
        } else if currentListIsEmpty {
            emptyState
        } else if section == .youtubePlaylists {
            playlistsGrid
        } else if section == .youtubeHistory {
            historyList
        } else {
            videosContent
        }
    }

    private var loadingSkeleton: some View {
        Group {
            if section == .youtubeHistory {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<8, id: \.self) { _ in
                        MacLCYouTubeRowPlaceholder(thumbWidth: isCompact ? 132 : 200)
                    }
                }
                .padding(.horizontal, sideInset)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(0..<12, id: \.self) { _ in
                        MacLCYouTubeVideoCardPlaceholder()
                    }
                }
                .padding(.horizontal, sideInset)
            }
        }
    }

    @ViewBuilder
    private var videosContent: some View {
        let shorts = section == .youtubeHome ? videos.filter(\.isShort) : []
        let regular = section == .youtubeHome ? videos.filter { !$0.isShort } : videos

        if !shorts.isEmpty {
            MacLCYouTubeShortsShelf(videos: shorts)
        }

        if !regular.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                      alignment: .leading, spacing: 24) {
                ForEach(regular) { video in
                    MacLCYouTubeVideoCard(video: video)
                        .onAppear {
                            if video.id == regular.last?.id || video.id == videos.last?.id {
                                loadMoreIfNeeded()
                            }
                        }
                }
            }
            .padding(.horizontal, sideInset)
        } else if !shorts.isEmpty, let lastShort = shorts.last {
            Color.clear
                .frame(height: 1)
                .onAppear {
                    _ = lastShort
                    loadMoreIfNeeded()
                }
        }

        if isLoadingMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
    }

    private var playlistsGrid: some View {
        VStack(spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                      alignment: .leading, spacing: 24) {
                ForEach(playlists) { playlist in
                    MacLCYouTubePlaylistCard(playlist: playlist)
                        .onAppear {
                            if playlist.id == playlists.last?.id {
                                loadMoreIfNeeded()
                            }
                        }
                }
            }
            .padding(.horizontal, sideInset)

            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
    }

    private var historyList: some View {
        let groups = groupedHistoryVideos
        return LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(groups, id: \.title) { group in
                if let heading = group.title {
                    Text(heading)
                        .font(.title3.bold())
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)
                }

                ForEach(group.videos) { video in
                    MacLCYouTubeVideoRow(video: video)
                        .onAppear {
                            if video.id == videos.last?.id {
                                loadMoreIfNeeded()
                            }
                        }
                }
            }

            if isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, sideInset)
        .frame(maxWidth: 1100, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func errorState(_ err: YouTubeError) -> some View {
        if err.kind == .signInRequired {
            MacLCYouTubeSignInPrompt(feedTitle: feedDisplayTitle)
        } else {
            ContentUnavailableView {
                Label(err.title, systemImage: "wifi.exclamationmark")
            } description: {
                Text(err.detail)
            } actions: {
                Button("Try Again") {
                    reloadToken += 1
                }
                .maclcGlassButton(prominent: true)
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing Here Yet",
            systemImage: section.symbol,
            description: Text(emptyDescription)
        )
        .frame(maxWidth: .infinity, minHeight: 320)
    }

    // MARK: Helpers & Loading

    private var requiresSignIn: Bool {
        switch section {
        case .youtubeSubscriptions, .youtubeHistory, .youtubeWatchLater, .youtubeLiked, .youtubePlaylists:
            true
        default:
            false
        }
    }

    private var currentListIsEmpty: Bool {
        section == .youtubePlaylists ? playlists.isEmpty : videos.isEmpty
    }

    private var feedDisplayTitle: String {
        switch section {
        case .youtubeHome: String(localized: "Recommendations")
        case .youtubeSubscriptions: String(localized: "Subscriptions")
        case .youtubeHistory: String(localized: "History")
        case .youtubeWatchLater: String(localized: "Watch Later")
        case .youtubeLiked: String(localized: "Liked Videos")
        case .youtubePlaylists: String(localized: "Playlists")
        default: section.title
        }
    }

    private var emptyDescription: String {
        switch section {
        case .youtubeSubscriptions: String(localized: "Videos from channels you subscribe to appear here.")
        case .youtubeHistory: String(localized: "Videos you watch on YouTube appear here.")
        case .youtubeWatchLater: String(localized: "Videos you save to Watch Later appear here.")
        case .youtubeLiked: String(localized: "Videos you like on YouTube appear here.")
        case .youtubePlaylists: String(localized: "Your YouTube playlists appear here.")
        default: String(localized: "Check your connection or try another topic.")
        }
    }

    private struct HistoryGroup {
        var title: String?
        var videos: [YouTubeVideo]
    }

    private var groupedHistoryVideos: [HistoryGroup] {
        guard videos.contains(where: { $0.published != nil }) else {
            return [HistoryGroup(title: nil, videos: videos)]
        }
        let calendar = Calendar.current
        let now = Date.now
        var groups: [HistoryGroup] = []
        for video in videos {
            let bucket: String
            if let date = video.published {
                if calendar.isDateInToday(date) {
                    bucket = String(localized: "Today")
                } else if calendar.isDateInYesterday(date) {
                    bucket = String(localized: "Yesterday")
                } else if let weekAgo = calendar.date(byAdding: .day, value: -7, to: now), date >= weekAgo {
                    bucket = String(localized: "This Week")
                } else {
                    bucket = String(localized: "Earlier")
                }
            } else {
                bucket = String(localized: "Earlier")
            }

            if let last = groups.last, last.title == bucket {
                groups[groups.count - 1].videos.append(video)
            } else {
                groups.append(HistoryGroup(title: bucket, videos: [video]))
            }
        }
        return groups
    }

    private func loadMoreIfNeeded() {
        guard mayHaveMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        limit += 30
    }

    private func show(_ page: YouTubePage) {
        mayHaveMore = page.mayHaveMore
        if section == .youtubePlaylists {
            playlists = page.results.compactMap {
                if case .playlist(let p) = $0 { p } else { nil }
            }
        } else {
            videos = page.videos
        }
    }

    private func loadFeed() async {
        if requiresSignIn && !store.isSignedIn { return }

        let appending = limit > 30 && !currentListIsEmpty
        let cacheKey = Self.cacheKey(section: section, chip: activeHomeChip, isSignedIn: store.isSignedIn)
        if !appending, currentListIsEmpty, let cached = Self.lastPages[cacheKey] {
            show(cached)
        } else if !appending {
            isLoading = true
        }
        error = nil

        do {
            let page: YouTubePage
            switch section {
            case .youtubeHome:
                switch activeHomeChip {
                case .forYou:
                    page = try await store.feed(.recommended, limit: limit)
                case .category(let category):
                    page = try await store.home(category: category.id.isEmpty ? nil : category, limit: limit)
                case nil:
                    page = try await store.home(category: nil, limit: limit)
                }
            case .youtubeSubscriptions:
                page = try await store.feed(.subscriptions, limit: limit)
            case .youtubeHistory:
                page = try await store.feed(.history, limit: limit)
            case .youtubeWatchLater:
                page = try await store.feed(.watchLater, limit: limit)
            case .youtubeLiked:
                page = try await store.feed(.liked, limit: limit)
            case .youtubePlaylists:
                page = try await store.feed(.playlists, limit: limit)
            default:
                page = try await store.home(category: nil, limit: limit)
            }

            guard !Task.isCancelled else { return }
            Self.lastPages[cacheKey] = page
            show(page)
            isLoading = false
            isLoadingMore = false
        } catch let err as YouTubeError {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                videos = []
                playlists = []
                error = err
            }
        } catch {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                videos = []
                playlists = []
                self.error = YouTubeError(kind: .network, title: "Can't Reach YouTube", detail: error.localizedDescription)
            }
        }
    }
}

// MARK: - Search Results

struct MacLCYouTubeSearchView: View {
    @Environment(YouTubeStore.self) private var store
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var query: String

    @State private var filter: YouTubeSearchFilter = .all
    @State private var results: [YouTubeResult] = []
    @State private var mayHaveMore = false
    @State private var limit = 30
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var error: YouTubeError?
    @State private var lastQuery = ""
    @State private var reloadToken = 0

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private struct SearchKey: Equatable {
        var query: String
        var filter: YouTubeSearchFilter
        var limit: Int
        var reloadToken: Int
        var isSignedIn: Bool
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                filterChipsBar
                searchBody
            }
            .padding(.vertical, 12)
        }
        .task(id: SearchKey(query: query, filter: filter, limit: limit,
                            reloadToken: reloadToken, isSignedIn: store.isSignedIn)) {
            await performSearch()
        }
        .onChange(of: query) {
            limit = 30
            mayHaveMore = false
        }
        .onChange(of: filter) {
            limit = 30
            results = []
            mayHaveMore = false
            error = nil
        }
    }

    private var filterChipsBar: some View {
        ScrollView(.horizontal) {
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(YouTubeSearchFilter.allCases, id: \.self) { item in
                        Button {
                            filter = item
                        } label: {
                            Text(filterTitle(item))
                                .font(.subheadline.weight(.medium))
                        }
                        .maclcGlassButton(prominent: filter == item)
                        .buttonBorderShape(.capsule)
                    }
                }
                .padding(.horizontal, sideInset)
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var searchBody: some View {
        if let error, results.isEmpty {
            if error.kind == .signInRequired {
                MacLCYouTubeSignInPrompt(feedTitle: String(localized: "Search"))
            } else {
                ContentUnavailableView {
                    Label(error.title, systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.detail)
                } actions: {
                    Button("Try Again") { reloadToken += 1 }
                        .maclcGlassButton(prominent: true)
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            }
        } else if isLoading && results.isEmpty {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(0..<8, id: \.self) { _ in
                    MacLCYouTubeRowPlaceholder(thumbWidth: isCompact ? 132 : 200)
                }
            }
            .padding(.horizontal, sideInset)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        } else if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .frame(maxWidth: .infinity, minHeight: 280)
        } else {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(results) { result in
                    resultRow(result)
                        .onAppear {
                            if result.id == results.last?.id {
                                loadMoreIfNeeded()
                            }
                        }
                }

                if isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, sideInset)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func resultRow(_ result: YouTubeResult) -> some View {
        switch result {
        case .video(let video):
            MacLCYouTubeVideoRow(video: video)
        case .channel(let channel):
            MacLCYouTubeChannelRow(channel: channel)
        case .playlist(let playlist):
            MacLCYouTubePlaylistRow(playlist: playlist)
        }
    }

    private func filterTitle(_ filter: YouTubeSearchFilter) -> String {
        switch filter {
        case .all: String(localized: "All")
        case .videos: String(localized: "Videos")
        case .channels: String(localized: "Channels")
        case .playlists: String(localized: "Playlists")
        }
    }

    private func loadMoreIfNeeded() {
        guard mayHaveMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        limit += 30
    }

    private func performSearch() async {
        let debounced = query != lastQuery
        if debounced {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
        }
        lastQuery = query

        let appending = limit > 30 && !results.isEmpty
        if !appending { isLoading = true }
        error = nil

        do {
            let page = try await store.search(query, filter: filter, limit: limit)
            guard !Task.isCancelled else { return }
            results = page.results
            mayHaveMore = page.mayHaveMore
            isLoading = false
            isLoadingMore = false
        } catch let err as YouTubeError {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                results = []
                error = err
            }
        } catch {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                results = []
                self.error = YouTubeError(kind: .network, title: "Can't Reach YouTube", detail: error.localizedDescription)
            }
        }
    }
}

#Preview("Home Feed") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCYouTubeFeedRootView(section: .youtubeHome)
            .navigationTitle("YouTube")
    }
    .maclcEnvironment(app)
}
