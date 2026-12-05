/*****************************************************************************
 * MacLCLibraryLocationTests.swift: tests for library root folders and paths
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
import Testing
@testable import MacLCUI

@Suite("MacLCLibraryLocation")
@MainActor
struct MacLCLibraryLocationTests {

    private func makeSandbox() throws -> (defaults: UserDefaults, suite: String, root: URL) {
        let suite = "MacLCLibraryLocationTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let root = FileManager.default.temporaryDirectory
            .appending(path: suite, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (defaults, suite, root)
    }

    private func cleanup(suite: String, root: URL, defaults: UserDefaults) {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    @Test("Starts needing setup and returns nil paths before choose")
    func initialEmptyState() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = MacLCLibraryLocation(defaults: defaults)
        #expect(location.url == nil)
        #expect(location.needsSetup)
        #expect(location.movieFolder(title: "Interstellar", year: "2014") == nil)
        #expect(location.episodeFolder(show: "Severance", season: 1) == nil)
        #expect(location.torrentFolderPath(forTitle: "Interstellar", year: "2014", season: 0, episode: 0) == nil)
        #expect(location.kind(of: root.appending(path: "Movies/Film.mkv")) == nil)
    }

    @Test("choose creates Movies and TV Shows and persists bookmark and path")
    func chooseCreatesTreeAndPersists() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = MacLCLibraryLocation(defaults: defaults)
        try location.choose(root)

        #expect(location.url?.standardizedFileURL == root.standardizedFileURL)
        #expect(!location.needsSetup)
        #expect(defaults.data(forKey: MacLCLibraryLocation.bookmarkKey) != nil)
        let savedPath = try #require(defaults.string(forKey: MacLCLibraryLocation.pathKey))
        #expect(!savedPath.hasSuffix("/"))
        #expect(URL(filePath: savedPath, directoryHint: .isDirectory).standardizedFileURL
                == root.standardizedFileURL)

        var isDir: ObjCBool = false
        let moviesExists = FileManager.default.fileExists(
            atPath: root.appending(path: "Movies").path(percentEncoded: false),
            isDirectory: &isDir
        )
        #expect(moviesExists && isDir.boolValue)

        isDir = false
        let showsExists = FileManager.default.fileExists(
            atPath: root.appending(path: "TV Shows").path(percentEncoded: false),
            isDirectory: &isDir
        )
        #expect(showsExists && isDir.boolValue)

        let restored = MacLCLibraryLocation(defaults: defaults)
        #expect(restored.url?.resolvingSymlinksInPath().standardizedFileURL
                == root.resolvingSymlinksInPath().standardizedFileURL)
        #expect(!restored.needsSetup)
    }

    @Test("movieFolder formats title and 4-digit year")
    func movieFolderNaming() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = try makeChosenLocation(defaults: defaults, root: root)

        let withYear = try #require(location.movieFolder(title: "Interstellar", year: "2014"))
        #expect(withYear.lastPathComponent == "Interstellar (2014)")
        #expect(withYear.deletingLastPathComponent().lastPathComponent == "Movies")

        let rangeYear = try #require(location.movieFolder(title: "The Series", year: "2019–2023"))
        #expect(rangeYear.lastPathComponent == "The Series (2019)")

        let noYear = try #require(location.movieFolder(title: "Inception", year: nil))
        #expect(noYear.lastPathComponent == "Inception")

        let emptyYear = try #require(location.movieFolder(title: "Inception", year: ""))
        #expect(emptyYear.lastPathComponent == "Inception")

        let nonYear = try #require(location.movieFolder(title: "Untitled Film", year: "TBA"))
        #expect(nonYear.lastPathComponent == "Untitled Film")
    }

    @Test("episodeFolder formats season folders and Specials")
    func episodeFolderNaming() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = try makeChosenLocation(defaults: defaults, root: root)

        let s1 = try #require(location.episodeFolder(show: "Severance", season: 1))
        #expect(s1.lastPathComponent == "Season 01")
        #expect(s1.deletingLastPathComponent().lastPathComponent == "Severance")
        #expect(s1.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "TV Shows")

        let s12 = try #require(location.episodeFolder(show: "Severance", season: 12))
        #expect(s12.lastPathComponent == "Season 12")

        let specials = try #require(location.episodeFolder(show: "Severance", season: 0))
        #expect(specials.lastPathComponent == "Specials")
    }

    @Test("torrentFolderPath routes movies and episodes")
    func torrentFolderRouting() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = try makeChosenLocation(defaults: defaults, root: root)

        let moviePath = try #require(location.torrentFolderPath(forTitle: "Dune", year: "2021", season: 0, episode: 0))
        #expect(moviePath.hasSuffix("/Movies/Dune (2021)"))

        let episodePath = try #require(location.torrentFolderPath(forTitle: "Severance", year: "2022", season: 1, episode: 3))
        #expect(episodePath.hasSuffix("/TV Shows/Severance/Season 01"))

        let specialEpisodePath = try #require(location.torrentFolderPath(forTitle: "Severance", year: nil, season: 0, episode: 1))
        #expect(specialEpisodePath.hasSuffix("/TV Shows/Severance/Specials"))
    }

    @Test("sanitizedName replaces forbidden characters, collapses spaces, trims and caps length")
    func nameSanitising() {
        #expect(MacLCLibraryLocation.sanitizedName(#"Spider-Man: Across/the\Verse?*"<>|"#)
                == "Spider-Man Across the Verse")
        #expect(MacLCLibraryLocation.sanitizedName("  ..My   Movie..  ") == "My Movie")
        #expect(MacLCLibraryLocation.sanitizedName("") == "Untitled")
        #expect(MacLCLibraryLocation.sanitizedName("...") == "Untitled")
        #expect(MacLCLibraryLocation.sanitizedName("   :::/\\   ") == "Untitled")

        let longTitle = String(repeating: "A", count: 150)
        let cleanLong = MacLCLibraryLocation.sanitizedName(longTitle)
        #expect(cleanLong.count == 120)

        let boundaryDot = String(repeating: "B", count: 118) + ". CD"
        let cleanBoundary = MacLCLibraryLocation.sanitizedName(boundaryDot)
        #expect(cleanBoundary.count <= 120)
        #expect(!cleanBoundary.hasSuffix("."))
        #expect(!cleanBoundary.hasSuffix(" "))
    }

    @Test("kind(of:) classifies files under Movies and TV Shows")
    func kindClassification() throws {
        let (defaults, suite, root) = try makeSandbox()
        defer { cleanup(suite: suite, root: root, defaults: defaults) }

        let location = try makeChosenLocation(defaults: defaults, root: root)

        let movieNested = root.appending(path: "Movies/Interstellar (2014)/Interstellar.mkv")
        let movieDirect = root.appending(path: "Movies/Inception.mkv")
        let episodeSeason = root.appending(path: "TV Shows/Severance/Season 01/S01E01.mkv")
        let episodeDirect = root.appending(path: "TV Shows/Severance/S01E01.mkv")
        let outside = FileManager.default.temporaryDirectory.appending(path: "Other/Movie.mkv")
        let otherFolder = root.appending(path: "Other/Clip.mkv")
        let moviesFolderItself = root.appending(path: "Movies")
        let showsFolderItself = root.appending(path: "TV Shows")
        let showRootWithoutEpisode = root.appending(path: "TV Shows/Severance")

        #expect(location.kind(of: movieNested) == .movie)
        #expect(location.kind(of: movieDirect) == .movie)
        #expect(location.kind(of: episodeSeason) == .episode(show: "Severance"))
        #expect(location.kind(of: episodeDirect) == .episode(show: "Severance"))
        #expect(location.kind(of: outside) == nil)
        #expect(location.kind(of: otherFolder) == nil)
        #expect(location.kind(of: moviesFolderItself) == nil)
        #expect(location.kind(of: showsFolderItself) == nil)
        #expect(location.kind(of: showRootWithoutEpisode) == nil)
    }
    private func makeChosenLocation(defaults: UserDefaults, root: URL) throws -> MacLCLibraryLocation {
        let location = MacLCLibraryLocation(defaults: defaults)
        try location.choose(root)
        return location
    }
}
