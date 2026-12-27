/*****************************************************************************
 * MacLCModels.swift: the values every MacLC screen shows, on every platform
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

/* Plain values, no AppKit, UIKit or libvlc: the shared SwiftUI screens
 * (MacLCUI) read only these. Each platform's backend fills them: the macOS
 * plugin from its Objective-C controllers, the iOS/iPadOS/visionOS app from
 * libvlc, previews from MacLCDemoBackend. */

import Foundation

nonisolated public enum MediaKind: String, Sendable, Hashable, CaseIterable {
    case video, audio, stream, folder, disc, unknown

    public var symbol: String {
        switch self {
        case .video: "film"
        case .audio: "music.note"
        case .stream: "antenna.radiowaves.left.and.right"
        case .folder: "folder"
        case .disc: "opticaldisc"
        case .unknown: "doc"
        }
    }
}

/// One playable or browsable thing: a file, a stream, a library entry, a folder.
nonisolated public struct MediaItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    /// Artist, show, album or the folder it lives in.
    public var subtitle: String?
    public var url: URL?
    public var kind: MediaKind
    public var duration: Duration?
    public var artworkURL: URL?
    /// Resume point, 0...1; nil when never played.
    public var progress: Double?
    public var playCount: Int
    public var addedDate: Date?
    public var year: Int?
    public var trackNumber: Int?
    public var isFavorite: Bool

    public init(id: String, title: String, subtitle: String? = nil, url: URL? = nil,
                kind: MediaKind = .unknown, duration: Duration? = nil, artworkURL: URL? = nil,
                progress: Double? = nil, playCount: Int = 0, addedDate: Date? = nil,
                year: Int? = nil, trackNumber: Int? = nil, isFavorite: Bool = false) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.url = url
        self.kind = kind; self.duration = duration; self.artworkURL = artworkURL
        self.progress = progress; self.playCount = playCount; self.addedDate = addedDate
        self.year = year; self.trackNumber = trackNumber; self.isFavorite = isFavorite
    }
}

/// A set of media shown as one tile: an album, an artist, a genre, a show,
/// a playlist, a video group.
nonisolated public struct MediaGroup: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, Hashable { case album, artist, genre, show, season, playlist, videoGroup, folder }
    public var id: String
    public var kind: Kind
    public var title: String
    public var subtitle: String?
    public var artworkURL: URL?
    public var itemCount: Int
    public var duration: Duration?
    public var year: Int?

    public init(id: String, kind: Kind, title: String, subtitle: String? = nil, artworkURL: URL? = nil,
                itemCount: Int = 0, duration: Duration? = nil, year: Int? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.subtitle = subtitle
        self.artworkURL = artworkURL; self.itemCount = itemCount; self.duration = duration; self.year = year
    }
}

nonisolated public enum PlaybackState: Hashable, Sendable {
    case idle, opening, buffering(Double), playing, paused, stopped
    case failed(String)

    public var isActive: Bool {
        switch self {
        case .opening, .buffering, .playing, .paused: true
        default: false
        }
    }
}

nonisolated public enum TrackKind: String, Sendable, Hashable, CaseIterable { case video, audio, subtitle }

nonisolated public struct MediaTrack: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: TrackKind
    public var name: String
    public var language: String?
    public var isSelected: Bool
    public init(id: String, kind: TrackKind, name: String, language: String? = nil, isSelected: Bool = false) {
        self.id = id; self.kind = kind; self.name = name; self.language = language; self.isSelected = isSelected
    }
}

/// Where the second subtitle track sits (the core's secondary-sub-alignment).
nonisolated public enum SubtitleAlignment: Int, Sendable, Hashable, CaseIterable, Codable {
    case aboveFirst = -1, top = 4, topLeft = 5, topRight = 6, bottomLeft = 9, bottomRight = 10

    public var label: String {
        switch self {
        case .aboveFirst: "Above First Subtitle"
        case .top: "Top"
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        }
    }
}

/// How subtitles look and where they sit; each field is one core option.
nonisolated public struct SubtitleStyle: Hashable, Sendable, Codable {
    public var textScale = 100                          // %, 10...500        sub-text-scale
    public var margin = 0                               // Bottom offset in pixels
    /// Missing in older saved styles. Keep the bottom offset while adjusting the top.
    public var topInset: Int?
    public var primaryAtTop: Bool {
        get { topInset != nil }
        set { topInset = newValue ? (topInset ?? 0) : nil }
    }
    public var primaryAlignment: Int { primaryAtTop ? SubtitleAlignment.top.rawValue : -1 }
    public var primaryMargin: Int {
        get { topInset ?? margin }
        set {
            if primaryAtTop { topInset = newValue } else { margin = newValue }
        }
    }

    public var secondaryAlignment = SubtitleAlignment.aboveFirst //            secondary-sub-alignment
    public var secondaryMargin = 100                    // px, 0...500        secondary-sub-margin
    public var color = 0xFFFFFF                         // 0xRRGGBB           freetype-color
    public var outline = 4                              // 0, 2, 4, 6         freetype-outline-thickness
    public var backgroundOpacity = 0                    // 0...255            freetype-background-opacity
    public init() {}
}

nonisolated public struct MediaChapter: Identifiable, Hashable, Sendable {
    public var id: Int
    public var title: String
    public var start: Duration
    public init(id: Int, title: String, start: Duration) { self.id = id; self.title = title; self.start = start }
}

nonisolated public enum RepeatMode: String, Sendable, Hashable, CaseIterable {
    case off, all, one
    public var symbol: String {
        switch self { case .off: "repeat"; case .all: "repeat"; case .one: "repeat.1" }
    }
}

/// A place to browse: a local folder, a share found on the network, a
/// bookmarked URL, a disc.
nonisolated public struct BrowseLocation: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, Hashable { case local, network, bookmark, disc, service }
    public var id: String
    public var kind: Kind
    public var name: String
    public var url: URL?
    public var symbol: String
    public init(id: String, kind: Kind, name: String, url: URL? = nil, symbol: String = "folder") {
        self.id = id; self.kind = kind; self.name = name; self.url = url; self.symbol = symbol
    }
}

/// One user-facing option. The macOS backend maps these to the core's
/// configuration; the mobile backend keeps them in UserDefaults and passes
/// them to libvlc.
nonisolated public struct SettingDescriptor: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case toggle
        case integer(ClosedRange<Int>, step: Int)
        case decimal(ClosedRange<Double>, step: Double)
        case text
        case choice([Choice])
        case path
        case hotkey
    }
    public struct Choice: Hashable, Sendable {
        public var value: String
        public var label: String
        public init(value: String, label: String) { self.value = value; self.label = label }
    }
    public var id: String          // the core's option name, e.g. "audio-desync"
    public var title: String
    public var help: String?
    public var kind: Kind
    public var isAdvanced: Bool
    public init(id: String, title: String, help: String? = nil, kind: Kind, isAdvanced: Bool = false) {
        self.id = id; self.title = title; self.help = help; self.kind = kind; self.isAdvanced = isAdvanced
    }
}

nonisolated public struct SettingSection: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var symbol: String
    public var groups: [Group]
    public struct Group: Hashable, Sendable {
        public var title: String?
        public var settings: [SettingDescriptor]
        public init(title: String? = nil, settings: [SettingDescriptor]) { self.title = title; self.settings = settings }
    }
    public init(id: String, title: String, symbol: String, groups: [Group]) {
        self.id = id; self.title = title; self.symbol = symbol; self.groups = groups
    }
}

nonisolated public enum SettingValue: Hashable, Sendable, Codable {
    case bool(Bool), int(Int), double(Double), string(String)
}

extension Duration {
    /// 1:02:03 or 2:03.
    public var clock: String {
        let total = max(0, Int(components.seconds))
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
    public var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
