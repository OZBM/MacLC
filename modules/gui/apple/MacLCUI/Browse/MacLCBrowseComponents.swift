/*****************************************************************************
 * MacLCBrowseComponents.swift: reusable browse header, cards and menus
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

/* Replaces MacLCBrowseHeaderView, MacLCBrowseSectionHeaderView,
 * MacLCBrowseLocationCardItem, MacLCBrowseItemCollectionViewItem,
 * MacLCBrowseTableCellView, MacLCBrowseEmptyView, VLCInputNodePathControl,
 * VLCInputNodePathControlItem, VLCMediaSourceCollectionViewItem and
 * VLCMediaSourceDeviceCollectionViewItem.
 * Floating breadcrumb controls use glass; content cards stay solid. */

import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#endif

extension BrowseLocation.Kind {
    /// Display order for Browse Home sections.
    static let sectionOrder: [BrowseLocation.Kind] = [.local, .disc, .network, .service, .bookmark]

    var sectionTitle: String {
        switch self {
        case .local: String(localized: "On This Device")
        case .disc: String(localized: "Discs")
        case .network: String(localized: "Network Shares")
        case .service: String(localized: "Services")
        case .bookmark: String(localized: "Bookmarks")
        }
    }
}

extension BrowseLocation {
    var kindSubtitle: String {
        switch kind {
        case .local: url?.path == "/" ? String(localized: "Local storage") : String(localized: "Local folder")
        case .disc: String(localized: "Disc")
        case .network: url?.host ?? String(localized: "Network share")
        case .service: String(localized: "Network service")
        case .bookmark: url?.host ?? (url?.path.isEmpty == false ? url?.path ?? String(localized: "Bookmark") : String(localized: "Bookmark"))
        }
    }
}

/// Floating Liquid Glass breadcrumb capsule replacing MacLCBrowseHeaderView
/// (path mode) and VLCInputNodePathControl.
struct MacLCBrowseBreadcrumbBar: View {
    var path: [BrowseLocation]
    var isLoading: Bool
    var onHome: () -> Void
    var onSelectSegment: (Int) -> Void

    var body: some View {
        MacLCGlassGroup(spacing: 6) {
            HStack(spacing: 6) {
                Button(action: onHome) {
                    Image(systemName: "house")
                        .font(.subheadline.weight(.medium))
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .maclcHover()
                .accessibilityLabel("Browse home")

                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(Array(path.enumerated()), id: \.offset) { index, location in
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)

                                if index == path.count - 1 {
                                    Text(location.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .padding(.horizontal, 4)
                                        .id(index)
                                } else {
                                    Button {
                                        onSelectSegment(index)
                                    } label: {
                                        Text(location.name)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .padding(.horizontal, 4)
                                            .frame(minHeight: MacLCMetrics.hitTarget)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .maclcHover()
                                    .id(index)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: path.count) {
                        if let lastIndex = path.indices.last {
                            withAnimation {
                                proxy.scrollTo(lastIndex, anchor: .trailing)
                            }
                        }
                    }
                }

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Loading")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .maclcGlassCapsule(interactive: true)
        .padding(.horizontal, MacLCMetrics.sideInset)
        .padding(.top, 4)
    }
}

/// Solid location card for Browse Home grid mode (replaces MacLCBrowseLocationCardItem).
struct MacLCBrowseLocationCard: View {
    var location: BrowseLocation
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: location.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(location.name)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(location.kindSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(.quaternary.opacity(0.45),
                        in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                    .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens location")
    }
}

/// List-mode row for Browse Home locations.
struct MacLCBrowseLocationRow: View {
    var location: BrowseLocation
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: location.symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(location.name)
                        .lineLimit(1)
                    Text(location.kindSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: MacLCMetrics.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens location")
    }
}

/// Solid 16:9 folder card for grid browsing (replaces MacLCBrowseItemCollectionViewItem
/// for directories, because tapping a folder navigates into it rather than playing).
struct MacLCBrowseFolderCard: View {
    var item: MediaItem
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                MacLCArtwork(url: item.artworkURL, symbol: "folder.fill")
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                Text(item.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.subtitle ?? String(localized: "Folder"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .maclcHover()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens folder")
    }
}

/// Context menu actions for a folder item inside Browse.
struct MacLCBrowseFolderMenu: View {
    @Environment(BrowseStore.self) private var browse
    @Environment(LibraryStore.self) private var library
    var item: MediaItem
    var onOpen: () -> Void

    private var existingBookmark: BrowseLocation? {
        guard let url = item.url else { return nil }
        return browse.locations.first { $0.kind == .bookmark && $0.url == url }
    }

    var body: some View {
        Button(action: onOpen) {
            Label("Open", systemImage: "folder")
        }
        if let url = item.url {
            if let existingBookmark {
                Button {
                    browse.removeBookmark(existingBookmark)
                } label: {
                    Label("Remove Bookmark", systemImage: "bookmark.slash")
                }
            } else {
                Button {
                    browse.addBookmark(url, name: item.title)
                } label: {
                    Label("Add Bookmark", systemImage: "bookmark")
                }
            }
            if url.isFileURL {
                let alreadyAdded = library.folders.contains(url)
                Button {
                    library.addFolder(url)
                } label: {
                    Label(alreadyAdded ? "Added to Media Library" : "Add to Media Library",
                          systemImage: alreadyAdded ? "checkmark.circle" : "folder.badge.plus")
                }
                .disabled(alreadyAdded)
                #if os(macOS)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                #endif
            }
        }
    }
}

/// Context menu actions for a Browse Home location.
struct MacLCBrowseLocationMenu: View {
    @Environment(BrowseStore.self) private var browse
    @Environment(LibraryStore.self) private var library
    var location: BrowseLocation
    var onOpen: () -> Void

    private var matchingBookmark: BrowseLocation? {
        if location.kind == .bookmark { return location }
        guard let url = location.url else { return nil }
        return browse.locations.first { $0.kind == .bookmark && $0.url == url }
    }

    var body: some View {
        Button(action: onOpen) {
            Label("Open", systemImage: "arrow.right.circle")
        }
        if let bookmark = matchingBookmark {
            Button(role: location.kind == .bookmark ? .destructive : nil) {
                browse.removeBookmark(bookmark)
            } label: {
                Label("Remove Bookmark", systemImage: "bookmark.slash")
            }
        } else if let url = location.url {
            Button {
                browse.addBookmark(url, name: location.name)
            } label: {
                Label("Add Bookmark", systemImage: "bookmark")
            }
        }
        if let url = location.url, url.isFileURL {
            let alreadyAdded = library.folders.contains(url)
            Button {
                library.addFolder(url)
            } label: {
                Label(alreadyAdded ? "Added to Media Library" : "Add to Media Library",
                      systemImage: alreadyAdded ? "checkmark.circle" : "folder.badge.plus")
            }
            .disabled(alreadyAdded)
            #if os(macOS)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            #endif
        }
    }
}
