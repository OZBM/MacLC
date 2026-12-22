/*****************************************************************************
 * MacLCWatchComponents.swift: pieces shared by every Watch screen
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

/// Pages pushed inside a Watch section's NavigationStack.
public enum MacLCWatchRoute: Hashable {
    /// The title page; `playNow` opens the stream picker as soon as it can.
    case title(WatchTitle, playNow: Bool = false)
    /// "See All": a catalog (and genre) as a poster grid.
    case catalog(WatchCatalog, genre: String?, heading: String)
    /// A collection of The Edit.
    case collection(WatchCollection)
    /// Titles with this person: an actor, director or writer from a title page.
    case person(name: String, role: MacLCWatchPersonRole)
}

public enum MacLCWatchPersonRole: String, Hashable, Sendable {
    case actor, director, writer
}

/// "Movies", "TV Shows" for a type.
public func maclcWatchPlural(_ type: WatchMediaType) -> String {
    switch type {
    case "movie": String(localized: "Movies")
    case "series": String(localized: "TV Shows")
    default: AddonInfo.label(forType: type)
    }
}

func maclcWatchTitleCount(_ count: Int) -> String {
    count == 1 ? String(localized: "1 title") : String(localized: "\(count) titles")
}

func maclcWatchGenreHeading(_ genre: String, type: WatchMediaType) -> String {
    String(localized: "\(genre) \(maclcWatchPlural(type))")
}

extension WatchCatalog {
    var topHeading: String {
        String(localized: "Top 10 \(maclcWatchPlural(type))")
    }

    // An add-on can supply an English category even when the app runs in Chinese.
    private var nameIncludesType: Bool {
        let pattern: String
        switch type {
        case "movie": pattern = #"\bmovies?\b"#
        case "series": pattern = #"\b(tv shows?|series)\b"#
        default: return name.localizedCaseInsensitiveContains(AddonInfo.label(forType: type))
        }
        return name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
            || name.localizedCaseInsensitiveContains(maclcWatchPlural(type))
    }

    var shelfHeading: String {
        nameIncludesType ? name : String(localized: "\(name) \(maclcWatchPlural(type))")
    }

    var heroEyebrow: String {
        let upperName = name.uppercased()
        guard !nameIncludesType else { return upperName }
        let singular = switch type {
        case "movie": String(localized: "MOVIE")
        case "series", "tv": String(localized: "TV SHOW")
        default: type.uppercased()
        }
        return String(localized: "\(upperName) \(singular)")
    }
}

/// A poster with its library marks (watched check, progress bar, heart),
/// its name and year below, a context menu, and a link to the title page.
/// `rank` draws a Top 10 number beside it.
public struct MacLCWatchPoster: View {
    @Environment(WatchStore.self) private var store
    var title: WatchTitle
    var width: CGFloat
    var rank: Int?
    var showsCaption: Bool

    public init(title: WatchTitle, width: CGFloat = 150, rank: Int? = nil, showsCaption: Bool = true) {
        self.title = title; self.width = width; self.rank = rank; self.showsCaption = showsCaption
    }

    public var body: some View {
        NavigationLink(value: MacLCWatchRoute.title(title)) {
            HStack(alignment: .bottom, spacing: 4) {
                if let rank {
                    Text("\(rank)")
                        .font(.system(size: width * 0.42, weight: .heavy, design: .rounded))
                        .foregroundStyle(.primary)
                        .minimumScaleFactor(0.5)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    artwork
                    if showsCaption { caption }
                }
                .frame(width: width)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu { MacLCWatchTitleMenu(title: title) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var entry: WatchEntry? { store.entry(for: title) }

    private var artwork: some View {
        MacLCArtwork(url: title.posterURL, symbol: title.isSeries ? "tv" : "film")
            .frame(width: width, height: width / MacLCMetrics.posterAspect)
            .overlay(alignment: .topTrailing) {
                if entry?.isWatched == true {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.tint)
                        .padding(7)
                        .maclcGlass(in: .circle)
                        .padding(4)
                        .accessibilityLabel("Watched")
                } else if entry?.isFavorite == true {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.pink)
                        .padding(6)
                        .maclcGlass(in: .circle)
                        .padding(4)
                }
            }
            .overlay(alignment: .bottom) {
                if let entry, !entry.isWatched, entry.fraction > 0.01 {
                    ProgressView(value: entry.fraction)
                        .progressViewStyle(.linear)
                        .tint(.white)
                        .padding(8)
                }
            }
            .maclcCardShadow()
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.name).font(.subheadline.weight(.medium)).lineLimit(1)
            if let year = title.releaseInfo {
                Text(year).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var accessibilityText: String {
        var parts = [title.name]
        if let year = title.releaseInfo { parts.append(year) }
        if let rank { parts.insert("Number \(rank)", at: 0) }
        if entry?.isWatched == true { parts.append("Watched") }
        if entry?.isFavorite == true { parts.append("Favorite") }
        return parts.joined(separator: ", ")
    }
}

/// The actions every title offers (poster context menu, title page "…").
public struct MacLCWatchTitleMenu: View {
    @Environment(WatchStore.self) private var store
    var title: WatchTitle
    public init(title: WatchTitle) { self.title = title }
    public var body: some View {
        let entry = store.entry(for: title)
        NavigationLink(value: MacLCWatchRoute.title(title, playNow: true)) {
            Label("Play", systemImage: "play.fill")
        }
        Button {
            store.toggleFavorite(title)
        } label: {
            entry?.isFavorite == true
                ? Label("Remove from Favorites", systemImage: "heart.slash")
                : Label("Add to Favorites", systemImage: "heart")
        }
        Button {
            store.markWatched(title, entry?.isWatched != true)
        } label: {
            entry?.isWatched == true
                ? Label("Mark as Unwatched", systemImage: "eye.slash")
                : Label("Mark as Watched", systemImage: "checkmark.circle")
        }
        if entry?.lastPlayed != nil {
            Divider()
            Button(role: .destructive) { store.removeFromHistory(title) } label: {
                Label("Remove from History", systemImage: "clock.badge.xmark")
            }
        }
    }
}

/// A horizontal shelf: header (title, optional subtitle, "See All"), then
/// items in a row that scrolls sideways and snaps to them.
public struct MacLCWatchShelf<Item: Identifiable, Cell: View, Trailing: View>: View {
    var title: String
    var subtitle: String?
    var items: [Item]
    /// Placeholders shown while `items` is empty and loading.
    var isLoading: Bool
    var placeholderSize: CGSize
    var seeAll: MacLCWatchRoute?
    @ViewBuilder var cell: (Item) -> Cell
    @ViewBuilder var trailing: () -> Trailing

    public init(_ title: String, subtitle: String? = nil, items: [Item], isLoading: Bool = false,
                placeholderSize: CGSize = CGSize(width: 150, height: 225), seeAll: MacLCWatchRoute? = nil,
                @ViewBuilder cell: @escaping (Item) -> Cell,
                @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.items = items; self.isLoading = isLoading
        self.placeholderSize = placeholderSize; self.seeAll = seeAll; self.cell = cell; self.trailing = trailing
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                trailing()
                if let seeAll {
                    NavigationLink(value: seeAll) {
                        Text("See All")
                    }
                    .buttonStyle(.borderless)
                    .maclcHitTarget()
                }
            }
            .padding(.horizontal, MacLCMetrics.sideInset)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    if items.isEmpty && isLoading {
                        ForEach(0..<8, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                                .fill(.quaternary)
                                .frame(width: placeholderSize.width, height: placeholderSize.height)
                        }
                        .accessibilityHidden(true)
                    } else {
                        ForEach(items) { item in cell(item) }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, MacLCMetrics.sideInset)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }
}

/// A system colour by name ("orange", "indigo"...), for collections and genres.
public func maclcWatchTint(_ name: String) -> Color {
    switch name.lowercased() {
    case "red": .red
    case "orange": .orange
    case "yellow": .yellow
    case "green": .green
    case "mint": .mint
    case "teal": .teal
    case "cyan": .cyan
    case "blue": .blue
    case "indigo": .indigo
    case "purple": .purple
    case "pink": .pink
    case "brown": .brown
    default: .gray
    }
}
