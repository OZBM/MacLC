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
    /// A page pushed from code (the carousel's Play, a title handed in).
    @State private var pushed: MacLCWatchRoute?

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

    // The root view's tab already holds the NavigationStack.
    public var body: some View {
        MacLCWatchBrowseView(section: section, mediaType: mediaType) { route in
            pushed = route
        }
        .maclcWatchDestinations()
        .navigationDestination(item: $pushed) { MacLCWatchRouteDestination(route: $0) }
        .onChange(of: watch.pendingTitle, initial: true) { _, title in
            openPendingTitleIfNeeded(title)
        }
    }

    private func openPendingTitleIfNeeded(_ title: WatchTitle?) {
        guard let title else { return }
        let isTarget = app.section == section
            || (section == .watchHome && app.section != .watchMovies && app.section != .watchShows)
        guard isTarget else { return }
        pushed = .title(title, playNow: false)
        watch.pendingTitle = nil
    }
}

/// The page for a Watch route, in any Watch section's NavigationStack.
public struct MacLCWatchRouteDestination: View {
    var route: MacLCWatchRoute
    public init(route: MacLCWatchRoute) { self.route = route }
    public var body: some View {
        Group {
            switch route {
            case .title(let title, let playNow):
                MacLCWatchTitleView(title: title, playNow: playNow)
            case .catalog(let catalog, let genre, let heading):
                MacLCWatchCatalogPage(catalog: catalog, genre: genre, heading: heading)
            case .collection(let collection):
                MacLCWatchCollectionPage(collection: collection)
            case .person(let name, let role):
                MacLCWatchPersonPage(name: name, role: role)
            }
        }
        .maclcPushedScreen()
    }
}

extension View {
    /// Resolves NavigationLink(value: MacLCWatchRoute) in this stack.
    public func maclcWatchDestinations() -> some View {
        navigationDestination(for: MacLCWatchRoute.self) { MacLCWatchRouteDestination(route: $0) }
    }
}

#Preview("Watch Home") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack { MacLCWatchView(section: .watchHome) }
        .maclcEnvironment(app)
}

#Preview("Watch Movies") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack { MacLCWatchView(section: .watchMovies) }
        .maclcEnvironment(app)
}

#Preview("Watch TV Shows") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack { MacLCWatchView(section: .watchShows) }
        .maclcEnvironment(app)
}
