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
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    public init(app: MacLCAppModel, sections: [MacLCSection] = MacLCRootView.portableSections) {
        self.app = app
        self.sections = sections
    }

    public static let portableSections: [MacLCSection] = [
        .home, .favorites, .videos, .shows, .movies, .music, .artists, .albums, .songs, .genres,
        .playlists, .groups, .watchHome, .watchMovies, .watchShows, .watchFavorites, .watchHistory,
        .youtubeHome, .youtubeSubscriptions, .youtubeHistory, .youtubeWatchLater,
        .youtubeLiked, .youtubePlaylists, .browse, .watchAddons, .queue, .settings,
    ]

    public var body: some View {
        // Last, so the mini player, the player cover and the ornament,
        // attached below, see the stores too.
        shell
            // Google sign-in of the portable YouTube backend (the Mac plugin
            // opens its own window instead).
            .sheet(isPresented: Bindable(MacLCYouTubeSignInController.shared).isPresented) {
                MacLCYouTubeSignInSheet()
            }
            // On iPhone a Watch or YouTube section has no tab of its own:
            // show it in its group's tab (an add-on link opens Add-ons).
            .onChange(of: app.section, initial: true) { _, section in
                guard isCompact, Self.isCompactSubsection(section),
                      let head = Self.compactGroupHeads.first(where: { $0.group == section.group }) else { return }
                app.compactScope[section.group] = section
                app.section = head
            }
            // First launch: ask where the library folder goes.
            .maclcLibrarySetup()
            .maclcEnvironment(app)
    }

    private var shell: some View {
        TabView(selection: $app.section) {
            if isCompact {
                // The iPhone tab bar shows the first four tabs and lists the
                // rest under More, in this order (it ignores defaultVisibility).
                ForEach(compactOrder) { section in tab(section) }
            } else {
                ForEach(MacLCSection.Group.allCases, id: \.self) { group in
                    let members = sections.filter { $0.group == group }
                    if !members.isEmpty {
                        TabSection(group.title) {
                            ForEach(members) { section in tab(section) }
                        }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .searchable(text: $app.searchText, prompt: app.section.searchPrompt)
        .modifier(MacLCPromptHost(app: app))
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
        .overlay {
            if app.isPlayerPresented { MacLCPlayerView().transition(.opacity) }
        }
        #endif
    }

    private func tab(_ section: MacLCSection) -> some TabContent<MacLCSection> {
        Tab(section.title, systemImage: section.symbol, value: section) {
            NavigationStack {
                let shown = shownSection(for: section)
                MacLCSectionView(section: shown)
                    .id(shown)
                    .maclcScreenEntrance()
                    .navigationTitle(shown.title)
                    #if os(iOS)
                    .toolbar {
                        if isCompact, Self.compactGroupHeads.contains(section) {
                            ToolbarItem(placement: .topBarLeading) { scopeMenu(for: section.group) }
                        }
                    }
                    #endif
            }
            #if os(macOS)
            // Per tab, not on the TabView: the Mac's sidebar TabView does not
            // pass an outer inset down, so footers (the queue's) went under it.
            .safeAreaInset(edge: .bottom) {
                if app.player.current != nil, !app.isPlayerPresented {
                    MacLCMiniPlayer().padding(.horizontal, 24).padding(.bottom, 12)
                }
            }
            #endif
        }
    }

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    /// The main sections first, so they get the tab bar; the rest follow under
    /// More. Watch and YouTube get one tab each, with a scope menu.
    private var compactOrder: [MacLCSection] {
        let shown = sections.filter { !Self.isCompactSubsection($0) }
        let main = Self.tabBarSections.filter(shown.contains)
        return main + shown.filter { !main.contains($0) }
    }

    static let tabBarSections: [MacLCSection] = [.watchHome, .youtubeHome, .home, .videos, .music, .browse, .queue]
    static let compactGroupHeads: [MacLCSection] = [.watchHome, .youtubeHome]

    static func isCompactSubsection(_ section: MacLCSection) -> Bool {
        guard let head = compactGroupHeads.first(where: { $0.group == section.group }) else { return false }
        return section != head
    }

    /// What a tab shows: on iPhone, a group head shows the scope picked in its menu.
    private func shownSection(for section: MacLCSection) -> MacLCSection {
        guard isCompact, Self.compactGroupHeads.contains(section) else { return section }
        return app.compactScope[section.group] ?? section
    }

    #if os(iOS)
    private func scopeMenu(for group: MacLCSection.Group) -> some View {
        let head = Self.compactGroupHeads.first { $0.group == group } ?? .watchHome
        let current = app.compactScope[group] ?? head
        return Menu {
            Picker(group.title, selection: Binding(
                get: { app.compactScope[group] ?? head },
                set: { app.compactScope[group] = $0 })) {
                ForEach(sections.filter { $0.group == group }) { section in
                    Label(section.title, systemImage: section.symbol).tag(section)
                }
            }
        } label: {
            Label(current.title, systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Show \(group.title) section")
    }
    #endif
}

/// The screen of one section.
public struct MacLCSectionView: View {
    @Environment(MacLCAppModel.self) private var app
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
        case .support: app.supportPage?() ?? AnyView(EmptyView())
        case .watchAddons: MacLCAddonsView()
        case .watchHome, .watchMovies, .watchShows: MacLCWatchView(section: section)
        case .watchFavorites: MacLCWatchFavoritesView()
        case .watchHistory: MacLCWatchHistoryView()
        case .youtubeHome, .youtubeSubscriptions, .youtubeHistory, .youtubeWatchLater, .youtubeLiked,
             .youtubePlaylists:
            MacLCYouTubeView(section: section)
        }
    }
}

extension View {
    /// Puts the app model and every store in the environment; the shell
    /// does it once, each #Preview does it with MacLCDemoBackend.makeApp().
    public func maclcEnvironment(_ app: MacLCAppModel) -> some View {
        environment(app)
            .environment(app.watch)
            .environment(app.youtube)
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
            .environment(app.addons)
    }

    /// An inspector on macOS and iPadOS (a sheet on iPhone, as the system
    /// does); a sheet on visionOS, which has no inspector.
    @ViewBuilder
    public func maclcInspector<Content: View>(isPresented: Binding<Bool>,
                                              @ViewBuilder content: @escaping () -> Content) -> some View {
        // The content brings no NavigationStack: on visionOS (a sheet) and iOS
        // (a sheet on compact width) one gives its title and toolbar a bar.
        #if os(visionOS)
        sheet(isPresented: isPresented) { NavigationStack { content().maclcInspectorDone(isPresented) } }
        #elseif os(iOS)
        inspector(isPresented: isPresented) { NavigationStack { content().maclcInspectorDone(isPresented) } }
        #else
        inspector(isPresented: isPresented, content: content)
        #endif
    }

    #if !os(macOS)
    /// As a sheet the inspector has no other way to close than a swipe.
    fileprivate func maclcInspectorDone(_ isPresented: Binding<Bool>) -> some View {
        toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { isPresented.wrappedValue = false }
            }
        }
    }
    #endif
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

/// Presents MacLCAppModel.prompt: the questions context menus ask.
struct MacLCPromptHost: ViewModifier {
    @Bindable var app: MacLCAppModel
    @State private var playlistName = ""

    private func isShowing(_ match: @escaping (MacLCPrompt) -> Bool) -> Binding<Bool> {
        Binding(get: { app.prompt.map(match) ?? false }, set: { if !$0 { app.prompt = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert("New Playlist", isPresented: isShowing { if case .newPlaylist = $0 { true } else { false } }) {
                TextField("Playlist name", text: $playlistName)
                Button("Create") {
                    let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if case .newPlaylist(let items, _) = app.prompt, !name.isEmpty {
                        app.library.createPlaylist(named: name, with: items)
                    }
                    app.prompt = nil
                }
                Button("Cancel", role: .cancel) { app.prompt = nil }
            }
            .confirmationDialog(deleteTitle, isPresented: isShowing { if case .delete = $0 { true } else { false } },
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if case .delete(let items) = app.prompt { app.library.delete(items) }
                    app.prompt = nil
                }
                Button("Cancel", role: .cancel) { app.prompt = nil }
            } message: {
                Text("Files on this device are moved to the Trash where there is one.")
            }
            .sheet(isPresented: isShowing { if case .info = $0 { true } else { false } }) {
                if case .info(let item) = app.prompt {
                    NavigationStack { MacLCMediaInfoView(item: item) }
                }
            }
            .onChange(of: app.prompt?.id) {
                if case .newPlaylist(_, let suggested) = app.prompt { playlistName = suggested }
            }
    }

    private var deleteTitle: String {
        guard case .delete(let items) = app.prompt else { return "" }
        return items.count == 1 ? String(localized: "Delete “\(items[0].title)”?") : String(localized: "Delete \(items.count) items?")
    }
}
