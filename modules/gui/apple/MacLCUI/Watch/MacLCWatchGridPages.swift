/*****************************************************************************
 * MacLCWatchGridPages.swift: Watch poster grid, See All and Collection pages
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

import Observation
import SwiftUI

// MARK: - Poster Grid

struct MacLCWatchPosterGrid: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var titles: [WatchTitle]?
    var placeholderCount: Int = 8
    var onItemAppear: ((Int) -> Void)?

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var posterWidth: CGFloat { isCompact ? 110 : 150 }
    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }
    private var columnSpacing: CGFloat { isCompact ? 14 : 20 }

    var body: some View {
        let width = posterWidth
        let height = width / MacLCMetrics.posterAspect
        let columns = [GridItem(.adaptive(minimum: width, maximum: width + 40), spacing: columnSpacing, alignment: .top)]

        LazyVGrid(columns: columns, alignment: .leading, spacing: isCompact ? 20 : 28) {
            if let titles {
                ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                    MacLCWatchPoster(title: title, width: width)
                        .onAppear { onItemAppear?(index) }
                }
            } else {
                ForEach(0..<placeholderCount, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                        .fill(.quaternary)
                        .frame(width: width, height: height)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, sideInset)
    }
}

// MARK: - See All Page

@Observable
private final class CatalogPageModel {
    var titles: [WatchTitle]?
    var error: WatchError?
    var isLoadingPage = false
    var reachedEnd = false

    @ObservationIgnored private var seenIDs = Set<String>()
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
    }

    func reload(catalog: WatchCatalog, genre: String?, using watch: WatchStore) async {
        activeTask?.cancel()
        activeTask = nil
        titles = nil
        error = nil
        reachedEnd = false
        seenIDs.removeAll()
        await fetchNextPage(catalog: catalog, genre: genre, using: watch)
    }

    func loadMoreIfNeeded(at index: Int, catalog: WatchCatalog, genre: String?, using watch: WatchStore) {
        guard let titles, index >= max(0, titles.count - 6), !isLoadingPage, !reachedEnd else { return }
        if !titles.isEmpty && !catalog.supportsSkip {
            reachedEnd = true
            return
        }
        activeTask?.cancel()
        activeTask = Task {
            await fetchNextPage(catalog: catalog, genre: genre, using: watch)
        }
    }

    private func fetchNextPage(catalog: WatchCatalog, genre: String?, using watch: WatchStore) async {
        guard !isLoadingPage, !reachedEnd else { return }
        let skip = titles?.count ?? 0
        if skip > 0 && !catalog.supportsSkip {
            reachedEnd = true
            return
        }
        isLoadingPage = true
        defer { isLoadingPage = false }

        do {
            let page = try await watch.titles(in: catalog, genre: genre, skip: skip)
            guard !Task.isCancelled else { return }
            let fresh = page.filter { seenIDs.insert($0.id).inserted }
            if fresh.isEmpty {
                reachedEnd = true
                if titles == nil { titles = [] }
            } else {
                titles = (titles ?? []) + fresh
            }
            error = nil
        } catch is CancellationError {
            return
        } catch let watchError as WatchError {
            guard !Task.isCancelled else { return }
            handleFailure(watchError)
        } catch {
            guard !Task.isCancelled else { return }
            handleFailure(WatchError(title: "Can't Load Catalog", detail: error.localizedDescription))
        }
    }

    private func handleFailure(_ watchError: WatchError) {
        if (titles ?? []).isEmpty {
            error = watchError
        } else {
            reachedEnd = true
        }
    }
}

struct MacLCWatchCatalogPage: View {
    @Environment(WatchStore.self) private var watch
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var catalog: WatchCatalog
    var genre: String?
    var heading: String

    @State private var model = CatalogPageModel()

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    var body: some View {
        Group {
            if let error = model.error {
                ContentUnavailableView {
                    Label(error.title, systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.detail)
                } actions: {
                    Button("Try Again") {
                        Task { await model.reload(catalog: catalog, genre: genre, using: watch) }
                    }
                    .maclcGlassButton()
                }
            } else if model.titles?.isEmpty == true {
                ContentUnavailableView(
                    "Nothing Here Yet",
                    systemImage: "film.stack",
                    description: Text("This catalog has no titles right now.")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(heading)
                            .font(.largeTitle.bold())
                            .padding(.horizontal, sideInset)
                            .padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)

                        MacLCWatchPosterGrid(titles: model.titles) { index in
                            model.loadMoreIfNeeded(at: index, catalog: catalog, genre: genre, using: watch)
                        }

                        if model.isLoadingPage && model.titles != nil {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                    }
                    .padding(.bottom, 32)
                }
                .refreshable {
                    await model.reload(catalog: catalog, genre: genre, using: watch)
                }
            }
        }
        .navigationTitle(heading)
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: "\(catalog.id)|\(genre ?? "")") {
            await model.reload(catalog: catalog, genre: genre, using: watch)
        }
        .onDisappear {
            model.cancel()
        }
    }
}

// MARK: - Collection Page

struct MacLCWatchCollectionPage: View {
    @Environment(WatchStore.self) private var watch

    var collection: WatchCollection

    @State private var titles: [WatchTitle]?

    private var eyebrow: String {
        let lastDay = watch.nextEditDate().addingTimeInterval(-86_400)
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return "THE EDIT · UNTIL \(formatter.string(from: lastDay).uppercased())"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacLCWatchCollectionHeader(
                    collection: collection,
                    titles: titles ?? [],
                    eyebrow: eyebrow
                )

                if titles?.isEmpty == true {
                    ContentUnavailableView(
                        "Nothing to Show Yet",
                        systemImage: "film.stack",
                        description: Text("None of these titles were found in your catalog add-ons.")
                    )
                    .padding(.vertical, 32)
                } else {
                    MacLCWatchPosterGrid(
                        titles: titles,
                        placeholderCount: collection.entryCount > 0 ? collection.entryCount : 8
                    )
                }
            }
            .padding(.bottom, 32)
        }
        .navigationTitle(collection.title)
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: collection.id) {
            titles = nil
            titles = await watch.titles(in: collection)
        }
    }
}

struct MacLCWatchCollectionHeader: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var collection: WatchCollection
    var titles: [WatchTitle]
    var eyebrow: String

    private static let angles: [Double] = [-14, -7, 0, 7, 14]
    private static let drops: [CGFloat] = [14, 4, 0, 4, 14]

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    private var countText: String {
        let count = collection.entryCount > 0 ? collection.entryCount : titles.count
        return "\(count) \(count == 1 ? "title" : "titles")"
    }

    var body: some View {
        let tint = maclcWatchTint(collection.tintName)

        ZStack(alignment: .topLeading) {
            Rectangle().fill(.background.secondary)
            LinearGradient(
                colors: [tint.opacity(0.32), tint.opacity(0.12)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )

            if isCompact {
                VStack(alignment: .leading, spacing: 18) {
                    posterFan(size: CGSize(width: 72, height: 108), step: 34)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 16)
                    headerText(tint: tint)
                }
                .padding(.horizontal, sideInset)
                .padding(.bottom, 20)
            } else {
                HStack(alignment: .bottom, spacing: 24) {
                    headerText(tint: tint)
                        .frame(maxWidth: 620, alignment: .leading)
                    Spacer(minLength: 16)
                    posterFan(size: CGSize(width: 110, height: 165), step: 54)
                        .padding(.trailing, 32)
                }
                .padding(.horizontal, sideInset)
                .padding(.vertical, 28)
                .frame(minHeight: 280, alignment: .bottomLeading)
            }
        }
        .clipped()
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
        }
    }

    private func headerText(tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: collection.symbolName)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(eyebrow.uppercased())
                    .font(.footnote.weight(.semibold))
                    .kerning(0.6)
                    .foregroundStyle(tint)
            }

            Text(collection.title)
                .font((isCompact ? Font.title : Font.largeTitle).bold())
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)

            if !collection.subtitle.isEmpty {
                Text(collection.subtitle)
                    .font(isCompact ? .subheadline : .title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack(spacing: 16) {
                Text(countText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)

                if let url = collection.sourceURL {
                    Link("Source: \(url.host() ?? "Web")", destination: url)
                        .font(.footnote)
                }
            }
            .padding(.top, 4)
        }
    }

    private func posterFan(size: CGSize, step: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            ForEach([0, 4, 1, 3, 2], id: \.self) { index in
                MacLCWatchFanPoster(
                    title: index < titles.count ? titles[index] : nil,
                    size: size
                )
                .rotationEffect(.degrees(Self.angles[index]))
                .offset(
                    x: CGFloat(index - 2) * step,
                    y: Self.drops[index]
                )
            }
        }
        .frame(width: step * 4 + size.width, height: size.height + 22)
        .accessibilityHidden(true)
    }
}

#Preview("Catalog Page") {
    let app = MacLCDemoBackend.makeApp()
    let catalog = WatchCatalog(
        id: "demo|movie|top",
        catalogID: "top",
        type: "movie",
        name: "Popular",
        addonName: "Cinemeta"
    )
    NavigationStack {
        MacLCWatchCatalogPage(catalog: catalog, genre: nil, heading: "Popular Movies")
    }
    .maclcEnvironment(app)
}

#Preview("Collection Page") {
    let app = MacLCDemoBackend.makeApp()
    let collection = WatchCollection(
        id: "edit-1",
        title: "Midnight Movies",
        subtitle: "Cult classics that play best after dark",
        kind: "THEME",
        symbolName: "moon.stars.fill",
        tintName: "indigo",
        mediaType: "movie",
        entryCount: 10
    )
    NavigationStack {
        MacLCWatchCollectionPage(collection: collection)
    }
    .maclcEnvironment(app)
}

/// Titles with an actor, director or writer. shortcut: placeholder until the person page lands.
struct MacLCWatchPersonPage: View {
    var name: String
    var role: MacLCWatchPersonRole
    var body: some View { Text(name).navigationTitle(name) }
}
