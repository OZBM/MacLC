/*****************************************************************************
 * MacLCWatchView.swift: Watch Home, Movies and TV Shows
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

// Placeholder: replaced by the browse pages.
public struct MacLCWatchView: View {
    var section: MacLCSection
    public init(section: MacLCSection) { self.section = section }
    public var body: some View {
        NavigationStack {
            ContentUnavailableView(section.title, systemImage: section.symbol)
                .navigationDestination(for: MacLCWatchRoute.self) { route in
                    if case .title(let title, let playNow) = route { MacLCWatchTitleView(title: title, playNow: playNow) }
                }
        }
    }
}
