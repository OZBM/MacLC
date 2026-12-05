/*****************************************************************************
 * MacLCPortableYouTubeBackend.swift: YouTube over HTTP for iOS, iPadOS, visionOS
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
public final class MacLCPortableYouTubeBackend: YouTubeBackend, MacLCAppModelClient {
    public init() {}
    public func connect(_ app: MacLCAppModel) {}
    public func attach(_ store: YouTubeStore) {}
    public var categories: [YouTubeCategory] { [YouTubeCategory(id: "", title: "All")] }
    public func home(category: YouTubeCategory?, limit: Int) async throws -> YouTubePage { YouTubePage() }
    public func feed(_ feed: YouTubeFeed, limit: Int) async throws -> YouTubePage { YouTubePage() }
    public func search(_ query: String, filter: YouTubeSearchFilter, limit: Int) async throws -> YouTubePage { YouTubePage() }
    public func channel(_ url: URL, tab: YouTubeChannelTab, limit: Int) async throws -> YouTubePage { YouTubePage() }
    public func playlist(_ url: URL, limit: Int) async throws -> YouTubePage { YouTubePage() }
    public func details(for video: YouTubeVideo) async throws -> YouTubeVideo { video }
    public func play(_ video: YouTubeVideo, startTime: Double) {}
    public func play(_ videos: [YouTubeVideo], startingAt index: Int) {}
    public func signIn() {}
    public func useBrowserSession(_ browserName: String) {}
    public func signOut() {}
}
