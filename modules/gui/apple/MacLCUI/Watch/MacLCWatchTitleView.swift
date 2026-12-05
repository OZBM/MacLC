/*****************************************************************************
 * MacLCWatchTitleView.swift: the title page of a movie or a show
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

// Placeholder: replaced by the title page.
public struct MacLCWatchTitleView: View {
    var title: WatchTitle
    var playNow: Bool
    public init(title: WatchTitle, playNow: Bool = false) { self.title = title; self.playNow = playNow }
    public var body: some View { Text(title.name) }
}
