/*****************************************************************************
 * MacLCSection.swift: the sidebar's sections, one list for every platform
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

/* The segments of VLCLibrarySegment.h as a Swift enum: raw values are the
 * Objective-C VLCLibrarySegmentType values, so windows saved by the AppKit
 * sidebar reopen on the same section. Outline symbols, no colour (design
 * rule 1 of the multiplatform plan): the system tints them. */

import Foundation

public enum MacLCSection: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case home = 0, favorites = 1
    case videos = 3, shows = 4, movies = 5
    case music = 6, artists = 7, albums = 8, songs = 9, genres = 10
    case playlists = 11
    case groups = 14
    case browse = 16
    case watchHome = 18, watchMovies = 19, watchShows = 20, watchFavorites = 21, watchHistory = 22
    case youtubeHome = 23, youtubeSubscriptions = 24, youtubeHistory = 25, youtubeWatchLater = 26
    case youtubeLiked = 27, youtubePlaylists = 28
    case watchAddons = 29
    // Not sidebar segments on the Mac (windows/menus there); tabs elsewhere.
    case queue = 1000, settings = 1001
    /// Gifts and their goals; only where the app offers giving (the Mac).
    case support = 1002

    public var id: Int { rawValue }

    public enum Group: String, CaseIterable, Sendable {
        // Sidebar order: Watch first, the app opens on it.
        case watch = "Watch", youtube = "YouTube", library = "Library", locations = "Locations", app = "MacLC"

        public var title: String {
            switch self {
            case .watch: String(localized: "Watch")
            case .youtube: "YouTube"
            case .library: String(localized: "Library")
            case .locations: String(localized: "Locations")
            case .app: "MacLC"
            }
        }
    }

    public var group: Group {
        switch self {
        case .home, .favorites, .videos, .shows, .movies, .music, .artists, .albums, .songs, .genres,
             .playlists, .groups: .library
        case .watchHome, .watchMovies, .watchShows, .watchFavorites, .watchHistory: .watch
        case .youtubeHome, .youtubeSubscriptions, .youtubeHistory, .youtubeWatchLater, .youtubeLiked,
             .youtubePlaylists: .youtube
        case .browse: .locations
        case .watchAddons, .queue, .settings, .support: .app
        }
    }

    public var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .favorites: String(localized: "Favorites")
        case .videos: String(localized: "Videos")
        case .shows: String(localized: "Shows")
        case .movies: String(localized: "Movies")
        case .music: String(localized: "Music")
        case .artists: String(localized: "Artists")
        case .albums: String(localized: "Albums")
        case .songs: String(localized: "Songs")
        case .genres: String(localized: "Genres")
        case .playlists: String(localized: "Playlists")
        case .groups: String(localized: "Groups")
        case .browse: String(localized: "Browse")
        case .watchHome: String(localized: "Watch")
        case .watchMovies: String(localized: "Movies")
        case .watchShows: String(localized: "TV Shows")
        case .watchFavorites: String(localized: "Favorites")
        case .watchHistory: String(localized: "History")
        case .watchAddons: String(localized: "Add-ons")
        case .youtubeHome: String(localized: "YouTube")
        case .youtubeSubscriptions: String(localized: "Subscriptions")
        case .youtubeHistory: String(localized: "History")
        case .youtubeWatchLater: String(localized: "Watch Later")
        case .youtubeLiked: String(localized: "Liked")
        case .youtubePlaylists: String(localized: "Playlists")
        case .queue: String(localized: "Play Queue")
        case .settings: String(localized: "Settings")
        case .support: String(localized: "Support MacLC")
        }
    }

    public var symbol: String {
        switch self {
        case .home: "house"
        case .favorites, .watchFavorites: "heart"
        case .videos: "film"
        case .shows: "tv"
        case .movies: "movieclapper"
        case .music: "music.note"
        case .artists: "music.mic"
        case .albums: "square.stack"
        case .songs: "music.note.list"
        case .genres: "guitars"
        case .playlists, .youtubePlaylists: "list.bullet.rectangle"
        case .groups: "rectangle.3.group"
        case .browse: "folder"
        case .watchHome: "play.tv"
        case .watchMovies: "film.stack"
        case .watchShows: "tv"
        case .watchHistory, .youtubeHistory: "clock"
        case .watchAddons: "puzzlepiece.extension"
        case .youtubeHome: "play.rectangle"
        case .youtubeSubscriptions: "person.2"
        case .youtubeWatchLater: "clock.badge"
        case .youtubeLiked: "hand.thumbsup"
        case .queue: "list.number"
        case .settings: "gearshape"
        case .support: "heart"
        }
    }

    public var searchPrompt: String {
        switch self {
        case .watchHome, .watchMovies, .watchShows, .watchFavorites, .watchHistory: String(localized: "Search Movies and TV Shows")
        case .youtubeHome, .youtubeSubscriptions, .youtubeHistory, .youtubeWatchLater, .youtubeLiked,
             .youtubePlaylists: String(localized: "Search YouTube")
        case .browse: String(localized: "Search this location")
        case .support: String(localized: "Search")
        case .watchAddons: String(localized: "Search add-ons")
        default: String(localized: "Search your \(title.lowercased())")
        }
    }

    public static func inGroup(_ group: Group) -> [MacLCSection] { allCases.filter { $0.group == group } }
}
