/*****************************************************************************
 * MacLCYouTubeView.swift: the YouTube sections and route destinations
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

/// Pages pushed inside a YouTube section's navigation stack.
public enum MacLCYouTubeRoute: Hashable {
    case video(YouTubeVideo)
    case channel(URL, name: String? = nil)
    case playlist(YouTubePlaylist)
}

/// Root view for the six YouTube sections (.youtubeHome, .youtubeSubscriptions,
/// .youtubeHistory, .youtubeWatchLater, .youtubeLiked, .youtubePlaylists).
public struct MacLCYouTubeView: View {
    @Environment(YouTubeStore.self) private var store
    @State private var pendingVideo: YouTubeVideo?

    var section: MacLCSection

    public init(section: MacLCSection) {
        self.section = section
    }

    public var body: some View {
        MacLCYouTubeFeedRootView(section: section)
            .id(section)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    MacLCYouTubeAccountButton()
                }
            }
            .navigationDestination(for: MacLCYouTubeRoute.self) { route in
                Group {
                    switch route {
                    case .video(let video):
                        MacLCYouTubeVideoView(video: video)
                    case .channel(let url, let name):
                        MacLCYouTubeChannelView(url: url, name: name)
                    case .playlist(let playlist):
                        MacLCYouTubePlaylistView(playlist: playlist)
                    }
                }
                .maclcPushedScreen()
            }
            .navigationDestination(item: $pendingVideo) { video in
                MacLCYouTubeVideoView(video: video).maclcPushedScreen()
            }
            .onChange(of: store.pendingVideo, initial: true) {
                if let video = store.pendingVideo {
                    pendingVideo = video
                    store.pendingVideo = nil
                }
            }
    }
}

#Preview("YouTube Home") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCYouTubeView(section: .youtubeHome)
            .navigationTitle(MacLCSection.youtubeHome.title)
    }
    .maclcEnvironment(app)
}

#Preview("Subscriptions") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCYouTubeView(section: .youtubeSubscriptions)
            .navigationTitle(MacLCSection.youtubeSubscriptions.title)
    }
    .maclcEnvironment(app)
}
