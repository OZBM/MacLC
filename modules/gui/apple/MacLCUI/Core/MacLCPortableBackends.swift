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
    private let browseBookmarksKey = "MacLCBrowseBookmarks"
    private let favoritesKey = "MacLCFavorites"
    private let playlistsKey = "MacLCPlaylists"   // [id: [title, item ids...]]
    private let documents: URL

    private nonisolated struct SavedBookmark: Codable, Sendable {
        var id: String
        var name: String
        var urlString: String
        var bookmarkData: Data?
    }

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

    nonisolated public static func kind(of url: URL) -> MediaKind? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        // Containers the system does not type as media.
        return ["mkv", "webm", "ogm", "ts", "m2ts", "vob", "flv", "rmvb"].contains(url.pathExtension.lowercased()) ? .video : nil
    }

    nonisolated static func item(for url: URL, favorites: Set<String>) -> MediaItem? {
        guard let kind = kind(of: url) else { return nil }
        let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        return MediaItem(id: url.absoluteString, title: url.deletingPathExtension().lastPathComponent,
                         subtitle: url.deletingLastPathComponent().lastPathComponent, url: url, kind: kind,
                         addedDate: values?.addedToDirectoryDate ?? values?.creationDate,
                         isFavorite: favorites.contains(url.absoluteString))
    }

    /// Walks the folders off the main actor: a large folder takes seconds.
    @concurrent nonisolated private static func scan(_ folders: [URL], favorites: Set<String>) async -> [MediaItem] {
        folders.flatMap { folder -> [MediaItem] in
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
            return walker.compactMap { ($0 as? URL).flatMap { item(for: $0, favorites: favorites) } }
        }
    }

    private var scanTask: Task<Void, Never>?

    // MARK: LibraryBackend

    public func attach(_ store: LibraryStore) { library = store; refresh() }

    public func refresh() {
        guard let library else { return }
        library.isScanning = true
        let folders = [documents] + bookmarkedFolders
        let favorites = Set(defaults.stringArray(forKey: favoritesKey) ?? [])
        scanTask?.cancel()
        scanTask = Task {
            let all = await Self.scan(folders, favorites: favorites)
            guard !Task.isCancelled else { return }
            publish(all, folders: folders, to: library)
        }
    }

    private func publish(_ all: [MediaItem], folders: [URL], to library: LibraryStore) {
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
        library.folders = folders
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
        guard !bookmarkedFolders.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }),
              let data = try? url.bookmarkData(options: Self.bookmarkCreation) else { return }
        defaults.set((defaults.array(forKey: foldersKey) as? [Data] ?? []) + [data], forKey: foldersKey)
        refresh()
    }

    public func removeFolder(_ url: URL) {
        // Bookmarks that no longer resolve go too: nothing else could remove them.
        let kept = (defaults.array(forKey: foldersKey) as? [Data] ?? []).filter { data in
            var stale = false
            guard let resolved = try? URL(resolvingBookmarkData: data, options: Self.bookmarkResolution,
                                          bookmarkDataIsStale: &stale) else { return false }
            return resolved.standardizedFileURL != url.standardizedFileURL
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
        let present = Set(playlists[playlist.id]?.dropFirst() ?? [])
        playlists[playlist.id, default: [playlist.title]] += items.map(\.id).filter { !present.contains($0) }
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

    private var savedBrowseBookmarks: [SavedBookmark] {
        get {
            defaults.data(forKey: browseBookmarksKey)
                .flatMap { try? JSONDecoder().decode([SavedBookmark].self, from: $0) } ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: browseBookmarksKey)
            }
        }
    }

    public func attach(_ store: BrowseStore) {
        browse = store
        var locations: [BrowseLocation] = [
            BrowseLocation(id: "documents", kind: .local, name: "On This Device", url: documents,
                           symbol: "internaldrive")
        ]
        var seenURLs = Set<String>()
        for saved in savedBrowseBookmarks {
            let resolvedURL: URL?
            if let data = saved.bookmarkData {
                var stale = false
                resolvedURL = (try? URL(resolvingBookmarkData: data, options: Self.bookmarkResolution,
                                        bookmarkDataIsStale: &stale)) ?? URL(string: saved.urlString)
            } else {
                resolvedURL = URL(string: saved.urlString)
            }
            guard let resolvedURL else { continue }
            seenURLs.insert(resolvedURL.standardizedFileURL.absoluteString)
            let symbol = resolvedURL.isFileURL ? "folder" : "server.rack"
            locations.append(BrowseLocation(id: saved.id, kind: .bookmark, name: saved.name,
                                            url: resolvedURL, symbol: symbol))
        }
        for folder in bookmarkedFolders where seenURLs.insert(folder.standardizedFileURL.absoluteString).inserted {
            locations.append(BrowseLocation(id: folder.absoluteString, kind: .bookmark,
                                            name: folder.lastPathComponent, url: folder, symbol: "folder"))
        }
        store.locations = locations
    }

    @concurrent nonisolated private static func listDirectory(_ url: URL, favorites: Set<String>) async throws -> [MediaItem] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                           options: [.skipsHiddenFiles])
            .compactMap { child in
                let values = try? child.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true && values?.isPackage != true {
                    return MediaItem(id: child.absoluteString, title: child.lastPathComponent, url: child, kind: .folder)
                }
                return Self.item(for: child, favorites: favorites)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func children(of location: BrowseLocation) async throws -> [MediaItem] {
        guard let url = location.url else { return [] }
        let favorites = Set(defaults.stringArray(forKey: favoritesKey) ?? [])
        return try await Self.listDirectory(url, favorites: favorites)
    }

    public func addBookmark(_ url: URL, name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty
            ? (url.lastPathComponent.isEmpty ? (url.host ?? url.absoluteString) : url.lastPathComponent)
            : trimmedName
        var list = savedBrowseBookmarks
        let canonical = url.standardizedFileURL.absoluteString
        list.removeAll { URL(string: $0.urlString)?.standardizedFileURL.absoluteString == canonical }
        var bookmarkData: Data?
        if url.isFileURL {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            bookmarkData = try? url.bookmarkData(options: Self.bookmarkCreation)
        }
        list.append(SavedBookmark(id: "bookmark:\(canonical)", name: resolvedName,
                                  urlString: url.absoluteString, bookmarkData: bookmarkData))
        savedBrowseBookmarks = list
        if let browse { attach(browse) }
    }

    public func removeBookmark(_ location: BrowseLocation) {
        let targetCanonical = location.url?.standardizedFileURL.absoluteString
        var list = savedBrowseBookmarks
        let before = list.count
        list.removeAll { saved in
            saved.id == location.id || (targetCanonical != nil && URL(string: saved.urlString)?.standardizedFileURL.absoluteString == targetCanonical)
        }
        if list.count != before {
            savedBrowseBookmarks = list
        } else if let url = location.url, url.isFileURL {
            removeFolder(url)
        }
        if let browse { attach(browse) }
    }
}

/// Settings in UserDefaults under "MacLCOption.<core option name>".
public final class MacLCDefaultsSettingsBackend: SettingsBackend {
    private let defaults: UserDefaults
    private let catalog: [SettingSection]
    private let factory: [String: SettingValue]
    private let kinds: [String: SettingDescriptor.Kind]
    public init(sections: [SettingSection], defaultValues: [String: SettingValue] = [:],
                defaults: UserDefaults = .standard) {
        catalog = sections
        factory = defaultValues
        self.defaults = defaults
        kinds = Dictionary(sections.flatMap(\.groups).flatMap(\.settings).map { ($0.id, $0.kind) },
                           uniquingKeysWith: { first, _ in first })
    }
    public func sections() -> [SettingSection] { catalog }
    public func value(for id: String) -> SettingValue? {
        guard let stored = defaults.object(forKey: "MacLCOption." + id) else { return factory[id] }
        return Self.value(stored, kind: kinds[id])
    }

    /// A stored property-list value read as its setting's kind: NSNumber 0 and
    /// 1 match Bool, Int and Double alike, so the kind decides, not the cast.
    private static func value(_ stored: Any, kind: SettingDescriptor.Kind?) -> SettingValue? {
        let number = stored as? NSNumber
        switch kind {
        case .toggle: return number.map { .bool($0.boolValue) }
        case .integer: return number.map { .int($0.intValue) }
        case .decimal: return number.map { .double($0.doubleValue) }
        case .text, .path, .choice, .hotkey: return (stored as? String).map { .string($0) } ?? number.map { .string($0.stringValue) }
        case nil:
            if let text = stored as? String { return .string(text) }
            guard let number else { return nil }
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            return CFNumberIsFloatType(number) ? .double(number.doubleValue) : .int(number.intValue)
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
                  !MacLCSettingsCatalog.isPluginOnly(name),
                  let value = Self.value(stored[key]!, kind: kinds[name]) else { continue }
            if let list = Self.moduleLists.first(where: { name.hasPrefix($0 + "-") }), case .bool(let on) = value {
                if on { lists[list, default: []].append(String(name.dropFirst(list.count + 1))) }
                continue
            }
            let scale = MacLCSettingsCatalog.coreScale[name]
            switch value {
            case .bool(let on): arguments.append(on ? "--\(name)" : "--no-\(name)")
            case .int(let number): arguments.append("--\(name)=\(scale.map { Int((Double(number) * $0).rounded()) } ?? number)")
            case .double(let number): arguments.append("--\(name)=\(number * (scale ?? 1))")
            case .string(let text): arguments.append("--\(name)=\(text)")
            }
        }
        return arguments + lists.keys.sorted().map { "--\($0)=\(lists[$0]!.joined(separator: ":"))" }
    }
}
