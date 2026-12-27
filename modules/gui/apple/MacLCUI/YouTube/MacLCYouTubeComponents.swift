/*****************************************************************************
 * MacLCYouTubeComponents.swift: cards, rows, badges, formatting and account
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
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Formatting

public enum MacLCYouTubeFormat {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    /// "0:42", "12:34", "1:02:03"; empty when under 1 second.
    public static func duration(_ seconds: Double) -> String {
        guard seconds >= 1, seconds.isFinite else { return "" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total / 60) % 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    public static func compactCount(_ count: Int64) -> String {
        count.formatted(.number.notation(.compactName))
    }

    public static func viewCount(_ count: Int64, isLive: Bool = false) -> String {
        if count < 0 || (isLive && count == 0) { return "" }
        if isLive { return String(localized: "\(compactCount(count)) watching") }
        if count == 0 { return String(localized: "No views") }
        if count == 1 { return String(localized: "1 view") }
        return String(localized: "\(compactCount(count)) views")
    }

    public static func likeCount(_ count: Int64) -> String {
        if count <= 0 { return "" }
        if count == 1 { return String(localized: "1 like") }
        return String(localized: "\(compactCount(count)) likes")
    }

    public static func subscriberCount(_ count: Int64) -> String {
        if count < 0 { return "" }
        if count == 1 { return String(localized: "1 subscriber") }
        return String(localized: "\(compactCount(count)) subscribers")
    }

    public static func relativeDate(_ date: Date, relativeTo now: Date = .now) -> String {
        if abs(now.timeIntervalSince(date)) < 60 {
            return String(localized: "just now")
        }
        return relativeFormatter.localizedString(for: date, relativeTo: now)
    }

    /// "1.2M views · 3 days ago", "LIVE · 1.2K watching", or "Upcoming".
    public static func metadataLine(for video: YouTubeVideo, relativeTo now: Date = .now) -> String {
        if video.isUpcoming { return String(localized: "Upcoming") }
        if video.isLive {
            let watching = viewCount(video.viewCount, isLive: true)
            return watching.isEmpty ? String(localized: "LIVE") : String(localized: "LIVE · \(watching)")
        }
        var parts: [String] = []
        let views = viewCount(video.viewCount)
        if !views.isEmpty { parts.append(views) }
        if let published = video.published {
            parts.append(relativeDate(published, relativeTo: now))
        }
        return parts.joined(separator: " · ")
    }

    public static func videoAccessibilityLabel(for video: YouTubeVideo) -> String {
        var parts = [video.title]
        if let channel = video.channelName, !channel.isEmpty {
            parts.append(channel)
        }
        if video.isLive {
            parts.append(String(localized: "Live"))
        } else if video.isUpcoming {
            parts.append(String(localized: "Upcoming"))
        } else {
            let dur = duration(video.duration)
            if !dur.isEmpty { parts.append(dur) }
        }
        let meta = metadataLine(for: video)
        if !meta.isEmpty { parts.append(meta) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Pasteboard & Layout Helpers

enum MacLCYouTubePasteboard {
    static func copy(_ string: String) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        #endif
    }
}

struct MacLCYouTubeLayoutMetrics {
    static func sideInset(isCompact: Bool) -> CGFloat {
        isCompact ? 16 : MacLCMetrics.sideInset
    }
}

// MARK: - Thumbnail & Badges

public struct MacLCYouTubeThumbnail: View {
    var url: URL?
    var aspectRatio: CGFloat
    var symbol: String
    var cornerRadius: CGFloat

    public init(url: URL?, aspectRatio: CGFloat = 16.0 / 9.0, symbol: String = "play.rectangle",
                cornerRadius: CGFloat = MacLCMetrics.corner) {
        self.url = url
        self.aspectRatio = aspectRatio
        self.symbol = symbol
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                MacLCAsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(.quaternary)
                            Image(systemName: symbol)
                                .font(.title2.weight(.light))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

public struct MacLCYouTubeDurationBadge: View {
    var video: YouTubeVideo

    public init(video: YouTubeVideo) { self.video = video }

    public var body: some View {
        Group {
            if video.isLive {
                HStack(spacing: 4) {
                    Circle().fill(.white).frame(width: 6, height: 6)
                    Text("LIVE")
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.red, in: Capsule())
            } else if video.isUpcoming {
                Text("UPCOMING")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.78), in: Capsule())
            } else {
                let text = MacLCYouTubeFormat.duration(video.duration)
                if !text.isEmpty {
                    Text(text)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.78), in: Capsule())
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Context Menu

public struct MacLCYouTubeVideoContextMenu: View {
    @Environment(YouTubeStore.self) private var store
    @Environment(\.openURL) private var openURL
    var video: YouTubeVideo
    var showOpenDetails: Bool

    public init(video: YouTubeVideo, showOpenDetails: Bool = false) {
        self.video = video
        self.showOpenDetails = showOpenDetails
    }

    public var body: some View {
        Button {
            store.play(video)
        } label: {
            Label("Play", systemImage: "play.fill")
        }

        Button {
            store.play(video, startTime: 0)
        } label: {
            Label("Play from Start", systemImage: "arrow.counterclockwise")
        }

        if showOpenDetails {
            NavigationLink(value: MacLCYouTubeRoute.video(video)) {
                Label("Show Details", systemImage: "info.circle")
            }
        }

        if let channelURL = video.channelURL {
            NavigationLink(value: MacLCYouTubeRoute.channel(channelURL, name: video.channelName)) {
                Label("Open Channel", systemImage: "person.crop.rectangle")
            }
        }

        Divider()

        Button {
            MacLCYouTubePasteboard.copy(video.watchURL.absoluteString)
        } label: {
            Label("Copy Link", systemImage: "link")
        }

        ShareLink(item: video.watchURL) {
            Label("Share", systemImage: "square.and.arrow.up")
        }

        Button {
            openURL(video.watchURL)
        } label: {
            Label("Open in Browser", systemImage: "safari")
        }
    }
}

// MARK: - Channel Avatar

public struct MacLCYouTubeChannelAvatar: View {
    var url: URL?
    var name: String
    var size: CGFloat

    public init(url: URL?, name: String = "", size: CGFloat = 28) {
        self.url = url
        self.name = name
        self.size = size
    }

    private var initial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? ""
    }

    public var body: some View {
        MacLCAsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else if !initial.isEmpty {
                ZStack {
                    Circle().fill(.quaternary)
                    Text(initial)
                        .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Video Card (Grid)

public struct MacLCYouTubeVideoCard: View {
    var video: YouTubeVideo
    var showsChannel: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    public init(video: YouTubeVideo, showsChannel: Bool = true) {
        self.video = video
        self.showsChannel = showsChannel
    }

    public var body: some View {
        NavigationLink(value: MacLCYouTubeRoute.video(video)) {
            VStack(alignment: .leading, spacing: 8) {
                MacLCYouTubeThumbnail(url: video.thumbnailURL)
                    .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isHovered)
                    .overlay(alignment: .bottomTrailing) {
                        MacLCYouTubeDurationBadge(video: video)
                            .padding(6)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if showsChannel, let channelName = video.channelName, !channelName.isEmpty {
                        HStack(spacing: 6) {
                            MacLCYouTubeChannelAvatar(url: nil, name: channelName, size: 18)
                            Text(channelName)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if video.isChannelVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    let meta = MacLCYouTubeFormat.metadataLine(for: video)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .maclcHover()
        .contextMenu {
            MacLCYouTubeVideoContextMenu(video: video)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MacLCYouTubeFormat.videoAccessibilityLabel(for: video))
    }
}

// MARK: - Shorts Shelf

public struct MacLCYouTubeShortsShelf: View {
    var videos: [YouTubeVideo]
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    public init(videos: [YouTubeVideo]) { self.videos = videos }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var cardWidth: CGFloat { isCompact ? 128 : 156 }
    private var sideInset: CGFloat { MacLCYouTubeLayoutMetrics.sideInset(isCompact: isCompact) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Shorts", systemImage: "bolt.fill")
                .font(.title2.bold())
                .padding(.horizontal, sideInset)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: isCompact ? 12 : 16) {
                    ForEach(videos) { video in
                        MacLCYouTubeShortCard(video: video, width: cardWidth)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, sideInset)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }
}

struct MacLCYouTubeShortCard: View {
    var video: YouTubeVideo
    var width: CGFloat

    var body: some View {
        NavigationLink(value: MacLCYouTubeRoute.video(video)) {
            VStack(alignment: .leading, spacing: 6) {
                MacLCYouTubeThumbnail(url: video.thumbnailURL, aspectRatio: 9.0 / 16.0)
                    .frame(width: width)
                    .overlay(alignment: .bottomTrailing) {
                        if video.isLive {
                            MacLCYouTubeDurationBadge(video: video)
                                .padding(6)
                        }
                    }

                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                let views = MacLCYouTubeFormat.viewCount(video.viewCount, isLive: video.isLive)
                if !views.isEmpty {
                    Text(views)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            MacLCYouTubeVideoContextMenu(video: video)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MacLCYouTubeFormat.videoAccessibilityLabel(for: video))
    }
}

// MARK: - Video Row (List)

public struct MacLCYouTubeVideoRow: View {
    var video: YouTubeVideo
    var index: Int?
    var showsChannel: Bool
    var onActivate: (() -> Void)?

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    public init(video: YouTubeVideo, index: Int? = nil, showsChannel: Bool = true, onActivate: (() -> Void)? = nil) {
        self.video = video
        self.index = index
        self.showsChannel = showsChannel
        self.onActivate = onActivate
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var thumbWidth: CGFloat { isCompact ? 132 : 200 }

    public var body: some View {
        Group {
            if let onActivate {
                Button(action: onActivate) { rowContent }
            } else {
                NavigationLink(value: MacLCYouTubeRoute.video(video)) { rowContent }
            }
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            MacLCYouTubeVideoContextMenu(video: video, showOpenDetails: onActivate != nil)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var rowContent: some View {
        HStack(alignment: .center, spacing: isCompact ? 10 : 14) {
            if let index {
                Text("\(index + 1)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: isCompact ? 22 : 28, alignment: .trailing)
            }

            MacLCYouTubeThumbnail(url: video.thumbnailURL, cornerRadius: 10)
                .frame(width: thumbWidth)
                .overlay(alignment: .bottomTrailing) {
                    MacLCYouTubeDurationBadge(video: video)
                        .padding(5)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if showsChannel, let channelName = video.channelName, !channelName.isEmpty {
                    HStack(spacing: 5) {
                        if !isCompact {
                            MacLCYouTubeChannelAvatar(url: nil, name: channelName, size: 18)
                        }
                        Text(channelName)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if video.isChannelVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                let meta = MacLCYouTubeFormat.metadataLine(for: video)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var accessibilityText: String {
        let base = MacLCYouTubeFormat.videoAccessibilityLabel(for: video)
        if let index { return "\(index + 1), \(base)" }
        return base
    }
}

// MARK: - Channel Row

public struct MacLCYouTubeChannelRow: View {
    var channel: YouTubeChannel
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    public init(channel: YouTubeChannel) { self.channel = channel }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    public var body: some View {
        NavigationLink(value: MacLCYouTubeRoute.channel(channel.url, name: channel.name)) {
            HStack(alignment: .center, spacing: isCompact ? 12 : 18) {
                MacLCYouTubeChannelAvatar(url: channel.avatarURL, name: channel.name, size: isCompact ? 64 : 96)
                    .frame(width: isCompact ? 72 : 200, alignment: .center)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(channel.name)
                            .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if channel.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    let subtitle = channelMetaLine
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if let desc = channel.descriptionText, !desc.isEmpty {
                        Text(desc)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            NavigationLink(value: MacLCYouTubeRoute.channel(channel.url, name: channel.name)) {
                Label("Open Channel", systemImage: "person.crop.rectangle")
            }
            Divider()
            Button {
                MacLCYouTubePasteboard.copy(channel.url.absoluteString)
            } label: {
                Label("Copy Link", systemImage: "link")
            }
            ShareLink(item: channel.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button {
                openURL(channel.url)
            } label: {
                Label("Open in Browser", systemImage: "safari")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var channelMetaLine: String {
        var parts: [String] = []
        if let handle = channel.handle, !handle.isEmpty { parts.append(handle) }
        let subs = MacLCYouTubeFormat.subscriberCount(channel.subscriberCount)
        if !subs.isEmpty { parts.append(subs) }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let meta = channelMetaLine
        return meta.isEmpty ? channel.name : "\(channel.name), \(meta)"
    }
}

// MARK: - Playlist Card & Row

public struct MacLCYouTubePlaylistCard: View {
    var playlist: YouTubePlaylist
    @Environment(\.openURL) private var openURL

    public init(playlist: YouTubePlaylist) { self.playlist = playlist }

    public var body: some View {
        NavigationLink(value: MacLCYouTubeRoute.playlist(playlist)) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.quaternary)
                        .frame(height: 4)
                        .padding(.horizontal, 16)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.tertiary.opacity(0.5))
                        .frame(height: 4)
                        .padding(.horizontal, 8)
                    MacLCYouTubeThumbnail(url: playlist.thumbnailURL, symbol: "list.and.film")
                        .overlay(alignment: .bottomTrailing) {
                            if playlist.videoCount >= 0 {
                                Label(videoCountText, systemImage: "list.and.film")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.black.opacity(0.78), in: Capsule())
                                    .padding(6)
                            }
                        }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let channel = playlist.channelName, !channel.isEmpty {
                        Text(channel)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            NavigationLink(value: MacLCYouTubeRoute.playlist(playlist)) {
                Label("Open Playlist", systemImage: "list.and.film")
            }
            Divider()
            Button {
                MacLCYouTubePasteboard.copy(playlist.url.absoluteString)
            } label: {
                Label("Copy Link", systemImage: "link")
            }
            ShareLink(item: playlist.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button {
                openURL(playlist.url)
            } label: {
                Label("Open in Browser", systemImage: "safari")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var videoCountText: String {
        playlist.videoCount == 1 ? String(localized: "1 video") : String(localized: "\(playlist.videoCount) videos")
    }

    private var accessibilityText: String {
        var parts = [playlist.title]
        if let channel = playlist.channelName, !channel.isEmpty { parts.append(channel) }
        if playlist.videoCount >= 0 { parts.append(videoCountText) }
        return parts.joined(separator: ", ")
    }
}

public struct MacLCYouTubePlaylistRow: View {
    var playlist: YouTubePlaylist
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    public init(playlist: YouTubePlaylist) { self.playlist = playlist }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    public var body: some View {
        NavigationLink(value: MacLCYouTubeRoute.playlist(playlist)) {
            HStack(alignment: .center, spacing: isCompact ? 10 : 14) {
                MacLCYouTubeThumbnail(url: playlist.thumbnailURL, symbol: "list.and.film", cornerRadius: 10)
                    .frame(width: isCompact ? 132 : 200)
                    .overlay(alignment: .trailing) {
                        if playlist.videoCount >= 0 {
                            VStack(spacing: 4) {
                                Image(systemName: "list.and.film")
                                    .font(.caption.weight(.semibold))
                                Text("\(playlist.videoCount)")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxHeight: .infinity)
                            .frame(width: isCompact ? 42 : 62)
                            .background(.black.opacity(0.72))
                            .clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: 0, bottomLeadingRadius: 0,
                                bottomTrailingRadius: 10, topTrailingRadius: 10, style: .continuous))
                        }
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.title)
                        .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let channel = playlist.channelName, !channel.isEmpty {
                        Text(channel)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if playlist.videoCount >= 0 {
                        Text(playlist.videoCount == 1 ? String(localized: "1 video") : String(localized: "\(playlist.videoCount) videos"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            NavigationLink(value: MacLCYouTubeRoute.playlist(playlist)) {
                Label("Open Playlist", systemImage: "list.and.film")
            }
            Divider()
            Button {
                MacLCYouTubePasteboard.copy(playlist.url.absoluteString)
            } label: {
                Label("Copy Link", systemImage: "link")
            }
            ShareLink(item: playlist.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button {
                openURL(playlist.url)
            } label: {
                Label("Open in Browser", systemImage: "safari")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [playlist.title]
        if let channel = playlist.channelName, !channel.isEmpty { parts.append(channel) }
        if playlist.videoCount >= 0 {
            parts.append(playlist.videoCount == 1 ? String(localized: "1 video") : String(localized: "\(playlist.videoCount) videos"))
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Account Button

public struct MacLCYouTubeAccountButton: View {
    @Environment(YouTubeStore.self) private var store

    public init() {}

    public var body: some View {
        if store.isSignedIn {
            Menu {
                if let accountDescription = store.accountDescription, !accountDescription.isEmpty {
                    Text(accountDescription)
                }
                #if os(macOS)
                if !store.availableBrowsers.isEmpty {
                    Divider()
                    ForEach(store.availableBrowsers, id: \.id) { browser in
                        Button("Use \(browser.name) Session") {
                            store.useBrowserSession(browser.id)
                        }
                    }
                }
                #endif
                Divider()
                Button("Sign Out", role: .destructive) {
                    store.signOut()
                }
            } label: {
                MacLCYouTubeChannelAvatar(url: store.avatarURL, size: 28)
            }
            .accessibilityLabel("YouTube Account")
        } else {
            Button {
                store.signIn()
            } label: {
                Label("Sign In", systemImage: "person.crop.circle")
            }
            .accessibilityLabel("Sign In to YouTube")
        }
    }
}

// MARK: - Sign-In Prompt

public struct MacLCYouTubeSignInPrompt: View {
    @Environment(YouTubeStore.self) private var store
    var feedTitle: String

    public init(feedTitle: String) { self.feedTitle = feedTitle }

    public var body: some View {
        ContentUnavailableView {
            Label("Sign In to See Your \(feedTitle)", systemImage: "person.crop.circle")
        } description: {
            Text("MacLC shows your own YouTube when you sign in with Google.")
        } actions: {
            Button("Sign In…") {
                store.signIn()
            }
            .maclcGlassButton(prominent: true)

            #if os(macOS)
            if !store.availableBrowsers.isEmpty {
                Menu("Use a Browser's Session") {
                    ForEach(store.availableBrowsers, id: \.id) { browser in
                        Button(browser.name) {
                            store.useBrowserSession(browser.id)
                        }
                    }
                }
                .maclcGlassButton()
            }
            #endif
        }
    }
}

// MARK: - Extractor-Missing / Unavailable Banner

public struct MacLCYouTubeUnavailableBanner: View {
    var error: YouTubeError
    var onRetry: (() -> Void)?

    public init(error: YouTubeError, onRetry: (() -> Void)? = nil) {
        self.error = error
        self.onRetry = onRetry
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text(error.title)
                    .font(.headline)
                Text(error.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if let onRetry {
                        Button("Try Again", action: onRetry)
                            .maclcGlassButton(prominent: true)
                    }
                    #if os(macOS)
                    if error.kind == .extractorMissing {
                        Button("Copy Install Command") {
                            MacLCYouTubePasteboard.copy("brew install yt-dlp")
                        }
                        .maclcGlassButton()
                    }
                    #endif
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: 720, alignment: .leading)
        .background(.quaternary.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }
}

// MARK: - Loading Placeholders

struct MacLCYouTubeVideoCardPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.quaternary)
                .frame(height: 14)
                .padding(.trailing, 24)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.quaternary)
                .frame(width: 140, height: 12)
        }
        .accessibilityHidden(true)
    }
}

struct MacLCYouTubeRowPlaceholder: View {
    var thumbWidth: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(width: thumbWidth)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(.quaternary)
                    .frame(height: 16)
                    .padding(.trailing, 40)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(.quaternary)
                    .frame(width: 180, height: 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }
}

#Preview("Components") {
    let app = MacLCDemoBackend.makeApp()
    let sampleVideo = YouTubeVideo(
        id: "dQw4w9WgXcQ",
        title: "Building Native Media Interfaces with Liquid Glass",
        channelName: "Hazen Studio",
        channelURL: URL(string: "https://www.youtube.com/@HazenStudio"),
        isChannelVerified: true,
        duration: 754,
        viewCount: 1_240_000,
        published: .now.addingTimeInterval(-3 * 86_400)
    )
    NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MacLCYouTubeVideoCard(video: sampleVideo)
                    .frame(width: 300)
                MacLCYouTubeVideoRow(video: sampleVideo)
            }
            .padding()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MacLCYouTubeAccountButton()
            }
        }
    }
    .maclcEnvironment(app)
}
