/*****************************************************************************
 * MacLCFolderPlaylistTests.swift: tests for the folder a file brings along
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
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

import Foundation
import Testing
@testable import MacLCUI

@Suite("MacLCFolderPlaylist")
@MainActor
struct MacLCFolderPlaylistTests {

    private func makeFolder(files: [String], folders: [String] = []) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "MacLCFolderPlaylistTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for file in files {
            FileManager.default.createFile(atPath: root.appending(path: file).path(percentEncoded: false),
                                           contents: Data())
        }
        for folder in folders {
            try FileManager.default.createDirectory(at: root.appending(path: folder, directoryHint: .isDirectory),
                                                    withIntermediateDirectories: true)
        }
        return root
    }

    @Test("Opening a film queues the folder's films and songs in name order")
    func folderOrdersMediaNaturally() throws {
        let root = try makeFolder(files: ["film 10.mkv", "film 2.mkv", "film 1.mkv", "song.mp3", "notes.txt"],
                                  folders: ["Extra film.mkv"])
        defer { try? FileManager.default.removeItem(at: root) }

        let opened = root.appending(path: "film 2.mkv")
        let playlist = MacLCFolderPlaylist.urls(forOpenedFile: opened)

        #expect(playlist.map(\.lastPathComponent) == ["film 1.mkv", "film 2.mkv", "film 10.mkv", "song.mp3"])
        #expect(playlist.contains(opened))
    }

    @Test("Hidden files and subfolders stay out of the playlist")
    func skipsHiddenFilesAndSubfolders() throws {
        let root = try makeFolder(files: [".hidden.mkv", "visible.m4v"], folders: ["Season 1"])
        FileManager.default.createFile(atPath: root.appending(path: "Season 1/Episode 1.mkv").path(percentEncoded: false),
                                       contents: Data())
        defer { try? FileManager.default.removeItem(at: root) }

        let opened = root.appending(path: "visible.m4v")
        let playlist = MacLCFolderPlaylist.urls(forOpenedFile: opened)

        #expect(playlist.map(\.lastPathComponent) == ["visible.m4v"])
    }

    @Test("Subtitles and other non-media files are never queued")
    func ignoresNonMediaFiles() throws {
        let root = try makeFolder(files: ["film.mkv", "film.srt", "cover.jpg", "readme.md"])
        defer { try? FileManager.default.removeItem(at: root) }

        let playlist = MacLCFolderPlaylist.urls(forOpenedFile: root.appending(path: "film.srt"))
        #expect(playlist.map(\.lastPathComponent) == ["film.srt"])

        #expect(MacLCFolderPlaylist.urls(forOpenedFile: root.appending(path: "film.mkv")).count == 1)
    }

    @Test("A folder or an unknown file comes back on its own")
    func nonMediaOpenStaysAlone() throws {
        let root = try makeFolder(files: ["film.mkv"], folders: ["Saga"])
        defer { try? FileManager.default.removeItem(at: root) }

        let folder = root.appending(path: "Saga", directoryHint: .isDirectory)
        #expect(MacLCFolderPlaylist.urls(forOpenedFile: folder) == [folder])

        let missing = root.appending(path: "nowhere.mkv")
        #expect(MacLCFolderPlaylist.urls(forOpenedFile: missing) == [missing])
    }
}
