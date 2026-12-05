/*****************************************************************************
 * MacLCPortableWatchBackend.swift: Watch over HTTP for iOS, iPadOS, visionOS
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

// Placeholder: replaced by the HTTP backend.
public final class MacLCPortableWatchBackend: WatchBackend, MacLCAppModelClient {
    public init() {}
    public func connect(_ app: MacLCAppModel) {}
    public func attach(_ store: WatchStore) {}
    public func titles(in catalog: WatchCatalog, genre: String?, skip: Int) async throws -> [WatchTitle] { [] }
    public func search(_ query: String) async -> [WatchSearchSection] { [] }
    public func meta(for title: WatchTitle) async throws -> WatchMeta { WatchMeta(title: title) }
    public func related(to title: WatchTitle) async -> [WatchTitle] { [] }
    public func streams(for title: WatchTitle, episode: WatchEpisode?) -> AsyncStream<WatchStreamGroup> { AsyncStream { $0.finish() } }
    public func play(_ stream: WatchStream, title: WatchTitle, episode: WatchEpisode?, resumeAt: Double?) {}
    public func resume(_ entry: WatchEntry) -> Bool { false }
    public func playTrailer(youTubeID: String, title: WatchTitle) {}
    public func setFavorite(_ title: WatchTitle, _ favorite: Bool) {}
    public func markWatched(_ title: WatchTitle, episodes: [WatchEpisode], _ watched: Bool) {}
    public func removeFromHistory(_ title: WatchTitle) {}
    public func clearHistory() {}
    public func edit(for type: WatchMediaType?, date: Date) -> [WatchCollection] { [] }
    public func nextEditDate(after date: Date) -> Date { date }
    public func titles(in collection: WatchCollection) async -> [WatchTitle] { [] }
    public func genres(for type: WatchMediaType?) -> [String] { [] }
    public func symbolName(forGenre genre: String) -> String { "film" }
    public func catalog(for service: WatchService, type: WatchMediaType) -> WatchCatalog? { nil }
    public func setServices(_ codes: [String], country: String) {}
}
