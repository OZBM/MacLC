/*****************************************************************************
 * MacLCLibraryLocation.swift: user-chosen root folder for movies and shows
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

/* Holds the folder where MacLC stores and organizes movies and TV shows
 * (<root>/Movies/<Title> (<Year>) and <root>/TV Shows/<Show>/Season 01).
 * Persisted as a bookmark in UserDefaults ("MacLCLibraryLocationBookmark")
 * and mirrored as a plain path ("MacLCLibraryLocationPath") for Objective-C. */

import Foundation
import Observation

@objc(MacLCLibraryLocation)
@Observable
public final class MacLCLibraryLocation: NSObject {
    nonisolated public enum Kind: Hashable, Sendable {
        case movie
        case episode(show: String)
    }

    @objc public static let shared = MacLCLibraryLocation()

    nonisolated public static let bookmarkKey = "MacLCLibraryLocationBookmark"
    nonisolated public static let pathKey = "MacLCLibraryLocationPath"
    nonisolated public static let moviesFolderName = "Movies"
    nonisolated public static let showsFolderName = "TV Shows"

    public private(set) var url: URL?

    public var needsSetup: Bool { url == nil }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private nonisolated(unsafe) var activeScopedURL: URL?
    @ObservationIgnored private var cachedStandardizedRootComponents: [String]?
    @ObservationIgnored private var cachedResolvedRootComponents: [String]?
    @ObservationIgnored private var kindCache: [URL: Kind?] = [:]
    @ObservationIgnored private var underShowsCache: [URL: Bool] = [:]

    #if os(macOS)
    private static let bookmarkCreation: URL.BookmarkCreationOptions = [.withSecurityScope]
    private static let bookmarkResolution: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private static let bookmarkCreation: URL.BookmarkCreationOptions = []
    private static let bookmarkResolution: URL.BookmarkResolutionOptions = []
    #endif

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        restoreSavedLocation()
    }

    deinit {
        activeScopedURL?.stopAccessingSecurityScopedResource()
    }

    private func restoreSavedLocation() {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return }
        var isStale = false
        guard let resolved = try? URL(
            resolvingBookmarkData: data,
            options: Self.bookmarkResolution,
            bookmarkDataIsStale: &isStale
        ) else {
            return
        }

        if resolved.startAccessingSecurityScopedResource() {
            activeScopedURL = resolved
        }
        url = resolved
        updateCachedRootComponents(for: resolved)
        defaults.set(Self.cleanPath(resolved), forKey: Self.pathKey)

        if isStale, let refreshed = try? resolved.bookmarkData(options: Self.bookmarkCreation) {
            defaults.set(refreshed, forKey: Self.bookmarkKey)
        }
    }

    /// Saves the chosen folder as the library root and creates "Movies" and "TV Shows" inside it.
    public func choose(_ url: URL) throws {
        let didStartScope = url.startAccessingSecurityScopedResource()
        var adoptedScope = false
        defer {
            if didStartScope && !adoptedScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        try fileManager.createDirectory(
            at: url.appending(path: Self.moviesFolderName, directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: url.appending(path: Self.showsFolderName, directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )

        let bookmarkData = try url.bookmarkData(options: Self.bookmarkCreation)
        defaults.set(bookmarkData, forKey: Self.bookmarkKey)
        defaults.set(Self.cleanPath(url), forKey: Self.pathKey)

        activeScopedURL?.stopAccessingSecurityScopedResource()
        activeScopedURL = didStartScope ? url : nil
        adoptedScope = true
        self.url = url
        updateCachedRootComponents(for: url)
    }

    private func updateCachedRootComponents(for root: URL?) {
        kindCache.removeAll(keepingCapacity: true)
        underShowsCache.removeAll(keepingCapacity: true)
        guard let root, root.isFileURL else {
            cachedStandardizedRootComponents = nil
            cachedResolvedRootComponents = nil
            return
        }
        cachedStandardizedRootComponents = root.standardizedFileURL.pathComponents
        cachedResolvedRootComponents = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    }

    /// Folder for a movie: `<root>/Movies/<Title> (<Year>)`, omitting `(<Year>)` when no 4-digit year exists.
    public func movieFolder(title: String, year: String?) -> URL? {
        guard let root = url else { return nil }
        let cleanTitle = Self.sanitizedName(title)
        let folderName: String
        if let fourDigitYear = Self.fourDigitYear(from: year) {
            folderName = Self.sanitizedName("\(cleanTitle) (\(fourDigitYear))")
        } else {
            folderName = cleanTitle
        }
        return root
            .appending(path: Self.moviesFolderName, directoryHint: .isDirectory)
            .appending(path: folderName, directoryHint: .isDirectory)
    }

    /// Folder for a show episode: `<root>/TV Shows/<Show>/Season 01` (or `Specials` for season 0).
    public func episodeFolder(show: String, season: Int) -> URL? {
        guard let root = url else { return nil }
        let cleanShow = Self.sanitizedName(show)
        let seasonFolder = season <= 0 ? "Specials" : String(format: "Season %02d", season)
        return root
            .appending(path: Self.showsFolderName, directoryHint: .isDirectory)
            .appending(path: cleanShow, directoryHint: .isDirectory)
            .appending(path: seasonFolder, directoryHint: .isDirectory)
    }

    /// Destination folder path on `shared` for a torrent download (movie when season and episode are both 0).
    @objc public static func torrentFolderPath(
        forTitle title: String,
        year: String?,
        season: Int,
        episode: Int
    ) -> String? {
        shared.torrentFolderPath(forTitle: title, year: year, season: season, episode: episode)
    }

    public func torrentFolderPath(
        forTitle title: String,
        year: String?,
        season: Int,
        episode: Int
    ) -> String? {
        let folder = (season == 0 && episode == 0)
            ? movieFolder(title: title, year: year)
            : episodeFolder(show: title, season: season)
        return folder.map(Self.cleanPath)
    }

    /// Classifies a file URL by where it sits under the library root (`Movies/...` or `TV Shows/<Show>/...`).
    public func kind(of fileURL: URL) -> Kind? {
        guard let root = url, root.isFileURL, fileURL.isFileURL else { return nil }
        if let cached = kindCache[fileURL] {
            return cached
        }
        let result = computeKind(of: fileURL, root: root)
        if kindCache.count > 4096 {
            kindCache.removeAll(keepingCapacity: true)
        }
        kindCache[fileURL] = result
        return result
    }

    private func computeKind(of fileURL: URL, root: URL) -> Kind? {
        let stdRoot = cachedStandardizedRootComponents ?? root.standardizedFileURL.pathComponents
        let stdFile = fileURL.standardizedFileURL.pathComponents
        let relative: ArraySlice<String>
        if stdFile.count > stdRoot.count, stdFile.starts(with: stdRoot) {
            relative = stdFile.dropFirst(stdRoot.count)
        } else {
            let resolvedRoot = cachedResolvedRootComponents ?? root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            let resolvedFile = fileURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            guard resolvedFile.count > resolvedRoot.count,
                  resolvedFile.starts(with: resolvedRoot) else {
                return nil
            }
            relative = resolvedFile.dropFirst(resolvedRoot.count)
        }
        guard let topFolder = relative.first else { return nil }

        if topFolder == Self.moviesFolderName, relative.count >= 2 {
            return .movie
        }
        if topFolder == Self.showsFolderName, relative.count >= 3 {
            return .episode(show: relative[relative.index(after: relative.startIndex)])
        }
        return nil
    }

    /// Whether `fileURL` sits anywhere inside `<root>/TV Shows`.
    func isUnderTVShows(_ fileURL: URL) -> Bool {
        guard let root = url, root.isFileURL, fileURL.isFileURL else { return false }
        if let cached = underShowsCache[fileURL] {
            return cached
        }
        let stdShows = (cachedStandardizedRootComponents ?? root.standardizedFileURL.pathComponents) + [Self.showsFolderName]
        let stdFile = fileURL.standardizedFileURL.pathComponents
        let result: Bool
        if stdFile.count > stdShows.count, stdFile.starts(with: stdShows) {
            result = true
        } else {
            let resolvedShows = (cachedResolvedRootComponents ?? root.resolvingSymlinksInPath().standardizedFileURL.pathComponents) + [Self.showsFolderName]
            let resolvedFile = fileURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            result = resolvedFile.count > resolvedShows.count && resolvedFile.starts(with: resolvedShows)
        }
        if underShowsCache.count > 4096 {
            underShowsCache.removeAll(keepingCapacity: true)
        }
        underShowsCache[fileURL] = result
        return result
    }

    // MARK: - Helpers

    nonisolated public static func sanitizedName(_ raw: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        var replaced = String()
        replaced.reserveCapacity(raw.count)
        for ch in raw {
            replaced.append(forbidden.contains(ch) ? " " : ch)
        }

        // Collapse whitespace runs to a single space.
        let collapsed = replaced
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let trimChars = CharacterSet(charactersIn: " .")
        var trimmed = collapsed.trimmingCharacters(in: trimChars)

        if trimmed.count > 120 {
            trimmed = String(trimmed.prefix(120)).trimmingCharacters(in: trimChars)
        }

        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    nonisolated private static func cleanPath(_ url: URL) -> String {
        let raw = url.path(percentEncoded: false)
        return raw.count > 1 && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    nonisolated private static func fourDigitYear(from raw: String?) -> String? {
        guard let raw else { return nil }
        guard let range = raw.range(of: #"\d{4}"#, options: .regularExpression) else {
            return nil
        }
        return String(raw[range])
    }
}
