/*****************************************************************************
 * MacLCPortableBackends.swift: library, browse and settings without the core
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

/* The iOS, iPadOS and visionOS app has no media library module: its library
 * is the media files found in the app's Documents folder (filled through the
 * Files app and file sharing) and in folders the user added (kept as
 * security-scoped bookmarks); Browse walks the file system; settings live in
 * UserDefaults and reach libvlc as options at start-up.
 * shortcut: files only, no metadata parsing, artwork or show grouping; move
 * to the core's media library once libvlc's medialibrary builds for iOS. */

import Foundation
import UniformTypeIdentifiers

public final class MacLCFileLibraryBackend: LibraryBackend, BrowseBackend {
    weak var library: LibraryStore?
    weak var browse: BrowseStore?
    private let defaults: UserDefaults
    private let foldersKey = "MacLCLibraryFolders"
    private let favoritesKey = "MacLCFavorites"
    private let playlistsKey = "MacLCPlaylists"   // [id: [title, item ids...]]
    private let documents: URL

    public init(defaults: UserDefaults = .standard,
                documents: URL = URL.documentsDirectory) {
        self.defaults = defaults
        self.documents = documents
    }

    // MARK: Folders

    private var bookmarkedFolders: [URL] {
        (defaults.array(forKey: foldersKey) as? [Data] ?? []).compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: Self.bookmarkResolution, bookmarkDataIsStale: &stale)
        }
    }

    #if os(macOS)
    private static let bookmarkCreation: URL.BookmarkCreationOptions = [.withSecurityScope]
    private static let bookmarkResolution: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private static let bookmarkCreation: URL.BookmarkCreationOptions = []
    private static let bookmarkResolution: URL.BookmarkResolutionOptions = []
    #endif

    public static func kind(of url: URL) -> MediaKind? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        // Containers the system does not type as media.
        return ["mkv", "webm", "ogm", "ts", "m2ts", "vob", "flv", "rmvb"].contains(url.pathExtension.lowercased()) ? .video : nil
    }

    static func item(for url: URL, favorites: Set<String>) -> MediaItem? {
        guard let kind = kind(of: url) else { return nil }
        let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        return MediaItem(id: url.absoluteString, title: url.deletingPathExtension().lastPathComponent,
                         subtitle: url.deletingLastPathComponent().lastPathComponent, url: url, kind: kind,
                         addedDate: values?.addedToDirectoryDate ?? values?.creationDate,
                         isFavorite: favorites.contains(url.absoluteString))
    }

    private func scan(_ folder: URL) -> [MediaItem] {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let favorites = Set(defaults.stringArray(forKey: favoritesKey) ?? [])
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        return walker.compactMap { ($0 as? URL).flatMap { Self.item(for: $0, favorites: favorites) } }
    }

    // MARK: LibraryBackend

    public func attach(_ store: LibraryStore) { library = store; refresh() }

    public func refresh() {
        guard let library else { return }
        library.isScanning = true
        let all = ([documents] + bookmarkedFolders).flatMap(scan)
        let byDate = all.sorted { ($0.addedDate ?? .distantPast) > ($1.addedDate ?? .distantPast) }
        library.videos = all.filter { $0.kind == .video }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        library.songs = all.filter { $0.kind == .audio }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        library.recentVideos = Array(byDate.filter { $0.kind == .video }.prefix(12))
        library.recentSongs = Array(byDate.filter { $0.kind == .audio }.prefix(12))
        // Folders stand in for albums until metadata is parsed.
        library.albums = Dictionary(grouping: library.songs) { $0.subtitle ?? "" }.map { name, items in
            MediaGroup(id: "folder:\(name)", kind: .album, title: name, itemCount: items.count)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        library.playlists = playlists.map { id, entry in
            MediaGroup(id: id, kind: .playlist, title: entry.first ?? "", itemCount: entry.count - 1)
        }.sorted { $0.title < $1.title }
        library.folders = [documents] + bookmarkedFolders
        library.isScanning = false
    }

    public func items(in group: MediaGroup) async -> [MediaItem] {
        guard let library else { return [] }
        let everything = library.videos + library.songs
        switch group.kind {
        case .playlist:
            let ids = playlists[group.id]?.dropFirst() ?? []
            return ids.compactMap { id in everything.first { $0.id == id } }
        default:
            return everything.filter { "folder:\($0.subtitle ?? "")" == group.id }
        }
    }

    public func addFolder(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: Self.bookmarkCreation) else { return }
        defaults.set((defaults.array(forKey: foldersKey) as? [Data] ?? []) + [data], forKey: foldersKey)
        refresh()
    }

    public func removeFolder(_ url: URL) {
        let kept = (defaults.array(forKey: foldersKey) as? [Data] ?? []).filter { data in
            var stale = false
            return (try? URL(resolvingBookmarkData: data, options: Self.bookmarkResolution, bookmarkDataIsStale: &stale)) != url
        }
        defaults.set(kept, forKey: foldersKey)
        refresh()
    }

    public func setFavorite(_ item: MediaItem, _ favorite: Bool) {
        var set = Set(defaults.stringArray(forKey: favoritesKey) ?? [])
        if favorite { set.insert(item.id) } else { set.remove(item.id) }
        defaults.set(Array(set), forKey: favoritesKey)
        refresh()
    }

    /// Moves files to the Trash where there is one, deletes them otherwise
    /// (iOS: only files inside the app's own Documents folder can go).
    public func delete(_ items: [MediaItem]) {
        for url in items.compactMap(\.url) where url.isFileURL {
            #if os(macOS)
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            #else
            if url.path.hasPrefix(documents.path) { try? FileManager.default.removeItem(at: url) }
            #endif
        }
        refresh()
    }

    public func markWatched(_ item: MediaItem, _ watched: Bool) {}

    private var playlists: [String: [String]] {
        get { defaults.dictionary(forKey: playlistsKey) as? [String: [String]] ?? [:] }
        set { defaults.set(newValue, forKey: playlistsKey) }
    }
    public func createPlaylist(named name: String, with items: [MediaItem]) {
        playlists["playlist:\(UUID().uuidString)"] = [name] + items.map(\.id)
        refresh()
    }
    public func add(_ items: [MediaItem], toPlaylist playlist: MediaGroup) {
        playlists[playlist.id, default: [playlist.title]] += items.map(\.id)
        refresh()
    }
    public func rename(_ group: MediaGroup, to name: String) {
        guard var entry = playlists[group.id], !entry.isEmpty else { return }
        entry[0] = name
        playlists[group.id] = entry
        refresh()
    }
    public func delete(_ group: MediaGroup) { playlists[group.id] = nil; refresh() }

    // MARK: BrowseBackend

    public func attach(_ store: BrowseStore) {
        browse = store
        store.locations = [BrowseLocation(id: "documents", kind: .local, name: "On This Device", url: documents,
                                          symbol: "internaldrive")]
            + bookmarkedFolders.map { BrowseLocation(id: $0.absoluteString, kind: .bookmark, name: $0.lastPathComponent,
                                                     url: $0, symbol: "folder") }
    }

    public func children(of location: BrowseLocation) async throws -> [MediaItem] {
        guard let url = location.url else { return [] }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let favorites = Set(defaults.stringArray(forKey: favoritesKey) ?? [])
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                           options: [.skipsHiddenFiles])
            .compactMap { child in
                if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    return MediaItem(id: child.absoluteString, title: child.lastPathComponent, url: child, kind: .folder)
                }
                return Self.item(for: child, favorites: favorites)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func addBookmark(_ url: URL, name: String) {
        addFolder(url)
        if let browse { attach(browse) }
    }
    public func removeBookmark(_ location: BrowseLocation) {
        if let url = location.url { removeFolder(url) }
        if let browse { attach(browse) }
    }
}

/// Settings in UserDefaults under "MacLCOption.<core option name>".
public final class MacLCDefaultsSettingsBackend: SettingsBackend {
    private let defaults: UserDefaults
    private let catalog: [SettingSection]
    private let factory: [String: SettingValue]
    public init(sections: [SettingSection], defaultValues: [String: SettingValue] = [:],
                defaults: UserDefaults = .standard) {
        catalog = sections
        factory = defaultValues
        self.defaults = defaults
    }
    public func sections() -> [SettingSection] { catalog }
    public func value(for id: String) -> SettingValue? {
        switch defaults.object(forKey: "MacLCOption." + id) {
        case let v as Bool: .bool(v)
        case let v as Int: .int(v)
        case let v as Double: .double(v)
        case let v as String: .string(v)
        default: factory[id]
        }
    }
    public func setValue(_ value: SettingValue, for id: String) {
        let key = "MacLCOption." + id
        switch value {
        case .bool(let v): defaults.set(v, forKey: key)
        case .int(let v): defaults.set(v, forKey: key)
        case .double(let v): defaults.set(v, forKey: key)
        case .string(let v): defaults.set(v, forKey: key)
        }
    }
    public func resetAll() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("MacLCOption.") {
            defaults.removeObject(forKey: key)
        }
    }
    /// Options whose catalog id is "<list>-<module>": a switch that adds the
    /// module to the core's list option (as VLCSimplePrefsController does).
    static let moduleLists = ["audio-filter", "video-filter", "sub-source", "control", "extraintf"]

    /// libvlc_new arguments for the values the user changed: "--name=value",
    /// "--name" / "--no-name" for switches, module-list switches folded into
    /// "--list=a:b". Interface-only keys (capitals, macosx-*) never reach the core.
    public func coreArguments() -> [String] {
        var lists: [String: [String]] = [:]
        var arguments: [String] = []
        let stored = defaults.dictionaryRepresentation()
        for key in stored.keys.sorted() where key.hasPrefix("MacLCOption.") {
            let name = String(key.dropFirst("MacLCOption.".count))
            guard name.range(of: "^[a-z0-9][a-z0-9-]*$", options: .regularExpression) != nil,
                  !name.hasPrefix("macosx") else { continue }
            let value = stored[key]!
            if let list = Self.moduleLists.first(where: { name.hasPrefix($0 + "-") }), let on = value as? Bool {
                if on { lists[list, default: []].append(String(name.dropFirst(list.count + 1))) }
                continue
            }
            switch value {
            case let v as Bool: arguments.append(v ? "--\(name)" : "--no-\(name)")
            default: arguments.append("--\(name)=\(value)")
            }
        }
        return arguments + lists.keys.sorted().map { "--\($0)=\(lists[$0]!.joined(separator: ":"))" }
    }
}
