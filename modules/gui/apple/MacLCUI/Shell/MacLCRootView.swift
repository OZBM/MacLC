/*****************************************************************************
 * MacLCRootView.swift: the app's shell, a sidebar that becomes a tab bar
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

/* TabView(.sidebarAdaptable): the Liquid Glass sidebar on the Mac and the
 * iPad, a tab bar on the iPhone, a tab ornament on visionOS. The playing
 * item sits in a glass mini player: tabViewBottomAccessory on iOS, a bottom
 * ornament on visionOS, a glass bar over the content on the Mac. The full
 * player covers the shell (fullScreenCover on iOS and visionOS, an overlay
 * on the Mac, where AppKit's video window takes over inside the plugin). */

import SwiftUI

public struct MacLCRootView: View {
    @Bindable var app: MacLCAppModel
    /// Sections this platform's backends can serve (Watch and YouTube need
    /// the add-on runtime, Mac only for now).
    var sections: [MacLCSection]

    public init(app: MacLCAppModel, sections: [MacLCSection] = MacLCRootView.portableSections) {
        self.app = app
        self.sections = sections
    }

    public static let portableSections: [MacLCSection] = [
        .home, .favorites, .videos, .shows, .movies, .music, .artists, .albums, .songs, .genres,
        .playlists, .groups, .browse, .queue, .settings,
    ]

    public var body: some View {
        TabView(selection: $app.section) {
            ForEach(MacLCSection.Group.allCases, id: \.self) { group in
                let members = sections.filter { $0.group == group }
                if !members.isEmpty {
                    TabSection(group.rawValue) {
                        ForEach(members) { section in tab(section) }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .searchable(text: $app.searchText, prompt: app.section.searchPrompt)
        .maclcEnvironment(app)
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: app.player.current != nil) {
            MacLCMiniPlayer()
        }
        .fullScreenCover(isPresented: $app.isPlayerPresented) {
            MacLCPlayerView()
        }
        #elseif os(visionOS)
        .ornament(visibility: app.player.current == nil ? .hidden : .visible,
                  attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
            MacLCMiniPlayer().frame(width: 560).padding()
        }
        .fullScreenCover(isPresented: $app.isPlayerPresented) {
            MacLCPlayerView()
        }
        #else
        .safeAreaInset(edge: .bottom) {
            if app.player.current != nil, !app.isPlayerPresented {
                MacLCMiniPlayer().padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
        .overlay {
            if app.isPlayerPresented { MacLCPlayerView().transition(.opacity) }
        }
        #endif
    }

    private func tab(_ section: MacLCSection) -> some TabContent<MacLCSection> {
        Tab(section.title, systemImage: section.symbol, value: section) {
            NavigationStack {
                MacLCSectionView(section: section)
                    .navigationTitle(section.title)
            }
        }
        // The iPhone tab bar keeps the main sections; the rest stay in the
        // sidebar (iPad, Mac, visionOS) and in the tab bar's sidebar button.
        .defaultVisibility(Self.tabBarSections.contains(section) ? .automatic : .hidden, for: .tabBar)
    }

    static let tabBarSections: Set<MacLCSection> = [.home, .videos, .music, .browse, .queue, .watchHome, .youtubeHome]
}

/// The screen of one section.
public struct MacLCSectionView: View {
    var section: MacLCSection
    public init(section: MacLCSection) { self.section = section }

    public var body: some View {
        switch section {
        case .home: MacLCHomeView()
        case .favorites: MacLCFavoritesView()
        case .videos, .shows, .movies: MacLCVideoLibraryView(section: section)
        case .music, .artists, .albums, .songs, .genres: MacLCMusicLibraryView(section: section)
        case .playlists: MacLCPlaylistsView()
        case .groups: MacLCGroupsView()
        case .browse: MacLCBrowseView()
        case .queue: MacLCPlayQueueView()
        case .settings: MacLCSettingsView().toolbar { MacLCToolsMenu() }
        default:
            ContentUnavailableView(section.title, systemImage: section.symbol,
                                   description: Text("Available in MacLC for Mac."))
        }
    }
}

extension View {
    /// Puts the app model and every store in the environment; the shell
    /// does it once, each #Preview does it with MacLCDemoBackend.makeApp().
    public func maclcEnvironment(_ app: MacLCAppModel) -> some View {
        environment(app)
            .environment(app.player)
            .environment(app.queue)
            .environment(app.library)
            .environment(app.browse)
            .environment(app.settings)
            .environment(app.extras.music)
            .environment(app.extras.videoLibrary)
            .environment(app.extras.playlistEditing)
            .environment(app.extras.titles)
            .environment(app.extras.resume)
            .environment(app.extras.openMedia)
            .environment(app.extras.effects)
            .environment(app.extras.mediaInfo)
            .environment(app.extras.bookmarks)
            .environment(app.extras.messages)
            .environment(app.extras.convert)
            .environment(app.extras.errors)
            .environment(app.extras.hdrTelemetry)
    }

    /// An inspector on macOS and iPadOS (a sheet on iPhone, as the system
    /// does); a sheet on visionOS, which has no inspector.
    @ViewBuilder
    public func maclcInspector<Content: View>(isPresented: Binding<Bool>,
                                              @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(visionOS)
        sheet(isPresented: isPresented, content: content)
        #else
        inspector(isPresented: isPresented, content: content)
        #endif
    }
}

#Preview("Shell") {
    let app = MacLCDemoBackend.makeApp()
    MacLCRootView(app: app)
}

/// About, Open Media, Convert, Messages and Errors: the Mac app's Window and
/// Help menu items, reachable on every platform from the Settings tab.
struct MacLCToolsMenu: ToolbarContent {
    enum Tool: String, Identifiable {
        case about, open, convert, messages, errors
        var id: String { rawValue }
    }
    @State private var tool: Tool?

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { tool = .open } label: { Label("Open Media…", systemImage: "plus") }
                Button { tool = .convert } label: { Label("Convert and Save…", systemImage: "arrow.triangle.2.circlepath") }
                Divider()
                Button { tool = .messages } label: { Label("Messages", systemImage: "text.bubble") }
                Button { tool = .errors } label: { Label("Errors and Warnings", systemImage: "exclamationmark.triangle") }
                Divider()
                Button { tool = .about } label: { Label("About MacLC", systemImage: "info.circle") }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .sheet(item: $tool) { tool in
                switch tool {
                case .open: MacLCOpenMediaView()  // brings its own NavigationStack
                case .about: NavigationStack { MacLCAboutView() }
                case .convert: NavigationStack { MacLCConvertView() }
                case .messages: NavigationStack { MacLCMessagesView() }
                case .errors: NavigationStack { MacLCErrorsView() }
                }
            }
        }
    }
}
