/*****************************************************************************
 * MacLCFolderPlaylist.swift: the folder a media file brings to the queue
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

/* Opening one file in Finder brings the rest of its folder along, the way
 * IINA does: the videos and songs sitting beside the file are queued in
 * natural name order around it. Only the folder the file sits in is read
 * (no subfolders, no hidden files, no packages), and only what
 * MacLCFileLibraryBackend recognises as media is kept, so subtitles,
 * artwork and text files never reach the queue. */

import Foundation

public enum MacLCFolderPlaylist {
    /// The folder's playlist for a file that was opened: the opened file and
    /// every other media file beside it, in natural name order.
    ///
    /// - Parameters:
    ///   - url: the file that was opened.
    ///   - fileManager: the file manager to list the folder with.
    /// - Returns: the file's own folder as a queue, or `[url]` when `url` is
    ///   not a plain media file or its folder cannot be read.
    public nonisolated static func urls(forOpenedFile url: URL,
                                        fileManager: FileManager = .default) -> [URL] {
        guard url.isFileURL, MacLCFileLibraryBackend.kind(of: url) != nil,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return [url] }

        let folder = url.deletingLastPathComponent()
        let entries = (try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants, .skipsPackageDescendants]
        )) ?? []

        var media = entries.filter { candidate in
            guard (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else { return false }
            return MacLCFileLibraryBackend.kind(of: candidate) != nil
        }

        // The file may have been opened through a link or another spelling of
        // its path: keep the URL it was opened with, in its sorted place.
        if let index = media.firstIndex(where: { $0.standardizedFileURL == url.standardizedFileURL }) {
            media[index] = url
        } else {
            media.append(url)
        }

        return media.sorted { lhs, rhs in
            let order = lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent)
            if order == .orderedSame {
                return lhs.path(percentEncoded: false) < rhs.path(percentEncoded: false)
            }
            return order == .orderedAscending
        }
    }
}
