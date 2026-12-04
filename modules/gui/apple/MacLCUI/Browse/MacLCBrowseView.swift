/*****************************************************************************
 * MacLCBrowseView.swift: local and network browsing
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

/* Replaces VLCLibraryMediaSourceViewController, VLCMediaSourceBaseDataSource,
 * VLCMediaSourceDataSource, VLCLibraryMediaSourceViewNavigationStack and
 * VLCConnectToServerDialog. Shows grouped locations (On This Device, Discs,
 * Network Shares, Services, Bookmarks), navigates folders asynchronously via
 * BrowseStore.children(of:) with loading/error/empty states, a floating glass
 * breadcrumb bar, grid/list mode switching, bookmarks, and Add to Media
 * Library. */

import Foundation
import SwiftUI

public struct MacLCBrowseView: View {
    private enum FolderLoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    private struct LoadKey: Equatable {
        var location: BrowseLocation?
        var trigger: Int
    }

    @Environment(MacLCAppModel.self) private var app
    @Environment(BrowseStore.self) private var browse
    @Environment(LibraryStore.self) private var library
    @Environment(PlayQueueStore.self) private var queue

    @AppStorage("MacLCBrowseViewMode") private var viewMode: MacLCViewMode = .grid

    @State private var path: [BrowseLocation] = []
    @State private var folderItems: [MediaItem] = []
    @State private var loadState: FolderLoadState = .idle
    @State private var reloadTrigger = 0

    @State private var showOpenMedia = false
    @State private var openMediaInitialTab: MacLCOpenMediaView.Tab = .file
    @State private var showConnectAlert = false
    @State private var serverAddress = ""
    @State private var showAddBookmarkAlert = false
    @State private var bookmarkAddress = ""
    @State private var bookmarkName = ""

    public init() {}

    public var body: some View {
        Group {
            if let currentLocation = path.last {
                folderContent(for: currentLocation)
            } else {
                homeContent
            }
        }
        .navigationTitle(path.last?.name ?? "Browse")
        .safeAreaInset(edge: .top, spacing: 0) {
            if !path.isEmpty {
                MacLCBrowseBreadcrumbBar(
                    path: path,
                    isLoading: loadState == .loading,
                    onHome: { withAnimation { path = [] } },
                    onSelectSegment: { index in
                        withAnimation { path = Array(path.prefix(index + 1)) }
                    }
                )
            }
        }
        .toolbar { browseToolbar }
        .task(id: LoadKey(location: path.last, trigger: reloadTrigger)) {
            await loadCurrentFolder()
        }
        .sheet(isPresented: $showOpenMedia) {
            MacLCOpenMediaView(initialTab: openMediaInitialTab)
        }
        .alert("Connect to Server", isPresented: $showConnectAlert) {
            TextField("smb://server.local/share", text: $serverAddress)
                #if !os(macOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            Button("Connect") { connectToEnteredServer() }
                .disabled(validatedServerURL(serverAddress) == nil)
            Button("Cancel", role: .cancel) { serverAddress = "" }
        } message: {
            Text("Enter a server URL (SMB, WebDAV, FTP, SFTP, or NFS) to browse.")
        }
        .alert("Add Bookmark", isPresented: $showAddBookmarkAlert) {
            TextField("Name", text: $bookmarkName)
            TextField("URL or path", text: $bookmarkAddress)
                #if !os(macOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            Button("Add") { addEnteredBookmark() }
                .disabled(validatedBookmarkURL(bookmarkAddress) == nil)
            Button("Cancel", role: .cancel) {
                bookmarkAddress = ""
                bookmarkName = ""
            }
        } message: {
            Text("Save a network share or folder to Bookmarks.")
        }
    }

    // MARK: - Home (Locations)

    @ViewBuilder
    private var homeContent: some View {
        let grouped = groupedLocations
        if browse.locations.isEmpty {
            ContentUnavailableView {
                Label("No Locations", systemImage: "folder")
            } description: {
                Text("Connect to a server or open media files to start browsing.")
            } actions: {
                Button("Open Media…") {
                    openMediaInitialTab = .file
                    showOpenMedia = true
                }
                .maclcGlassButton(prominent: true)
            }
        } else if grouped.isEmpty {
            ContentUnavailableView.search(text: app.searchText)
        } else if viewMode == .grid {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Folders, drives and network shares")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, MacLCMetrics.sideInset)

                    ForEach(grouped, id: \.kind) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(section.kind.sectionTitle)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, MacLCMetrics.sideInset)

                            MacLCMediaGrid(section.locations, minWidth: 220) { location in
                                MacLCBrowseLocationCard(location: location) {
                                    openLocation(location)
                                }
                                .contextMenu {
                                    MacLCBrowseLocationMenu(location: location) {
                                        openLocation(location)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .refreshable { reloadTrigger += 1 }
        } else {
            List {
                ForEach(grouped, id: \.kind) { section in
                    Section(section.kind.sectionTitle) {
                        ForEach(section.locations) { location in
                            MacLCBrowseLocationRow(location: location) {
                                openLocation(location)
                            }
                            .contextMenu {
                                MacLCBrowseLocationMenu(location: location) {
                                    openLocation(location)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                locationSwipeActions(for: location)
                            }
                        }
                    }
                }
            }
            .refreshable { reloadTrigger += 1 }
        }
    }

    // MARK: - Folder Contents

    @ViewBuilder
    private func folderContent(for location: BrowseLocation) -> some View {
        switch loadState {
        case .idle:
            ProgressView("Loading…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loading where folderItems.isEmpty:
            ProgressView("Loading…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("Unable to Open Location", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") {
                    reloadTrigger += 1
                }
                .maclcGlassButton(prominent: true)
            }
        default:
            let displayed = filteredFolderItems
            if folderItems.isEmpty {
                ContentUnavailableView("This Folder Is Empty",
                                       systemImage: "folder",
                                       description: Text("No playable media or subfolders were found here."))
            } else if displayed.isEmpty {
                ContentUnavailableView.search(text: app.searchText)
            } else if viewMode == .grid {
                ScrollView {
                    MacLCMediaGrid(displayed, minWidth: 180) { item in
                        if item.kind == .folder {
                            MacLCBrowseFolderCard(item: item) {
                                openFolderItem(item, inside: location)
                            }
                            .contextMenu {
                                MacLCBrowseFolderMenu(item: item) {
                                    openFolderItem(item, inside: location)
                                }
                            }
                        } else {
                            MacLCMediaCard(item: item, context: playableSiblings)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .refreshable {
                    await loadCurrentFolder()
                }
            } else {
                List {
                    ForEach(displayed) { item in
                        if item.kind == .folder {
                            Button {
                                openFolderItem(item, inside: location)
                            } label: {
                                MacLCMediaRow(item: item)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                MacLCBrowseFolderMenu(item: item) {
                                    openFolderItem(item, inside: location)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                folderSwipeActions(for: item)
                            }
                        } else {
                            Button {
                                playFileItem(item)
                            } label: {
                                MacLCMediaRow(item: item)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                MacLCMediaMenu(items: [item])
                            }
                            .swipeActions(edge: .trailing) {
                                Button {
                                    queue.enqueue([item], next: true)
                                } label: {
                                    Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                                }
                            }
                        }
                    }
                }
                .refreshable {
                    await loadCurrentFolder()
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var browseToolbar: some ToolbarContent {
        if let current = path.last {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation {
                        _ = path.popLast()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .maclcHitTarget()
                }
                .accessibilityLabel("Back")
                .keyboardShortcut("[", modifiers: .command)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                bookmarkToolbarButton(for: current)
                if let url = current.url, url.isFileURL {
                    let alreadyAdded = library.folders.contains(url)
                    Button {
                        library.addFolder(url)
                    } label: {
                        Image(systemName: alreadyAdded ? "checkmark.circle" : "folder.badge.plus")
                            .maclcHitTarget()
                    }
                    .disabled(alreadyAdded)
                    .accessibilityLabel(alreadyAdded ? "Added to Media Library" : "Add to Media Library")
                    .help(alreadyAdded ? "Added to Media Library" : "Add to Media Library")
                }
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Picker("View Mode", selection: $viewMode) {
                ForEach(MacLCViewMode.allCases, id: \.self) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Menu {
                Button {
                    openMediaInitialTab = .file
                    showOpenMedia = true
                } label: {
                    Label("Open File…", systemImage: "doc")
                }
                Button {
                    openMediaInitialTab = .network
                    showOpenMedia = true
                } label: {
                    Label("Open Network URL…", systemImage: "network")
                }
                #if os(macOS)
                Button {
                    openMediaInitialTab = .disc
                    showOpenMedia = true
                } label: {
                    Label("Open Disc…", systemImage: "opticaldisc")
                }
                Button {
                    openMediaInitialTab = .capture
                    showOpenMedia = true
                } label: {
                    Label("Open Capture Device…", systemImage: "video")
                }
                #endif
                Divider()
                Button {
                    showConnectAlert = true
                } label: {
                    Label("Connect to Server…", systemImage: "server.rack")
                }
                Button {
                    if let current = path.last, let url = current.url {
                        bookmarkName = current.name
                        bookmarkAddress = url.absoluteString
                    }
                    showAddBookmarkAlert = true
                } label: {
                    Label("Add Bookmark…", systemImage: "bookmark")
                }
            } label: {
                Image(systemName: "plus")
                    .maclcHitTarget()
            }
            .accessibilityLabel("Open or connect")
        }
    }

    @ViewBuilder
    private func bookmarkToolbarButton(for location: BrowseLocation) -> some View {
        let existing = existingBookmark(for: location)
        Button {
            if let existing {
                browse.removeBookmark(existing)
            } else if let url = location.url {
                browse.addBookmark(url, name: location.name)
            }
        } label: {
            Image(systemName: existing == nil ? "bookmark" : "bookmark.fill")
                .maclcHitTarget()
        }
        .disabled(existing == nil && location.url == nil)
        .accessibilityLabel(existing == nil ? "Add bookmark" : "Remove bookmark")
        .help(existing == nil ? "Add Bookmark" : "Remove Bookmark")
    }

    // MARK: - Swipe Actions

    @ViewBuilder
    private func locationSwipeActions(for location: BrowseLocation) -> some View {
        if location.kind == .bookmark {
            Button(role: .destructive) {
                browse.removeBookmark(location)
            } label: {
                Label("Remove Bookmark", systemImage: "bookmark.slash")
            }
        } else if let url = location.url {
            if let existing = existingBookmark(for: url) {
                Button(role: .destructive) {
                    browse.removeBookmark(existing)
                } label: {
                    Label("Remove Bookmark", systemImage: "bookmark.slash")
                }
            } else {
                Button {
                    browse.addBookmark(url, name: location.name)
                } label: {
                    Label("Bookmark", systemImage: "bookmark")
                }
            }
        }
    }

    @ViewBuilder
    private func folderSwipeActions(for item: MediaItem) -> some View {
        if let url = item.url {
            if let existing = existingBookmark(for: url) {
                Button(role: .destructive) {
                    browse.removeBookmark(existing)
                } label: {
                    Label("Remove Bookmark", systemImage: "bookmark.slash")
                }
            } else {
                Button {
                    browse.addBookmark(url, name: item.title)
                } label: {
                    Label("Bookmark", systemImage: "bookmark")
                }
            }
            if url.isFileURL && !library.folders.contains(url) {
                Button {
                    library.addFolder(url)
                } label: {
                    Label("Add to Library", systemImage: "folder.badge.plus")
                }
            }
        }
    }

    // MARK: - Data & Actions

    private var groupedLocations: [(kind: BrowseLocation.Kind, locations: [BrowseLocation])] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty
            ? browse.locations
            : browse.locations.filter {
                $0.name.localizedStandardContains(query) ||
                $0.kindSubtitle.localizedStandardContains(query)
            }

        return BrowseLocation.Kind.sectionOrder.compactMap { kind in
            let matches = filtered.filter { $0.kind == kind }
            return matches.isEmpty ? nil : (kind, matches)
        }
    }

    private var filteredFolderItems: [MediaItem] {
        let query = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return folderItems }
        return folderItems.filter {
            $0.title.localizedStandardContains(query) ||
            ($0.subtitle?.localizedStandardContains(query) ?? false)
        }
    }

    private var playableSiblings: [MediaItem] {
        filteredFolderItems.filter { $0.kind != .folder }
    }

    private func loadCurrentFolder() async {
        guard let location = path.last else {
            folderItems = []
            loadState = .idle
            return
        }
        loadState = .loading
        do {
            let children = try await browse.children(of: location)
            guard !Task.isCancelled else { return }
            folderItems = children
            loadState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            folderItems = []
            loadState = .failed(error.localizedDescription)
        }
    }

    private func openLocation(_ location: BrowseLocation) {
        withAnimation {
            path = [location]
        }
    }

    private func openFolderItem(_ item: MediaItem, inside parent: BrowseLocation) {
        let next = BrowseLocation(
            id: item.url?.absoluteString ?? item.id,
            kind: parent.kind,
            name: item.title,
            url: item.url,
            symbol: "folder"
        )
        withAnimation {
            path.append(next)
        }
    }

    private func playFileItem(_ item: MediaItem) {
        let siblings = playableSiblings
        let index = siblings.firstIndex(of: item) ?? 0
        app.play(siblings.isEmpty ? [item] : siblings, startAt: index)
    }

    private func existingBookmark(for location: BrowseLocation) -> BrowseLocation? {
        if location.kind == .bookmark { return location }
        return existingBookmark(for: location.url)
    }

    private func existingBookmark(for url: URL?) -> BrowseLocation? {
        guard let url else { return nil }
        return browse.locations.first { $0.kind == .bookmark && $0.url == url }
    }

    private func validatedServerURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme, !scheme.isEmpty,
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    private func validatedBookmarkURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else {
            return nil
        }
        return url
    }

    private func connectToEnteredServer() {
        guard let url = validatedServerURL(serverAddress) else { return }
        let location = BrowseLocation(
            id: url.absoluteString,
            kind: .network,
            name: url.host ?? url.absoluteString,
            url: url,
            symbol: "server.rack"
        )
        serverAddress = ""
        openLocation(location)
    }

    private func addEnteredBookmark() {
        guard let url = validatedBookmarkURL(bookmarkAddress) else { return }
        let trimmedName = bookmarkName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty
            ? (url.lastPathComponent.isEmpty ? (url.host ?? url.absoluteString) : url.lastPathComponent)
            : trimmedName
        browse.addBookmark(url, name: resolvedName)
        bookmarkAddress = ""
        bookmarkName = ""
    }
}

#Preview("Browse") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCBrowseView()
    }
    .maclcEnvironment(app)
}
