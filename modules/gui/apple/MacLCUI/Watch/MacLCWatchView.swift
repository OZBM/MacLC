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

public struct MacLCWatchView: View {
    @Environment(WatchStore.self) private var watch
    @Environment(MacLCAppModel.self) private var app

    var section: MacLCSection
    @State private var path: [MacLCWatchRoute] = []

    public init(section: MacLCSection) {
        self.section = section
    }

    private var mediaType: WatchMediaType? {
        switch section {
        case .watchMovies: "movie"
        case .watchShows: "series"
        default: nil
        }
    }

    public var body: some View {
        NavigationStack(path: $path) {
            MacLCWatchBrowseView(section: section, mediaType: mediaType) { route in
                path.append(route)
            }
            .navigationDestination(for: MacLCWatchRoute.self) { route in
                switch route {
                case .title(let title, let playNow):
                    MacLCWatchTitleView(title: title, playNow: playNow)
                case .catalog(let catalog, let genre, let heading):
                    MacLCWatchCatalogPage(catalog: catalog, genre: genre, heading: heading)
                case .collection(let collection):
                    MacLCWatchCollectionPage(collection: collection)
                }
            }
        }
        .onChange(of: watch.pendingTitle, initial: true) { _, title in
            openPendingTitleIfNeeded(title)
        }
    }

    private func openPendingTitleIfNeeded(_ title: WatchTitle?) {
        guard let title else { return }
        let isTarget = app.section == section
            || (section == .watchHome && app.section != .watchMovies && app.section != .watchShows)
        guard isTarget else { return }
        path.append(.title(title, playNow: false))
        watch.pendingTitle = nil
    }
}

#Preview("Watch Home") {
    let app = MacLCDemoBackend.makeApp()
    MacLCWatchView(section: .watchHome)
        .maclcEnvironment(app)
}

#Preview("Watch Movies") {
    let app = MacLCDemoBackend.makeApp()
    MacLCWatchView(section: .watchMovies)
        .maclcEnvironment(app)
}

#Preview("Watch TV Shows") {
    let app = MacLCDemoBackend.makeApp()
    MacLCWatchView(section: .watchShows)
        .maclcEnvironment(app)
}
