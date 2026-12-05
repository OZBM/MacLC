/*****************************************************************************
 * MacLCWatchLibraryViews.swift: Watch Favorites and History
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

import SwiftUI

// Placeholders: replaced by the library screens.
public struct MacLCWatchFavoritesView: View {
    public init() {}
    public var body: some View { ContentUnavailableView("Favorites", systemImage: "heart") }
}
public struct MacLCWatchHistoryView: View {
    public init() {}
    public var body: some View { ContentUnavailableView("History", systemImage: "clock") }
}
