/*****************************************************************************
 * MacLCDemoYouTubeBackend.swift: engine-free YouTube backend for previews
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

public final class MacLCDemoYouTubeBackend: YouTubeBackend, MacLCAppModelClient {
    private weak var app: MacLCAppModel?
    private weak var store: YouTubeStore?
    public private(set) var signedIn: Bool

    public init(signedIn: Bool = false) {
        self.signedIn = signedIn
    }

    public func connect(_ app: MacLCAppModel) {
        self.app = app
    }

    public func attach(_ store: YouTubeStore) {
        self.store = store
        syncStore()
    }

    public var categories: [YouTubeCategory] {
        [
            YouTubeCategory(id: "", title: "All"),
            YouTubeCategory(id: "music", title: "Music"),
            YouTubeCategory(id: "gaming", title: "Gaming"),
            YouTubeCategory(id: "news", title: "News"),
            YouTubeCategory(id: "sports", title: "Sports"),
            YouTubeCategory(id: "movies", title: "Movies & Trailers"),
            YouTubeCategory(id: "learning", title: "Learning"),
            YouTubeCategory(id: "technology", title: "Technology"),
            YouTubeCategory(id: "cooking", title: "Cooking"),
            YouTubeCategory(id: "travel", title: "Travel"),
            YouTubeCategory(id: "podcasts", title: "Podcasts"),
            YouTubeCategory(id: "live", title: "Live"),
        ]
    }

    public func home(category: YouTubeCategory?, limit: Int) async throws -> YouTubePage {
        let id = category?.id ?? ""
        if id.isEmpty || id == "all" {
            let items = Self.sampleVideos.prefix(limit).map(YouTubeResult.video)
            return YouTubePage(title: signedIn ? "For You" : "Home", results: items, mayHaveMore: false)
        }
        let filtered: [YouTubeVideo] = switch id {
        case "live":
            Self.sampleVideos.filter(\.isLive)
        default:
            Self.sampleVideos.filter { $0.category?.lowercased().contains(id) == true || id == "movies" && $0.category == "Movies & Trailers" }
        }
        let chosen = filtered.isEmpty ? Array(Self.sampleVideos.prefix(4)) : filtered
        return YouTubePage(
            title: category?.title ?? "Home",
            results: Array(chosen.prefix(limit)).map(YouTubeResult.video),
            mayHaveMore: false
        )
    }

    public func feed(_ feed: YouTubeFeed, limit: Int) async throws -> YouTubePage {
        guard signedIn else {
            throw YouTubeError(
                kind: .signInRequired,
                title: "Sign in to see this",
                detail: "Sign in with your Google account to see your personal YouTube feeds."
            )
        }
        switch feed {
        case .playlists:
            return YouTubePage(
                title: "Playlists",
                results: Array(Self.samplePlaylists.prefix(limit)).map(YouTubeResult.playlist),
                mayHaveMore: false
            )
        case .recommended:
            return YouTubePage(
                title: "Home",
                results: Array(Self.sampleVideos.prefix(limit)).map(YouTubeResult.video),
                mayHaveMore: false
            )
        case .subscriptions:
            return YouTubePage(
                title: "Subscriptions",
                results: Array(Self.sampleVideos.reversed().prefix(limit)).map(YouTubeResult.video),
                mayHaveMore: false
            )
        case .history:
            return YouTubePage(
                title: "History",
                results: Array(Self.sampleVideos.prefix(4)).map(YouTubeResult.video),
                mayHaveMore: false
            )
        case .watchLater:
            return YouTubePage(
                title: "Watch Later",
                results: Array(Self.sampleVideos.dropFirst(2).prefix(3)).map(YouTubeResult.video),
                mayHaveMore: false
            )
        case .liked:
            return YouTubePage(
                title: "Liked Videos",
                results: Array(Self.sampleVideos.prefix(3)).map(YouTubeResult.video),
                mayHaveMore: false
            )
        }
    }

    public func search(_ query: String, filter: YouTubeSearchFilter, limit: Int) async throws -> YouTubePage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return YouTubePage(title: "Search") }

        let matchingVideos = Self.sampleVideos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.channelName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }.map(YouTubeResult.video)

        let matchingChannels = Self.sampleChannels.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || ($0.handle?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }.map(YouTubeResult.channel)

        let matchingPlaylists = Self.samplePlaylists.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.channelName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }.map(YouTubeResult.playlist)

        let combined: [YouTubeResult] = switch filter {
        case .all: matchingChannels + matchingPlaylists + matchingVideos
        case .videos: matchingVideos
        case .channels: matchingChannels
        case .playlists: matchingPlaylists
        }
        return YouTubePage(title: trimmed, results: Array(combined.prefix(limit)), mayHaveMore: false)
    }

    public func channel(_ url: URL, tab: YouTubeChannelTab, limit: Int) async throws -> YouTubePage {
        let channel = Self.sampleChannels.first {
            url.absoluteString.contains($0.id) || ($0.handle.map { url.absoluteString.contains($0) } ?? false)
        } ?? Self.sampleChannels[0]

        let results: [YouTubeResult] = switch tab {
        case .videos:
            Self.sampleVideos.filter { $0.channelID == channel.id && !$0.isLive }.prefix(limit).map(YouTubeResult.video)
        case .live:
            Self.sampleVideos.filter { $0.channelID == channel.id && $0.isLive }.prefix(limit).map(YouTubeResult.video)
        case .playlists:
            Self.samplePlaylists.filter { $0.channelName == channel.name }.prefix(limit).map(YouTubeResult.playlist)
        }
        return YouTubePage(title: channel.name, channel: channel, results: results, mayHaveMore: false)
    }

    public func playlist(_ url: URL, limit: Int) async throws -> YouTubePage {
        let playlist = Self.samplePlaylists.first { url.absoluteString.contains($0.id) } ?? Self.samplePlaylists[0]
        return YouTubePage(
            title: playlist.title,
            playlist: playlist,
            results: Array(Self.sampleVideos.prefix(limit)).map(YouTubeResult.video),
            mayHaveMore: false
        )
    }

    public func details(for video: YouTubeVideo) async throws -> YouTubeVideo {
        if let match = Self.sampleVideos.first(where: { $0.id == video.id }) {
            return match
        }
        var copy = video
        copy.descriptionText = copy.descriptionText ?? "Sample video details."
        copy.likeCount = copy.likeCount >= 0 ? copy.likeCount : 1_240
        copy.channelFollowerCount = copy.channelFollowerCount >= 0 ? copy.channelFollowerCount : 420_000
        return copy
    }

    public func play(_ video: YouTubeVideo, startTime: Double) {
        let item = mediaItem(for: video)
        app?.play([item], startAt: 0)
        if startTime >= 1, let app, let duration = item.duration, duration.seconds > 0 {
            app.player.seek(to: min(max(startTime / duration.seconds, 0), 1))
        }
    }

    public func play(_ videos: [YouTubeVideo], startingAt index: Int) {
        guard videos.indices.contains(index) else { return }
        app?.play(videos.map(mediaItem(for:)), startAt: index)
    }

    public func signIn() {
        signedIn = true
        syncStore()
    }

    public func useBrowserSession(_ browserName: String) {
        signIn()
    }

    public func signOut() {
        signedIn = false
        syncStore()
    }

    private func syncStore() {
        guard let store else { return }
        store.isSignedIn = signedIn
        store.accountDescription = signedIn ? "Signed in to YouTube" : nil
        store.avatarURL = signedIn ? URL(string: "https://yt3.googleusercontent.com/ytc/demo-avatar=s88") : nil
        store.availableBrowsers = []
        store.unavailableReason = nil
    }

    private func mediaItem(for video: YouTubeVideo) -> MediaItem {
        MediaItem(
            id: "youtube:\(video.id)",
            title: video.title,
            subtitle: video.channelName,
            url: URL(string: "https://example.com/streams/\(video.id).m3u8"),
            kind: .video,
            duration: video.duration > 0 ? .seconds(video.duration) : nil,
            artworkURL: video.thumbnailURL
        )
    }

    // MARK: - Sample Data

    public static let sampleChannels: [YouTubeChannel] = [
        YouTubeChannel(
            id: "UCSMOQeBJ2RAnuFungnQOxLg",
            name: "Blender Studio",
            handle: "@BlenderStudio",
            url: URL(string: "https://www.youtube.com/channel/UCSMOQeBJ2RAnuFungnQOxLg")!,
            subscriberCount: 580_000,
            descriptionText: "Open movies, training and tools from the Blender creative team.",
            isVerified: true
        ),
        YouTubeChannel(
            id: "UCSwiftExplorers00000001",
            name: "Swift Explorers",
            handle: "@SwiftExplorers",
            url: URL(string: "https://www.youtube.com/channel/UCSwiftExplorers00000001")!,
            subscriberCount: 215_000,
            descriptionText: "Modern Apple platform engineering, Metal shaders and SwiftUI craft.",
            isVerified: true
        ),
        YouTubeChannel(
            id: "UCWorldKitchen0000000002",
            name: "World Kitchen",
            handle: "@WorldKitchen",
            url: URL(string: "https://www.youtube.com/channel/UCWorldKitchen0000000002")!,
            subscriberCount: 1_420_000,
            descriptionText: "Seasonal recipes and kitchen craft from home cooks everywhere.",
            isVerified: false
        ),
    ]

    public static let samplePlaylists: [YouTubePlaylist] = [
        YouTubePlaylist(
            id: "PL6B3937A5D230E335",
            title: "Blender Open Movies",
            channelName: "Blender Studio",
            videoCount: 12
        ),
        YouTubePlaylist(
            id: "PLSwiftConcurrency001",
            title: "Swift 6 Concurrency Series",
            channelName: "Swift Explorers",
            videoCount: 8
        ),
    ]

    public static let sampleVideos: [YouTubeVideo] = {
        let now = Date()
        return [
            YouTubeVideo(
                id: "aqz-KE-bpKQ",
                title: "Big Buck Bunny 60fps 4K - Blender Open Movie",
                channelName: "Blender Studio",
                channelID: sampleChannels[0].id,
                channelURL: sampleChannels[0].url,
                isChannelVerified: true,
                duration: 635,
                viewCount: 18_400_000,
                published: now.addingTimeInterval(-3 * 86_400),
                descriptionText: "Big Buck Bunny is an open animated short produced by the Blender Institute.",
                likeCount: 412_000,
                channelFollowerCount: 580_000,
                chapters: [
                    YouTubeChapter(title: "Morning in the Meadow", start: 0, end: 180),
                    YouTubeChapter(title: "The Three Rodents", start: 180, end: 420),
                    YouTubeChapter(title: "Payback", start: 420, end: 635),
                ],
                tags: ["animation", "4k", "open movie"],
                category: "Movies & Trailers"
            ),
            YouTubeVideo(
                id: "YE7VzlLtp-4",
                title: "Sintel - Blender Open Movie",
                channelName: "Blender Studio",
                channelID: sampleChannels[0].id,
                channelURL: sampleChannels[0].url,
                isChannelVerified: true,
                duration: 888,
                viewCount: 9_200_000,
                published: now.addingTimeInterval(-14 * 86_400),
                descriptionText: "A lonely wanderer searches for a baby dragon she befriended.",
                likeCount: 250_000,
                channelFollowerCount: 580_000,
                category: "Movies & Trailers"
            ),
            YouTubeVideo(
                id: "dQw4w9WgXcQ",
                title: "Acoustic Sessions: Late Night Piano",
                channelName: "Ambient Soundscapes",
                channelID: "UCAmbient00000000000003",
                isChannelVerified: false,
                duration: 2_415,
                viewCount: 1_240_000,
                published: now.addingTimeInterval(-2 * 86_400),
                likeCount: 54_000,
                category: "Music"
            ),
            YouTubeVideo(
                id: "M7lc1UVf-VE",
                title: "Building Fluid Interfaces with SwiftUI",
                channelName: "Swift Explorers",
                channelID: sampleChannels[1].id,
                channelURL: sampleChannels[1].url,
                isChannelVerified: true,
                duration: 1_120,
                viewCount: 342_000,
                published: now.addingTimeInterval(-5 * 3_600),
                descriptionText: "Walkthrough of spring physics, matched geometry and glass surfaces.",
                likeCount: 19_800,
                channelFollowerCount: 215_000,
                chapters: [
                    YouTubeChapter(title: "Introduction", start: 0, end: 240),
                    YouTubeChapter(title: "Scroll Edge Effects", start: 240, end: 720),
                    YouTubeChapter(title: "Testing Across Platforms", start: 720, end: 1_120),
                ],
                category: "Technology"
            ),
            YouTubeVideo(
                id: "jNQXAC9IVRw",
                title: "24/7 Studio Render Farm Live Cam",
                channelName: "Blender Studio",
                channelID: sampleChannels[0].id,
                channelURL: sampleChannels[0].url,
                isChannelVerified: true,
                duration: 0,
                viewCount: 3_400,
                isLive: true,
                category: "Live"
            ),
            YouTubeVideo(
                id: "9bZkp7q19f0",
                title: "30-Second Sourdough Scoring Trick",
                channelName: "World Kitchen",
                channelID: sampleChannels[2].id,
                channelURL: sampleChannels[2].url,
                duration: 38,
                viewCount: 890_000,
                published: now.addingTimeInterval(-86_400),
                isShort: true,
                category: "Cooking"
            ),
            YouTubeVideo(
                id: "kJQP7kiw5Fk",
                title: "Hand-Pulled Noodles From Scratch",
                channelName: "World Kitchen",
                channelID: sampleChannels[2].id,
                channelURL: sampleChannels[2].url,
                duration: 754,
                viewCount: 2_100_000,
                published: now.addingTimeInterval(-21 * 86_400),
                likeCount: 87_000,
                channelFollowerCount: 1_420_000,
                category: "Cooking"
            ),
            YouTubeVideo(
                id: "L_jWHffIx5E",
                title: "Alpine Rail Journeys: Autumn Edition",
                channelName: "Swift Explorers",
                channelID: sampleChannels[1].id,
                channelURL: sampleChannels[1].url,
                isChannelVerified: true,
                duration: 1_845,
                viewCount: 640_000,
                published: now.addingTimeInterval(-60 * 86_400),
                isUpcoming: false,
                category: "Travel"
            ),
        ]
    }()
}
