/*****************************************************************************
 * MacLCYouTubePages.swift: channel, playlist and video pages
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

// MARK: - Video Page

public struct MacLCYouTubeVideoView: View {
    @Environment(YouTubeStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var initialVideo: YouTubeVideo

    @State private var video: YouTubeVideo
    @State private var channelVideos: [YouTubeVideo] = []
    @State private var isLoadingDetails = false
    @State private var detailsError: YouTubeError?
    @State private var isDescriptionExpanded = false
    @State private var copiedLink = false
    @State private var reloadToken = 0

    public init(video: YouTubeVideo) {
        self.initialVideo = video
        self._video = State(initialValue: video)
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private struct LoadKey: Equatable {
        var videoID: String
        var reloadToken: Int
        var isSignedIn: Bool
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroThumbnail
                titleSection
                channelAndActionsSection
                descriptionCard
                chaptersSection
                tagsSection
                moreFromChannelSection
            }
            .padding(.horizontal, sideInset)
            .padding(.vertical, 16)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(video.title)
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MacLCYouTubeAccountButton()
            }
        }
        .task(id: LoadKey(videoID: initialVideo.id, reloadToken: reloadToken, isSignedIn: store.isSignedIn)) {
            await loadDetails()
        }
        .refreshable {
            reloadToken += 1
        }
    }

    // MARK: Sections

    private var heroThumbnail: some View {
        ZStack {
            MacLCYouTubeThumbnail(url: video.thumbnailURL, cornerRadius: 16)

            Button {
                store.play(video)
            } label: {
                Image(systemName: "play.fill")
                    .font(isCompact ? .title2.weight(.semibold) : .title.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: isCompact ? 56 : 68, height: isCompact ? 56 : 68)
                    .maclcGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .maclcHover()
            .accessibilityLabel("Play \(video.title)")
        }
        .overlay(alignment: .bottomTrailing) {
            MacLCYouTubeDurationBadge(video: video)
                .padding(10)
        }
    }

    private var titleSection: some View {
        Text(video.title)
            .font(isCompact ? .title3.bold() : .title.bold())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var channelAndActionsSection: some View {
        Group {
            if isCompact {
                VStack(alignment: .leading, spacing: 14) {
                    channelButton
                    actionButtons
                }
            } else {
                HStack(alignment: .center, spacing: 16) {
                    channelButton
                    Spacer(minLength: 12)
                    actionButtons
                }
            }
        }
    }

    @ViewBuilder
    private var channelButton: some View {
        if let channelName = video.channelName, !channelName.isEmpty {
            let label = HStack(spacing: 10) {
                MacLCYouTubeChannelAvatar(url: nil, name: channelName, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(channelName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if video.isChannelVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    let subs = MacLCYouTubeFormat.subscriberCount(video.channelFollowerCount)
                    if !subs.isEmpty {
                        Text(subs)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle())

            if let channelURL = video.channelURL {
                NavigationLink(value: MacLCYouTubeRoute.channel(channelURL, name: channelName)) {
                    label
                }
                .buttonStyle(.plain)
                .maclcHover()
                .accessibilityLabel("Open channel \(channelName)")
            } else {
                label
            }
        }
    }

    private var actionButtons: some View {
        ScrollView(.horizontal) {
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        store.play(video)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                    }
                    .maclcGlassButton(prominent: true)

                    Button {
                        copyVideoLink()
                    } label: {
                        Label(copiedLink ? "Copied" : "Copy Link",
                              systemImage: copiedLink ? "checkmark" : "link")
                    }
                    .maclcGlassButton()

                    ShareLink(item: video.watchURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .maclcGlassButton()

                    Button {
                        openURL(video.watchURL)
                    } label: {
                        Label("Open in Browser", systemImage: "safari")
                    }
                    .maclcGlassButton()
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            let stats = statsLine
            if !stats.isEmpty {
                Text(stats)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            if isLoadingDetails && video.descriptionText == nil {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.quaternary)
                        .frame(height: 12)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.quaternary)
                        .frame(width: 220, height: 12)
                }
                .accessibilityHidden(true)
            } else if let error = detailsError, video.descriptionText == nil {
                HStack(spacing: 10) {
                    Text(error.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { reloadToken += 1 }
                        .maclcGlassButton()
                }
            } else if let desc = video.descriptionText, !desc.isEmpty {
                Text(linkedDescription(desc))
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(isDescriptionExpanded ? nil : 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                Button(isDescriptionExpanded ? "Show Less" : "Show More") {
                    withAnimation(reduceMotion ? nil : .snappy) {
                        isDescriptionExpanded.toggle()
                    }
                }
                .buttonStyle(.borderless)
                .font(.subheadline.weight(.semibold))
                .maclcHitTarget()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    @ViewBuilder
    private var chaptersSection: some View {
        if !video.chapters.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Chapters")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: 0) {
                    ForEach(Array(video.chapters.enumerated()), id: \.offset) { idx, chapter in
                        Button {
                            store.play(video, startTime: chapter.start)
                        } label: {
                            HStack(spacing: 12) {
                                Text(MacLCYouTubeFormat.duration(chapter.start).isEmpty
                                     ? "0:00"
                                     : MacLCYouTubeFormat.duration(chapter.start))
                                    .font(.footnote.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.tint.opacity(0.14), in: Capsule())

                                Text(chapter.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 8)

                                Image(systemName: "play.circle")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .maclcHover()
                        .accessibilityLabel("\(chapter.title), at \(MacLCYouTubeFormat.duration(chapter.start))")

                        if idx < video.chapters.count - 1 {
                            Divider().padding(.leading, 14)
                        }
                    }
                }
                .background(.quaternary.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private var tagsSection: some View {
        if !video.tags.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tags")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(video.tags.prefix(15).enumerated()), id: \.offset) { _, tag in
                            Text(tag)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder
    private var moreFromChannelSection: some View {
        if !channelVideos.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("More from \(video.channelName ?? String(localized: "Channel"))")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(channelVideos) { related in
                        MacLCYouTubeVideoCard(video: related, showsChannel: false)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: Helpers

    private var statsLine: String {
        var parts: [String] = []
        let views = MacLCYouTubeFormat.viewCount(video.viewCount, isLive: video.isLive)
        if !views.isEmpty { parts.append(views) }
        let likes = MacLCYouTubeFormat.likeCount(video.likeCount)
        if !likes.isEmpty { parts.append(likes) }
        if let published = video.published {
            parts.append(published.formatted(date: .abbreviated, time: .omitted))
        }
        return parts.joined(separator: " · ")
    }

    private func linkedDescription(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        detector?.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, let url = match.url,
                  let stringRange = Range(match.range, in: text),
                  let lower = AttributedString.Index(stringRange.lowerBound, within: attributed),
                  let upper = AttributedString.Index(stringRange.upperBound, within: attributed) else { return }
            attributed[lower..<upper].link = url
            attributed[lower..<upper].foregroundColor = .accentColor
        }
        return attributed
    }

    private func copyVideoLink() {
        MacLCYouTubePasteboard.copy(video.watchURL.absoluteString)
        copiedLink = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copiedLink = false
        }
    }

    private func loadDetails() async {
        isLoadingDetails = true
        detailsError = nil
        do {
            let detailed = try await store.details(for: initialVideo)
            guard !Task.isCancelled else { return }
            video = detailed
            isLoadingDetails = false

            if let channelURL = detailed.channelURL {
                let page = try? await store.channel(channelURL, tab: .videos, limit: 12)
                guard !Task.isCancelled, let page else { return }
                channelVideos = page.videos.filter { $0.id != detailed.id }
            }
        } catch let error as YouTubeError {
            guard !Task.isCancelled else { return }
            isLoadingDetails = false
            detailsError = error
        } catch {
            guard !Task.isCancelled else { return }
            isLoadingDetails = false
            detailsError = YouTubeError(kind: .failed, title: String(localized: "Couldn't Load Details"), detail: error.localizedDescription)
        }
    }
}

// MARK: - Channel Page

public struct MacLCYouTubeChannelView: View {
    @Environment(YouTubeStore.self) private var store
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var url: URL
    var initialName: String?

    @State private var tab: YouTubeChannelTab = .videos
    @State private var channel: YouTubeChannel?
    @State private var videos: [YouTubeVideo] = []
    @State private var playlists: [YouTubePlaylist] = []
    @State private var mayHaveMore = false
    @State private var limit = 30
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var error: YouTubeError?
    @State private var reloadToken = 0
    @State private var showingFullDescription = false

    public init(url: URL, name: String? = nil) {
        self.url = url
        self.initialName = name
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private struct LoadKey: Equatable {
        var url: URL
        var tab: YouTubeChannelTab
        var limit: Int
        var reloadToken: Int
        var isSignedIn: Bool
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                bannerHeader
                channelHeader
                    .padding(.horizontal, sideInset)
                tabPicker
                    .padding(.horizontal, sideInset)
                tabContent
                    .padding(.horizontal, sideInset)
                    .maclcTabContent(id: tab)
            }
            .padding(.bottom, 28)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        #if !os(visionOS)
        .scrollEdgeEffectStyle(.soft, for: .top)
        #endif
        .navigationTitle(channel?.name ?? initialName ?? String(localized: "Channel"))
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MacLCYouTubeAccountButton()
            }
        }
        .task(id: LoadKey(url: url, tab: tab, limit: limit, reloadToken: reloadToken, isSignedIn: store.isSignedIn)) {
            await loadChannel()
        }
        .onChange(of: tab) {
            limit = 30
            videos = []
            playlists = []
            mayHaveMore = false
            error = nil
        }
        .refreshable {
            limit = 30
            reloadToken += 1
        }
        .sheet(isPresented: $showingFullDescription) {
            NavigationStack {
                ScrollView {
                    Text(channel?.descriptionText ?? "")
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(channel?.name ?? String(localized: "About"))
                #if !os(macOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingFullDescription = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private var bannerHeader: some View {
        if let bannerURL = channel?.bannerURL {
            Color.clear
                .frame(height: isCompact ? 110 : 180)
                .frame(maxWidth: .infinity)
                .overlay {
                    MacLCAsyncImage(url: bannerURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Rectangle().fill(.quaternary)
                        }
                    }
                }
                .clipped()
                .backgroundExtensionEffect()
                .accessibilityHidden(true)
        }
    }

    private var channelHeader: some View {
        HStack(alignment: .top, spacing: isCompact ? 14 : 20) {
            MacLCYouTubeChannelAvatar(
                url: channel?.avatarURL,
                name: channel?.name ?? initialName ?? "",
                size: isCompact ? 64 : 88
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(channel?.name ?? initialName ?? String(localized: "Channel"))
                        .font(isCompact ? .title2.bold() : .title.bold())
                        .lineLimit(2)
                    if channel?.isVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                let info = channelInfoLine
                if !info.isEmpty {
                    Text(info)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let desc = channel?.descriptionText, !desc.isEmpty {
                    HStack(alignment: .bottom, spacing: 6) {
                        Text(desc)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Button("More") {
                            showingFullDescription = true
                        }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, channel?.bannerURL == nil ? 12 : 0)
    }

    private var tabPicker: some View {
        MacLCGlassTabBar(
            items: [
                .init(value: YouTubeChannelTab.videos, title: String(localized: "Videos")),
                .init(value: YouTubeChannelTab.live, title: String(localized: "Live")),
                .init(value: YouTubeChannelTab.playlists, title: String(localized: "Playlists")),
            ],
            selection: $tab
        )
    }

    @ViewBuilder
    private var tabContent: some View {
        if let error, currentListIsEmpty {
            if error.kind == .signInRequired {
                MacLCYouTubeSignInPrompt(feedTitle: String(localized: "Channel"))
                    .frame(minHeight: 260)
            } else {
                ContentUnavailableView {
                    Label(error.title, systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.detail)
                } actions: {
                    Button("Try Again") { reloadToken += 1 }
                        .maclcGlassButton(prominent: true)
                }
                .frame(minHeight: 260)
            }
        } else if isLoading && currentListIsEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                      alignment: .leading, spacing: 24) {
                ForEach(0..<12, id: \.self) { _ in
                    MacLCYouTubeVideoCardPlaceholder()
                }
            }
        } else if tab == .playlists {
            if playlists.isEmpty {
                ContentUnavailableView(
                    "No Playlists",
                    systemImage: "list.bullet.rectangle",
                    description: Text("This channel hasn't posted any playlists.")
                )
                .frame(minHeight: 240)
            } else {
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
            }
        } else if videos.isEmpty {
            ContentUnavailableView(
                tab == .live ? "No Live Streams" : "No Videos",
                systemImage: "play.rectangle",
                description: Text(tab == .live
                                  ? "This channel has no recent live streams."
                                  : "This channel hasn't posted any videos yet.")
            )
            .frame(minHeight: 240)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                      alignment: .leading, spacing: 24) {
                ForEach(videos) { video in
                    MacLCYouTubeVideoCard(video: video, showsChannel: false)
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
    }

    private var currentListIsEmpty: Bool {
        tab == .playlists ? playlists.isEmpty : videos.isEmpty
    }

    private var channelInfoLine: String {
        var parts: [String] = []
        if let handle = channel?.handle, !handle.isEmpty { parts.append(handle) }
        if let subs = channel.map({ MacLCYouTubeFormat.subscriberCount($0.subscriberCount) }), !subs.isEmpty {
            parts.append(subs)
        }
        return parts.joined(separator: " · ")
    }

    private func loadMoreIfNeeded() {
        guard mayHaveMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        limit += 30
    }

    private func loadChannel() async {
        let appending = limit > 30 && !currentListIsEmpty
        if !appending { isLoading = true }
        error = nil
        do {
            let page = try await store.channel(url, tab: tab, limit: limit)
            guard !Task.isCancelled else { return }
            if let fetchedChannel = page.channel {
                channel = fetchedChannel
            }
            mayHaveMore = page.mayHaveMore
            if tab == .playlists {
                playlists = page.results.compactMap {
                    if case .playlist(let p) = $0 { p } else { nil }
                }
            } else {
                videos = page.videos
            }
            isLoading = false
            isLoadingMore = false
        } catch let err as YouTubeError {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending { error = err }
        } catch {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                self.error = YouTubeError(kind: .network, title: "Can't Reach YouTube", detail: error.localizedDescription)
            }
        }
    }
}

// MARK: - Playlist Page

public struct MacLCYouTubePlaylistView: View {
    @Environment(YouTubeStore.self) private var store
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var initialPlaylist: YouTubePlaylist

    @State private var playlist: YouTubePlaylist
    @State private var videos: [YouTubeVideo] = []
    @State private var mayHaveMore = false
    @State private var limit = 100
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var error: YouTubeError?
    @State private var reloadToken = 0

    public init(playlist: YouTubePlaylist) {
        self.initialPlaylist = playlist
        self._playlist = State(initialValue: playlist)
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    private struct LoadKey: Equatable {
        var url: URL
        var limit: Int
        var reloadToken: Int
        var isSignedIn: Bool
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                videosSection
            }
            .padding(.horizontal, sideInset)
            .padding(.vertical, 16)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(playlist.title)
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MacLCYouTubeAccountButton()
            }
        }
        .task(id: LoadKey(url: initialPlaylist.url, limit: limit, reloadToken: reloadToken, isSignedIn: store.isSignedIn)) {
            await loadPlaylist()
        }
        .refreshable {
            limit = 100
            reloadToken += 1
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        if isCompact {
            VStack(alignment: .leading, spacing: 14) {
                MacLCYouTubeThumbnail(url: playlist.thumbnailURL ?? videos.first?.thumbnailURL, symbol: "list.and.film")
                headerMetadata
                headerButtons
            }
        } else {
            HStack(alignment: .top, spacing: 24) {
                MacLCYouTubeThumbnail(url: playlist.thumbnailURL ?? videos.first?.thumbnailURL, symbol: "list.and.film")
                    .frame(width: 340)

                VStack(alignment: .leading, spacing: 10) {
                    headerMetadata
                    Spacer(minLength: 8)
                    headerButtons
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var headerMetadata: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(playlist.title)
                .font(isCompact ? .title2.bold() : .title.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let channel = playlist.channelName, !channel.isEmpty {
                Text(channel)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }

            let count = videos.isEmpty ? playlist.videoCount : videos.count
            if count >= 0 {
                Text(count == 1 ? "1 video" : "\(count) videos")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var headerButtons: some View {
        MacLCGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    store.play(videos, startingAt: 0)
                } label: {
                    Label("Play All", systemImage: "play.fill")
                }
                .maclcGlassButton(prominent: true)
                .disabled(videos.isEmpty)

                Button {
                    store.play(videos.shuffled(), startingAt: 0)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .maclcGlassButton()
                .disabled(videos.isEmpty)
            }
        }
    }

    @ViewBuilder
    private var videosSection: some View {
        if let error, videos.isEmpty {
            if error.kind == .signInRequired {
                MacLCYouTubeSignInPrompt(feedTitle: String(localized: "Playlist"))
                    .frame(minHeight: 240)
            } else {
                ContentUnavailableView {
                    Label(error.title, systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.detail)
                } actions: {
                    Button("Try Again") { reloadToken += 1 }
                        .maclcGlassButton(prominent: true)
                }
                .frame(minHeight: 240)
            }
        } else if isLoading && videos.isEmpty {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(0..<8, id: \.self) { _ in
                    MacLCYouTubeRowPlaceholder(thumbWidth: isCompact ? 132 : 200)
                }
            }
        } else if videos.isEmpty {
            ContentUnavailableView(
                "No Videos Yet",
                systemImage: "list.bullet.rectangle",
                description: Text("This playlist doesn't contain any playable videos.")
            )
            .frame(minHeight: 240)
        } else {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    MacLCYouTubeVideoRow(video: video, index: index, showsChannel: true) {
                        store.play(videos, startingAt: index)
                    }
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
    }

    private func loadMoreIfNeeded() {
        guard mayHaveMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        limit += 100
    }

    private func loadPlaylist() async {
        let appending = limit > 100 && !videos.isEmpty
        if !appending { isLoading = true }
        error = nil
        do {
            let page = try await store.playlist(initialPlaylist.url, limit: limit)
            guard !Task.isCancelled else { return }
            if let fetched = page.playlist {
                playlist = fetched
            }
            videos = page.videos
            mayHaveMore = page.mayHaveMore
            isLoading = false
            isLoadingMore = false
        } catch let err as YouTubeError {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending { error = err }
        } catch {
            guard !Task.isCancelled else { return }
            isLoading = false
            isLoadingMore = false
            if !appending {
                self.error = YouTubeError(kind: .network, title: "Can't Reach YouTube", detail: error.localizedDescription)
            }
        }
    }
}

#Preview("Video Page") {
    let app = MacLCDemoBackend.makeApp()
    let sampleVideo = YouTubeVideo(
        id: "dQw4w9WgXcQ",
        title: "Building Native Media Interfaces with Liquid Glass",
        channelName: "Hazen Studio",
        channelURL: URL(string: "https://www.youtube.com/@HazenStudio"),
        isChannelVerified: true,
        duration: 754,
        viewCount: 1_240_000,
        published: .now.addingTimeInterval(-3 * 86_400),
        descriptionText: "Learn more at https://example.com/docs and check the chapters below.",
        likeCount: 45_200,
        channelFollowerCount: 577_000,
        chapters: [
            YouTubeChapter(title: "Introduction", start: 0, end: 120),
            YouTubeChapter(title: "Liquid Glass Controls", start: 120, end: 420),
        ],
        tags: ["SwiftUI", "macOS", "Design"]
    )
    NavigationStack {
        MacLCYouTubeVideoView(video: sampleVideo)
    }
    .maclcEnvironment(app)
}
