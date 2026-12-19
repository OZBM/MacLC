/*****************************************************************************
 * MacLCPluginYouTubeBackend.swift: the Mac YouTube client for MacLCUI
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

/* YouTubeBackend over the plugin's Objective-C MacLCYouTubeService and
 * MacLCYouTubeAccount (yt-dlp based, no API key). Hands every fetched
 * MacLCYouTubeVideo out as a YouTubeVideo while keeping the native object by
 * id so playback and video details always get the original instance back. */

import AppKit
import Foundation

final class MacLCPluginYouTubeBackend: YouTubeBackend {
    private let service: MacLCYouTubeService
    private let account: MacLCYouTubeAccount
    private weak var store: YouTubeStore?
    private nonisolated(unsafe) var accountObserver: (any NSObjectProtocol)?
    private var videosByID: [String: MacLCYouTubeVideo] = [:]

    init(service: MacLCYouTubeService = .shared, account: MacLCYouTubeAccount = .shared) {
        self.service = service
        self.account = account
    }

    deinit {
        if let accountObserver {
            NotificationCenter.default.removeObserver(accountObserver)
        }
    }

    // MARK: Account Sync

    private func syncAccount() {
        guard let store else { return }

        let signedIn = account.isSignedIn
        if store.isSignedIn != signedIn {
            store.isSignedIn = signedIn
        }

        let avatarURL = account.avatarURL
        if store.avatarURL != avatarURL {
            store.avatarURL = avatarURL
        }

        let description: String?
        switch account.method {
        case .macLC:
            description = "Signed in with MacLC"
        case .browser:
            if let name = account.browserDisplayName, !name.isEmpty {
                description = "Using your \(name) session"
            } else {
                description = "Using your browser session"
            }
        case .none:
            description = nil
        @unknown default:
            description = nil
        }
        if store.accountDescription != description {
            store.accountDescription = description
        }

        let browsers = MacLCYouTubeAccount.availableBrowsers().map { id in
            (id: id, name: MacLCYouTubeAccount.displayName(forBrowser: id))
        }
        let browsersChanged = !store.availableBrowsers.elementsEqual(browsers) { lhs, rhs in
            lhs.id == rhs.id && lhs.name == rhs.name
        }
        if browsersChanged {
            store.availableBrowsers = browsers
        }

        let unavailable: YouTubeError? = service.isExtractorAvailable ? nil : Self.extractorMissingError
        if store.unavailableReason != unavailable {
            store.unavailableReason = unavailable
        }
    }

    private func updateExtractorAvailability(after error: YouTubeError?) {
        guard let store else { return }
        let unavailable: YouTubeError?
        if let error, error.kind == .extractorMissing {
            unavailable = error
        } else if error == nil {
            unavailable = nil
        } else {
            unavailable = service.isExtractorAvailable ? nil : Self.extractorMissingError
        }
        if store.unavailableReason != unavailable {
            store.unavailableReason = unavailable
        }
    }

    // MARK: YouTubeBackend

    func attach(_ store: YouTubeStore) {
        self.store = store
        if let accountObserver {
            NotificationCenter.default.removeObserver(accountObserver)
        }
        accountObserver = NotificationCenter.default.addObserver(
            forName: .MacLCYouTubeAccountDidChange,
            object: account,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.service.invalidateCache()
                self.syncAccount()
            }
        }
        syncAccount()
    }

    var categories: [YouTubeCategory] {
        var mapped = MacLCYouTubeCategory.homeCategories.map { category in
            let id = category.identifier.caseInsensitiveCompare("all") == .orderedSame ? "" : category.identifier
            return YouTubeCategory(id: id, title: category.title)
        }
        if !mapped.contains(where: { $0.id.isEmpty }) {
            mapped.insert(YouTubeCategory(id: "", title: String(localized: "All")), at: 0)
        }
        return mapped
    }

    func home(category: YouTubeCategory?, limit: Int) async throws -> YouTubePage {
        let objcCategory: MacLCYouTubeCategory?
        if let category, !category.id.isEmpty, category.id.caseInsensitiveCompare("all") != .orderedSame {
            guard let match = MacLCYouTubeCategory.homeCategories.first(where: { $0.identifier == category.id }) else {
                throw YouTubeError(kind: .failed, title: String(localized: "Couldn't load YouTube"), detail: String(localized: "Unknown topic."))
            }
            objcCategory = match
        } else {
            objcCategory = nil
        }

        let requestedLimit = UInt(max(0, limit))
        return try await performPageRequest { completion in
            service.home(for: objcCategory, limit: requestedLimit, completion: completion)
        }
    }

    func feed(_ feed: YouTubeFeed, limit: Int) async throws -> YouTubePage {
        let objcFeed = Self.objcFeed(feed)
        let requestedLimit = UInt(max(0, limit))
        return try await performPageRequest { completion in
            service.feed(objcFeed, limit: requestedLimit, completion: completion)
        }
    }

    func search(_ query: String, filter: YouTubeSearchFilter, limit: Int) async throws -> YouTubePage {
        let objcFilter = Self.objcSearchFilter(filter)
        let requestedLimit = UInt(max(0, limit))
        return try await performPageRequest { completion in
            service.search(query, filter: objcFilter, limit: requestedLimit, completion: completion)
        }
    }

    func channel(_ url: URL, tab: YouTubeChannelTab, limit: Int) async throws -> YouTubePage {
        let objcTab = Self.objcChannelTab(tab)
        let requestedLimit = UInt(max(0, limit))
        return try await performPageRequest { completion in
            service.channel(url, tab: objcTab, limit: requestedLimit, completion: completion)
        }
    }

    func playlist(_ url: URL, limit: Int) async throws -> YouTubePage {
        let requestedLimit = UInt(max(0, limit))
        return try await performPageRequest { completion in
            service.playlist(url, limit: requestedLimit, completion: completion)
        }
    }

    func details(for video: YouTubeVideo) async throws -> YouTubeVideo {
        guard let native = videosByID[video.id] else {
            throw YouTubeError(
                kind: .failed,
                title: String(localized: "Couldn't load video details"),
                detail: String(localized: "Reload the page and try again.")
            )
        }

        let pending = PendingYouTubeRequest<YouTubeVideo>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    service.details(for: native) { [weak self] detailed, error in
                        MainActor.assumeIsolated {
                            guard let self else {
                                pending.finish(.failure(CancellationError()))
                                return
                            }
                            if let detailed {
                                self.updateExtractorAvailability(after: nil)
                                pending.finish(.success(self.mapVideo(detailed)))
                            } else {
                                let mapped = self.youtubeError(for: error)
                                self.updateExtractorAvailability(after: mapped)
                                pending.finish(.failure(mapped))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    func play(_ video: YouTubeVideo, startTime: Double) {
        guard let native = videosByID[video.id] else {
            print("MacLCPluginYouTubeBackend: video \(video.id) isn't loaded anymore; reload the page and try again.")
            return
        }
        let videoID = video.id
        let completion: @Sendable ((any Error)?) -> Void = { error in
            if let error {
                print("MacLCPluginYouTubeBackend: couldn't play \(videoID): \(error.localizedDescription)")
            }
        }
        if startTime > 0 {
            service.play(native, startTime: startTime, completion: completion)
        } else {
            service.play(native, enqueue: false, completion: completion)
        }
    }

    func play(_ videos: [YouTubeVideo], startingAt index: Int) {
        guard videos.indices.contains(index) else {
            print("MacLCPluginYouTubeBackend: invalid start index \(index) for \(videos.count) videos.")
            return
        }
        guard videosByID[videos[index].id] != nil else {
            print("MacLCPluginYouTubeBackend: video \(videos[index].id) isn't loaded anymore; reload the page and try again.")
            return
        }
        let nativeVideos = videos[index...].compactMap { videosByID[$0.id] }
        service.play(nativeVideos, startingAt: 0) { error in
            if let error {
                print("MacLCPluginYouTubeBackend: couldn't play list: \(error.localizedDescription)")
            }
        }
    }

    func signIn() {
        account.beginSignIn(from: NSApp.keyWindow ?? NSApp.mainWindow, completion: nil)
    }

    func useBrowserSession(_ browserName: String) {
        account.useBrowserSession(browserName)
        service.invalidateCache()
        syncAccount()
    }

    func signOut() {
        account.signOut()
        service.invalidateCache()
        syncAccount()
    }

    // MARK: Request Helper

    private func performPageRequest(
        _ start: (@escaping MacLCYouTubePageCompletion) -> MacLCYouTubeRequest
    ) async throws -> YouTubePage {
        let pending = PendingYouTubeRequest<YouTubePage>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.start(continuation) {
                    start { [weak self] page, error in
                        MainActor.assumeIsolated {
                            guard let self else {
                                pending.finish(.failure(CancellationError()))
                                return
                            }
                            if let page {
                                self.updateExtractorAvailability(after: nil)
                                pending.finish(.success(self.mapPage(page)))
                            } else {
                                let mapped = self.youtubeError(for: error)
                                self.updateExtractorAvailability(after: mapped)
                                pending.finish(.failure(mapped))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            pending.cancel()
        }
    }

    // MARK: Mapping

    private func mapPage(_ page: MacLCYouTubePage) -> YouTubePage {
        let results = page.results.compactMap(mapResult)
        for video in page.videos where videosByID[video.identifier] == nil {
            videosByID[video.identifier] = video
        }
        return YouTubePage(
            title: page.title,
            channel: page.channel.map(Self.mapChannel),
            playlist: page.playlist.map(Self.mapPlaylist),
            results: results,
            mayHaveMore: page.mayHaveMore
        )
    }

    private func mapResult(_ result: MacLCYouTubeResult) -> YouTubeResult? {
        switch result.kind {
        case .video:
            guard let video = result.video else { return nil }
            return .video(mapVideo(video))
        case .channel:
            guard let channel = result.channel else { return nil }
            return .channel(Self.mapChannel(channel))
        case .playlist:
            guard let playlist = result.playlist else { return nil }
            return .playlist(Self.mapPlaylist(playlist))
        @unknown default:
            return nil
        }
    }

    private func mapVideo(_ video: MacLCYouTubeVideo) -> YouTubeVideo {
        videosByID[video.identifier] = video
        return YouTubeVideo(
            id: video.identifier,
            title: video.title,
            channelName: video.channelName,
            channelID: video.channelIdentifier,
            channelURL: video.channelURL,
            isChannelVerified: video.isChannelVerified,
            thumbnailURL: video.thumbnailURL,
            duration: video.duration,
            viewCount: video.viewCount,
            published: video.publishedDate,
            isLive: video.isLive,
            isUpcoming: video.isUpcoming,
            isShort: video.isShort,
            descriptionText: video.descriptionText,
            likeCount: video.likeCount,
            channelFollowerCount: video.channelFollowerCount,
            chapters: video.chapters.map { chapter in
                YouTubeChapter(title: chapter.title, start: chapter.start, end: chapter.end)
            },
            tags: video.tags,
            category: video.category
        )
    }

    private static func mapChannel(_ channel: MacLCYouTubeChannel) -> YouTubeChannel {
        let id = channel.identifier.isEmpty ? (channel.handle ?? channel.url.absoluteString) : channel.identifier
        return YouTubeChannel(
            id: id,
            name: channel.name,
            handle: channel.handle,
            url: channel.url,
            avatarURL: channel.avatarURL,
            bannerURL: channel.bannerURL,
            subscriberCount: channel.subscriberCount,
            descriptionText: channel.descriptionText,
            isVerified: channel.isVerified
        )
    }

    private static func mapPlaylist(_ playlist: MacLCYouTubePlaylist) -> YouTubePlaylist {
        YouTubePlaylist(
            id: playlist.identifier,
            title: playlist.title,
            channelName: playlist.channelName,
            videoCount: playlist.videoCount,
            thumbnailURL: playlist.thumbnailURL,
            url: playlist.url
        )
    }

    private static func objcFeed(_ feed: YouTubeFeed) -> MacLCYouTubeFeed {
        switch feed {
        case .recommended: .recommended
        case .subscriptions: .subscriptions
        case .history: .history
        case .watchLater: .watchLater
        case .liked: .liked
        case .playlists: .playlists
        }
    }

    private static func objcSearchFilter(_ filter: YouTubeSearchFilter) -> MacLCYouTubeSearchFilter {
        switch filter {
        case .all: .all
        case .videos: .videos
        case .channels: .channels
        case .playlists: .playlists
        }
    }

    private static func objcChannelTab(_ tab: YouTubeChannelTab) -> MacLCYouTubeChannelTab {
        switch tab {
        case .videos: .videos
        case .live: .live
        case .playlists: .playlists
        }
    }

    // MARK: Errors

    private static let extractorMissingError = YouTubeError(
        kind: .extractorMissing,
        title: String(localized: "yt-dlp isn't installed"),
        detail: String(localized: "Install it with Homebrew: brew install yt-dlp, then try again.")
    )

    private func youtubeError(for error: (any Error)?) -> YouTubeError {
        if let nsError = error as NSError? {
            if nsError.domain == MacLCYouTubeErrorDomain {
                switch nsError.code {
                case MacLCYouTubeError.extractorMissing.rawValue:
                    return Self.extractorMissingError
                case MacLCYouTubeError.signInRequired.rawValue:
                    let detail = nsError.localizedDescription.isEmpty
                        ? "Sign in with Google or use a browser session to see this."
                        : nsError.localizedDescription
                    return YouTubeError(kind: .signInRequired, title: String(localized: "Sign in to YouTube"), detail: detail)
                case MacLCYouTubeError.network.rawValue:
                    return YouTubeError(
                        kind: .network,
                        title: String(localized: "Can't reach YouTube"),
                        detail: String(localized: "Check your internet connection and try again.")
                    )
                case MacLCYouTubeError.browserCookies.rawValue:
                    let browser = account.browserDisplayName
                    let title = browser.map { "Can't use \($0)'s session" } ?? "Can't use browser session"
                    let recovery: String
                    if let suggestion = nsError.localizedRecoverySuggestion, !suggestion.isEmpty {
                        recovery = suggestion
                    } else if account.browserName == "safari" {
                        recovery = "macOS keeps Safari's cookies private. Allow MacLC in System Settings > Privacy & Security > Full Disk Access, or sign in with Google instead."
                    } else if let browser {
                        recovery = "\(browser) didn't let MacLC read its cookies. Allow it when the Keychain asks, or allow Full Disk Access in System Settings, or sign in with Google instead."
                    } else {
                        recovery = "Allow MacLC in System Settings > Privacy & Security > Full Disk Access, or sign in with Google instead."
                    }
                    return YouTubeError(kind: .failed, title: title, detail: recovery)
                default:
                    let detail = nsError.localizedDescription.isEmpty
                        ? "Something went wrong. Try again in a moment."
                        : nsError.localizedDescription
                    return YouTubeError(kind: .failed, title: String(localized: "Couldn't load YouTube"), detail: detail)
                }
            }
            if nsError.domain == NSURLErrorDomain {
                return YouTubeError(
                    kind: .network,
                    title: String(localized: "Can't reach YouTube"),
                    detail: String(localized: "Check your internet connection and try again.")
                )
            }
        }
        let detail = error?.localizedDescription
        return YouTubeError(
            kind: .failed,
            title: String(localized: "Couldn't load YouTube"),
            detail: (detail?.isEmpty == false ? detail! : "Something went wrong. Try again in a moment.")
        )
    }
}

/// Bridges a cancellable MacLCYouTubeRequest to CheckedContinuation, guaranteeing
/// the continuation is resumed exactly once even when cancellation races with completion.
private nonisolated final class PendingYouTubeRequest<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, any Error>?
    private var request: MacLCYouTubeRequest?
    private var cancelled = false

    init() {}

    func start(_ continuation: CheckedContinuation<Value, any Error>,
               makeRequest: () -> MacLCYouTubeRequest) {
        let alreadyCancelled: Bool = lock.withLock {
            if cancelled { return true }
            self.continuation = continuation
            return false
        }
        if alreadyCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let req = makeRequest()
        let cancelNow: Bool = lock.withLock {
            if cancelled { return true }
            if self.continuation != nil { self.request = req }
            return false
        }
        if cancelNow {
            Self.cancelOnMain(req)
        }
    }

    func finish(_ result: Result<Value, any Error>) {
        let cont: CheckedContinuation<Value, any Error>? = lock.withLock {
            let c = continuation
            continuation = nil
            request = nil
            return c
        }
        cont?.resume(with: result)
    }

    func cancel() {
        let (cont, req): (CheckedContinuation<Value, any Error>?, MacLCYouTubeRequest?) = lock.withLock {
            cancelled = true
            let c = continuation
            let r = request
            continuation = nil
            request = nil
            return (c, r)
        }
        if let req {
            Self.cancelOnMain(req)
        }
        cont?.resume(throwing: CancellationError())
    }

    private static func cancelOnMain(_ request: MacLCYouTubeRequest) {
        if Thread.isMainThread {
            request.cancel()
        } else {
            nonisolated(unsafe) let req = request
            DispatchQueue.main.async {
                req.cancel()
            }
        }
    }
}
