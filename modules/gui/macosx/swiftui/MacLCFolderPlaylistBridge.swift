/*****************************************************************************
 * MacLCFolderPlaylistBridge.swift: the folder playlist for Objective-C callers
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

/* VLCMain opens what Finder hands the app; MacLCFolderPlaylist (MacLCUI)
 * knows which files of the folder that is. */

import Foundation

@objc(MacLCFolderPlaylistBridge)
final class MacLCFolderPlaylistBridge: NSObject {
    /// The folder's media files for a file opened from Finder: the opened
    /// file and its playable neighbours in natural name order, or just the
    /// file when it is not media, is missing or has no neighbour.
    @objc(playlistURLsOpeningFileURL:)
    nonisolated static func playlistURLs(opening fileURL: URL) -> [URL] {
        MacLCFolderPlaylist.urls(forOpenedFile: fileURL)
    }
}
