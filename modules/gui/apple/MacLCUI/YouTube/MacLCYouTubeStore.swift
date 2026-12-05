/*****************************************************************************
 * MacLCYouTubeStore.swift: YouTube browsing, account and playback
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

/* YouTube: Home (topics signed out, recommendations signed in), the
 * account's feeds (Subscriptions, History, Watch Later, Liked, Playlists),
 * search, channel, playlist and video pages, Google sign-in. Two backends:
 * the Mac plugin wraps MacLCYouTubeService and MacLCYouTubeAccount (yt-dlp,
 * no API key); other platforms use MacLCPortableYouTubeBackend (YouTube's
 * own web endpoints over URLSession, sign-in in a web view). */

import Foundation
import Observation

public struct YouTubeChapter: Hashable, Sendable {
    public var title: String
    public var start: Double
    public var end: Double
    public init(title: String, start: Double, end: Double) { self.title = title; self.start = start; self.end = end }
}

public struct YouTubeVideo: Identifiable, Hashable, Sendable {
    /// The 11-character video id.
    public var id: String
    public var title: String
    public var channelName: String?
    public var channelID: String?
    public var channelURL: URL?
    public var isChannelVerified: Bool
    public var thumbnailURL: URL?
    /// Seconds; 0 when unknown or live.
    public var duration: Double
    /// -1 when unknown.
    public var viewCount: Int64
    public var published: Date?
    public var isLive: Bool
    public var isUpcoming: Bool
    public var isShort: Bool
    // Filled by details(for:):
    public var descriptionText: String?
    public var likeCount: Int64
    public var channelFollowerCount: Int64
    public var chapters: [YouTubeChapter]
    public var tags: [String]
    public var category: String?

    public init(id: String, title: String, channelName: String? = nil, channelID: String? = nil,
                channelURL: URL? = nil, isChannelVerified: Bool = false, thumbnailURL: URL? = nil,
                duration: Double = 0, viewCount: Int64 = -1, published: Date? = nil, isLive: Bool = false,
                isUpcoming: Bool = false, isShort: Bool = false, descriptionText: String? = nil,
                likeCount: Int64 = -1, channelFollowerCount: Int64 = -1, chapters: [YouTubeChapter] = [],
                tags: [String] = [], category: String? = nil) {
        self.id = id; self.title = title; self.channelName = channelName; self.channelID = channelID
        self.channelURL = channelURL; self.isChannelVerified = isChannelVerified
        self.thumbnailURL = thumbnailURL ?? URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
        self.duration = duration; self.viewCount = viewCount; self.published = published
        self.isLive = isLive; self.isUpcoming = isUpcoming; self.isShort = isShort
        self.descriptionText = descriptionText; self.likeCount = likeCount
        self.channelFollowerCount = channelFollowerCount; self.chapters = chapters; self.tags = tags
        self.category = category
    }

    public var watchURL: URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
}

public struct YouTubeChannel: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// "@handle".
    public var handle: String?
    public var url: URL
    public var avatarURL: URL?
    public var bannerURL: URL?
    public var subscriberCount: Int64
    public var descriptionText: String?
    public var isVerified: Bool
    public init(id: String, name: String, handle: String? = nil, url: URL, avatarURL: URL? = nil,
                bannerURL: URL? = nil, subscriberCount: Int64 = -1, descriptionText: String? = nil,
                isVerified: Bool = false) {
        self.id = id; self.name = name; self.handle = handle; self.url = url; self.avatarURL = avatarURL
        self.bannerURL = bannerURL; self.subscriberCount = subscriberCount
        self.descriptionText = descriptionText; self.isVerified = isVerified
    }
}

public struct YouTubePlaylist: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var channelName: String?
    /// -1 when unknown.
    public var videoCount: Int
    public var thumbnailURL: URL?
    public var url: URL
    public init(id: String, title: String, channelName: String? = nil, videoCount: Int = -1,
                thumbnailURL: URL? = nil, url: URL? = nil) {
        self.id = id; self.title = title; self.channelName = channelName; self.videoCount = videoCount
        self.thumbnailURL = thumbnailURL
        self.url = url ?? URL(string: "https://www.youtube.com/playlist?list=\(id)")!
    }
}

public enum YouTubeResult: Identifiable, Hashable, Sendable {
    case video(YouTubeVideo), channel(YouTubeChannel), playlist(YouTubePlaylist)
    public var id: String {
        switch self {
        case .video(let v): "v:\(v.id)"
        case .channel(let c): "c:\(c.id)"
        case .playlist(let p): "p:\(p.id)"
        }
    }
    public var video: YouTubeVideo? { if case .video(let v) = self { v } else { nil } }
}

public struct YouTubePage: Hashable, Sendable {
    public var title: String
    /// Set for a channel page.
    public var channel: YouTubeChannel?
    /// Set for a playlist page.
    public var playlist: YouTubePlaylist?
    public var results: [YouTubeResult]
    /// Asking again with a higher limit may return more.
    public var mayHaveMore: Bool
    public init(title: String = "", channel: YouTubeChannel? = nil, playlist: YouTubePlaylist? = nil,
                results: [YouTubeResult] = [], mayHaveMore: Bool = false) {
        self.title = title; self.channel = channel; self.playlist = playlist; self.results = results
        self.mayHaveMore = mayHaveMore
    }
    public var videos: [YouTubeVideo] { results.compactMap(\.video) }
}

public enum YouTubeFeed: String, CaseIterable, Sendable {
    case recommended, subscriptions, history, watchLater, liked, playlists
}
public enum YouTubeSearchFilter: String, CaseIterable, Sendable { case all, videos, channels, playlists }
public enum YouTubeChannelTab: String, CaseIterable, Sendable { case videos, live, playlists }

/// A Home topic chip ("Music", "Gaming"); id "" is "All".
public struct YouTubeCategory: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

public struct YouTubeError: LocalizedError, Hashable, Sendable {
    public enum Kind: Sendable { case signInRequired, network, extractorMissing, failed }
    public var kind: Kind
    public var title: String
    public var detail: String
    public init(kind: Kind = .failed, title: String, detail: String) {
        self.kind = kind; self.title = title; self.detail = detail
    }
    public var errorDescription: String? { title }
    public var recoverySuggestion: String? { detail }
}

public protocol YouTubeBackend: AnyObject {
    /// Writes the account state now and when it changes.
    func attach(_ store: YouTubeStore)
    /// Home topic chips, "All" first.
    var categories: [YouTubeCategory] { get }
    func home(category: YouTubeCategory?, limit: Int) async throws -> YouTubePage
    /// Throws a .signInRequired error when signed out.
    func feed(_ feed: YouTubeFeed, limit: Int) async throws -> YouTubePage
    func search(_ query: String, filter: YouTubeSearchFilter, limit: Int) async throws -> YouTubePage
    func channel(_ url: URL, tab: YouTubeChannelTab, limit: Int) async throws -> YouTubePage
    func playlist(_ url: URL, limit: Int) async throws -> YouTubePage
    /// The video with its description, likes, chapters.
    func details(for video: YouTubeVideo) async throws -> YouTubeVideo
    func play(_ video: YouTubeVideo, startTime: Double)
    func play(_ videos: [YouTubeVideo], startingAt index: Int)
    /// Starts Google sign-in (a web sheet on every platform).
    func signIn()
    /// Mac only: use a browser's YouTube session (names from availableBrowsers).
    func useBrowserSession(_ browserName: String)
    func signOut()
}

@Observable
public final class YouTubeStore {
    public var isSignedIn = false
    public var avatarURL: URL?
    /// "Signed in with Safari" style words, nil when signed out.
    public var accountDescription: String?
    /// Mac: browsers whose session can be used ("safari", "chrome"...), with display names.
    public var availableBrowsers: [(id: String, name: String)] = []
    /// The extractor is missing or broken (Mac: yt-dlp): why, and what to do.
    public var unavailableReason: YouTubeError?
    /// A video to open (a youtube.com link handed to MacLC).
    public var pendingVideo: YouTubeVideo?

    @ObservationIgnored public let backend: any YouTubeBackend

    public init(backend: any YouTubeBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public var categories: [YouTubeCategory] { backend.categories }
    public func home(category: YouTubeCategory?, limit: Int = 30) async throws -> YouTubePage {
        try await backend.home(category: category, limit: limit)
    }
    public func feed(_ feed: YouTubeFeed, limit: Int = 30) async throws -> YouTubePage {
        try await backend.feed(feed, limit: limit)
    }
    public func search(_ query: String, filter: YouTubeSearchFilter = .all, limit: Int = 30) async throws -> YouTubePage {
        try await backend.search(query, filter: filter, limit: limit)
    }
    public func channel(_ url: URL, tab: YouTubeChannelTab = .videos, limit: Int = 30) async throws -> YouTubePage {
        try await backend.channel(url, tab: tab, limit: limit)
    }
    public func playlist(_ url: URL, limit: Int = 100) async throws -> YouTubePage {
        try await backend.playlist(url, limit: limit)
    }
    public func details(for video: YouTubeVideo) async throws -> YouTubeVideo { try await backend.details(for: video) }
    public func play(_ video: YouTubeVideo, startTime: Double = 0) { backend.play(video, startTime: startTime) }
    public func play(_ videos: [YouTubeVideo], startingAt index: Int = 0) { backend.play(videos, startingAt: index) }
    public func signIn() { backend.signIn() }
    public func useBrowserSession(_ browserName: String) { backend.useBrowserSession(browserName) }
    public func signOut() { backend.signOut() }
}
