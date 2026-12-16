/*****************************************************************************
 * MacLCWatchBrowse.swift: Watch browse page and model (Home, Movies, Shows)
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

// MARK: - Browse Model

@Observable
final class MacLCWatchBrowseModel {
    let section: MacLCSection
    let mediaType: WatchMediaType?
    private let defaultsKey: String

    var selectedServiceCode: String?
    var catalogTitles: [String: [WatchTitle]] = [:]
    var failedCatalogIDs: Set<String> = []
    var isLoadingCatalogs = false
    var lastError: WatchError?

    var genreShelfTitles: [String: [WatchTitle]] = [:]
    var genreShelfFailed: Set<String> = []
    @ObservationIgnored private var genreShelfRequested: Set<String> = []
    @ObservationIgnored private var genreTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var serviceLoadTask: Task<Void, Never>?
    /// The catalogs `catalogTitles` was loaded for.
    @ObservationIgnored private var loadedCatalogs: [WatchCatalog]?

    /// One model per section for the app's life: the sidebar rebuilds a
    /// section's view each time it is shown, and coming back to Watch must
    /// show what was loaded, not empty shelves while everything reloads.
    @ObservationIgnored private static var models: [MacLCSection: MacLCWatchBrowseModel] = [:]

    static func shared(section: MacLCSection, mediaType: WatchMediaType?) -> MacLCWatchBrowseModel {
        if let model = models[section] { return model }
        let model = MacLCWatchBrowseModel(section: section, mediaType: mediaType)
        models[section] = model
        return model
    }

    var searchSections: [WatchSearchSection]?
    var isSearching = false
    var activeSearchQuery = ""

    init(section: MacLCSection, mediaType: WatchMediaType?) {
        self.section = section
        self.mediaType = mediaType
        self.defaultsKey = "MacLCWatchService.\(section.title)"
        if let saved = UserDefaults.standard.string(forKey: defaultsKey), !saved.isEmpty {
            self.selectedServiceCode = saved
        }
    }

    func cancelTasks() {
        // A cancelled genre shelf may be asked for again when it shows.
        genreShelfRequested.subtract(genreTasks.keys)
        genreTasks.values.forEach { $0.cancel() }
        genreTasks.removeAll()
        serviceLoadTask?.cancel()
        serviceLoadTask = nil
    }

    func syncActiveServices(with watch: WatchStore) {
        guard let code = selectedServiceCode else { return }
        if !watch.activeServices.contains(where: { $0.code == code }) {
            selectedServiceCode = nil
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }

    func selectService(_ code: String?, using watch: WatchStore) {
        guard code != selectedServiceCode else { return }
        selectedServiceCode = code
        if let code {
            UserDefaults.standard.set(code, forKey: defaultsKey)
            if let service = watch.activeServices.first(where: { $0.code == code }) {
                loadServiceCatalogsIfNeeded(for: service, using: watch)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }

    /// Reloads only when the catalogs changed or the last load did not finish.
    func reloadIfNeeded(using watch: WatchStore) async {
        guard loadedCatalogs != watch.catalogs || catalogTitles.isEmpty || !failedCatalogIDs.isEmpty else { return }
        await reload(using: watch)
        if !Task.isCancelled { loadedCatalogs = watch.catalogs }
    }

    func reload(using watch: WatchStore) async {
        cancelTasks()
        syncActiveServices(with: watch)

        let shelfCatalogs = watch.shelfCatalogs(for: mediaType)
        var toFetch = shelfCatalogs
        if let service = selectedService(in: watch) {
            for catalog in serviceCatalogs(for: service, using: watch) where !toFetch.contains(where: { $0.id == catalog.id }) {
                toFetch.append(catalog)
            }
        }

        let expectedIDs = Set(toFetch.map(\.id))
        failedCatalogIDs.removeAll()
        lastError = nil
        genreShelfFailed.removeAll()
        genreShelfRequested.removeAll()

        guard !toFetch.isEmpty else {
            catalogTitles.removeAll()
            genreShelfTitles.removeAll()
            isLoadingCatalogs = false
            return
        }

        isLoadingCatalogs = true
        defer { isLoadingCatalogs = false }

        await withTaskGroup(of: (String, Result<[WatchTitle], Error>).self) { group in
            for catalog in toFetch {
                group.addTask {
                    do {
                        let titles = try await watch.titles(in: catalog, genre: nil, skip: 0)
                        return (catalog.id, .success(titles))
                    } catch {
                        return (catalog.id, .failure(error))
                    }
                }
            }
            for await (catalogID, result) in group {
                guard !Task.isCancelled else { return }
                switch result {
                case .success(let titles):
                    catalogTitles[catalogID] = titles
                case .failure(let error):
                    if error is CancellationError { continue }
                    failedCatalogIDs.insert(catalogID)
                    if let watchError = error as? WatchError {
                        lastError = watchError
                    } else {
                        lastError = WatchError(title: "Can't Load Add-ons", detail: error.localizedDescription)
                    }
                }
            }
        }
        if !Task.isCancelled {
            catalogTitles = catalogTitles.filter { expectedIDs.contains($0.key) }
        }
    }

    func loadServiceCatalogsIfNeeded(for service: WatchService, using watch: WatchStore) {
        let missing = serviceCatalogs(for: service, using: watch).filter {
            catalogTitles[$0.id] == nil && !failedCatalogIDs.contains($0.id)
        }
        guard !missing.isEmpty else { return }
        serviceLoadTask?.cancel()
        serviceLoadTask = Task {
            await withTaskGroup(of: (String, Result<[WatchTitle], Error>).self) { group in
                for catalog in missing {
                    group.addTask {
                        do {
                            let titles = try await watch.titles(in: catalog, genre: nil, skip: 0)
                            return (catalog.id, .success(titles))
                        } catch {
                            return (catalog.id, .failure(error))
                        }
                    }
                }
                for await (catalogID, result) in group {
                    guard !Task.isCancelled else { return }
                    switch result {
                    case .success(let titles):
                        catalogTitles[catalogID] = titles
                    case .failure:
                        failedCatalogIDs.insert(catalogID)
                    }
                }
            }
        }
    }

    func loadGenreShelfIfNeeded(_ genre: String, catalog: WatchCatalog, using watch: WatchStore) {
        guard mediaType != nil, selectedServiceCode == nil else { return }
        guard genreShelfRequested.insert(genre).inserted else { return }
        genreTasks[genre]?.cancel()
        genreTasks[genre] = Task {
            defer { genreTasks[genre] = nil }
            do {
                let titles = try await watch.titles(in: catalog, genre: genre, skip: 0)
                guard !Task.isCancelled else { return }
                if titles.isEmpty {
                    genreShelfFailed.insert(genre)
                } else {
                    genreShelfTitles[genre] = titles
                }
            } catch {
                guard !Task.isCancelled else { return }
                genreShelfFailed.insert(genre)
            }
        }
    }

    func performSearch(query rawQuery: String, using watch: WatchStore) async {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            searchSections = nil
            isSearching = false
            activeSearchQuery = ""
            return
        }

        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }

        activeSearchQuery = query
        isSearching = true
        defer { isSearching = false }

        let sections = await watch.search(query)
        guard !Task.isCancelled else { return }

        searchSections = sections.filter { section in
            (mediaType == nil || section.type == mediaType) && !section.titles.isEmpty
        }
    }

    // MARK: - Derived Data

    func selectedService(in watch: WatchStore) -> WatchService? {
        guard let code = selectedServiceCode else { return nil }
        return watch.activeServices.first { $0.code == code }
    }

    func serviceCatalogs(for service: WatchService, using watch: WatchStore) -> [WatchCatalog] {
        let types = mediaType.map { [$0] } ?? ["movie", "series"]
        return types.compactMap { watch.catalog(for: service, type: $0) }
    }

    func serviceTitles(for service: WatchService, using watch: WatchStore) -> [WatchTitle] {
        let catalogs = serviceCatalogs(for: service, using: watch)
        if mediaType != nil {
            return catalogs.first.flatMap { catalogTitles[$0.id] } ?? []
        }
        let movies = watch.catalog(for: service, type: "movie").flatMap { catalogTitles[$0.id] } ?? []
        let series = watch.catalog(for: service, type: "series").flatMap { catalogTitles[$0.id] } ?? []
        var combined: [WatchTitle] = []
        var seen = Set<String>()
        for index in 0..<max(movies.count, series.count) {
            if index < movies.count, seen.insert(movies[index].id).inserted {
                combined.append(movies[index])
            }
            if index < series.count, seen.insert(series[index].id).inserted {
                combined.append(series[index])
            }
        }
        return combined
    }

    func isServiceLoading(_ service: WatchService, using watch: WatchStore) -> Bool {
        let catalogs = serviceCatalogs(for: service, using: watch)
        guard !catalogs.isEmpty else { return false }
        return catalogs.contains { catalogTitles[$0.id] == nil && !failedCatalogIDs.contains($0.id) }
    }

    func topCatalogs(using watch: WatchStore) -> [WatchCatalog] {
        if let mediaType {
            if let top = watch.topCatalog(for: mediaType) {
                return [top]
            }
            return watch.shelfCatalogs(for: mediaType).first.map { [$0] } ?? []
        }
        var result: [WatchCatalog] = []
        if let movieTop = watch.topCatalog(for: "movie") { result.append(movieTop) }
        if let seriesTop = watch.topCatalog(for: "series") { result.append(seriesTop) }
        if result.isEmpty, let first = watch.shelfCatalogs(for: nil).first {
            result.append(first)
        }
        return result
    }

    func heroItems(using watch: WatchStore) -> [MacLCWatchHeroItem] {
        if let service = selectedService(in: watch) {
            let eyebrow = "POPULAR ON \(service.name.uppercased())"
            return serviceTitles(for: service, using: watch).prefix(6).map {
                MacLCWatchHeroItem(title: $0, eyebrow: eyebrow)
            }
        }

        let tops = topCatalogs(using: watch)
        var result: [MacLCWatchHeroItem] = []
        var seen = Set<String>()
        for index in 0..<6 {
            for catalog in tops {
                guard let list = catalogTitles[catalog.id], index < list.count, result.count < 6 else { continue }
                let title = list[index]
                guard seen.insert(title.id).inserted else { continue }
                result.append(MacLCWatchHeroItem(title: title, eyebrow: heroEyebrow(for: catalog)))
            }
        }
        return result
    }

    private func heroEyebrow(for catalog: WatchCatalog) -> String {
        let singular = switch catalog.type {
        case "movie": "MOVIE"
        case "series", "tv": "TV SHOW"
        default: catalog.type.uppercased()
        }
        let upperName = catalog.name.uppercased()
        return upperName.contains(singular) ? upperName : "\(upperName) \(singular)"
    }

    func posters(forGenre genre: String, using watch: WatchStore) -> [WatchTitle] {
        var found: [WatchTitle] = []
        var seen = Set<String>()
        for catalog in watch.shelfCatalogs(for: mediaType) {
            for title in catalogTitles[catalog.id] ?? []
            where title.genres.contains(where: { $0.caseInsensitiveCompare(genre) == .orderedSame }) {
                if seen.insert(title.id).inserted {
                    found.append(title)
                    if found.count == 2 { return found }
                }
            }
        }
        return found
    }

    func continueEntries(using watch: WatchStore) -> [WatchEntry] {
        guard let mediaType else { return watch.continueWatching }
        return watch.continueWatching.filter { $0.title.type == mediaType }
    }

    func isCatalogLoading(_ catalog: WatchCatalog) -> Bool {
        catalogTitles[catalog.id] == nil && !failedCatalogIDs.contains(catalog.id)
    }

    func allShelfCatalogsFailed(using watch: WatchStore) -> Bool {
        let catalogs = watch.shelfCatalogs(for: mediaType)
        return !catalogs.isEmpty && !isLoadingCatalogs && failedCatalogIDs.count >= catalogs.count
            && catalogs.allSatisfy { failedCatalogIDs.contains($0.id) }
    }
}

// MARK: - Supporting Shelf Items

private struct RankedTitle: Identifiable {
    var rank: Int
    var title: WatchTitle
    var id: String { title.id }
}

private struct GenreTileItem: Identifiable {
    var name: String
    var id: String { name }
}

// MARK: - Browse View

struct MacLCWatchBrowseView: View {
    @Environment(WatchStore.self) private var watch
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var section: MacLCSection
    var onOpenRoute: (MacLCWatchRoute) -> Void

    @State private var model: MacLCWatchBrowseModel
    @State private var availableHeight: CGFloat = 760

    init(section: MacLCSection, mediaType: WatchMediaType?, onOpenRoute: @escaping (MacLCWatchRoute) -> Void) {
        self.section = section
        self.onOpenRoute = onOpenRoute
        _model = State(initialValue: MacLCWatchBrowseModel.shared(section: section, mediaType: mediaType))
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var posterWidth: CGFloat { isCompact ? 110 : 150 }
    private var posterSize: CGSize { CGSize(width: posterWidth, height: posterWidth / MacLCMetrics.posterAspect) }
    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    private var trimmedSearch: String {
        app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isActiveSection: Bool {
        app.section == section
    }

    private var searchTaskID: String {
        isActiveSection ? trimmedSearch : ""
    }

    var body: some View {
        Group {
            if trimmedSearch.count >= 2 {
                searchResultsView
            } else if watch.shelfCatalogs(for: model.mediaType).isEmpty {
                noCatalogsView
            } else if model.allShelfCatalogsFailed(using: watch) {
                allFailedView
            } else {
                browseScrollView
            }
        }
        .navigationTitle(section.title)
        #if os(iOS)
        // A large title would sit on the carousel's picture.
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top } action: {
            availableHeight = $0
        }
        .task(id: watch.catalogs) {
            await model.reloadIfNeeded(using: watch)
        }
        .task(id: searchTaskID) {
            guard isActiveSection else { return }
            await model.performSearch(query: trimmedSearch, using: watch)
        }
        .onChange(of: watch.activeServices) {
            let hadSelected = model.selectedServiceCode != nil
            model.syncActiveServices(with: watch)
            if let service = model.selectedService(in: watch) {
                model.loadServiceCatalogsIfNeeded(for: service, using: watch)
            } else if hadSelected {
                Task { await model.reload(using: watch) }
            }
        }
        .onDisappear {
            model.cancelTasks()
        }
    }

    // MARK: - Main Scroll View

    private var browseScrollView: some View {
        let heroItems = model.heroItems(using: watch)
        let showsHero = !heroItems.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if showsHero {
                    MacLCWatchHeroView(items: heroItems, availableHeight: availableHeight)
                }

                if !watch.hasStreamSource {
                    noStreamSourceCallout
                        .padding(.horizontal, sideInset)
                }

                let continueEntries = model.continueEntries(using: watch)
                if !continueEntries.isEmpty {
                    MacLCWatchShelf(
                        "Continue Watching",
                        items: continueEntries,
                        placeholderSize: CGSize(width: isCompact ? 230 : 300, height: isCompact ? 129 : 169)
                    ) { entry in
                        MacLCWatchContinueCard(entry: entry) { title in
                            onOpenRoute(.title(title))
                        }
                    }
                }

                MacLCWatchServicesBar(selectedCode: model.selectedServiceCode) { code in
                    if reduceMotion {
                        model.selectService(code, using: watch)
                    } else {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            model.selectService(code, using: watch)
                        }
                    }
                }

                if let service = model.selectedService(in: watch) {
                    scopedContent(for: service)
                } else {
                    unscopedContent
                }
            }
            .padding(.top, showsHero ? 0 : 12)
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(.container, edges: showsHero ? .top : [])
        .modifier(ScrollEdgeModifier())
        .refreshable {
            await model.reload(using: watch)
        }
    }

    // MARK: - Unscoped Content

    @ViewBuilder
    private var unscopedContent: some View {
        let collections = watch.edit(for: model.mediaType)
        if !collections.isEmpty {
            MacLCWatchShelf(
                "The Edit",
                subtitle: editSubtitle,
                items: collections,
                placeholderSize: CGSize(width: isCompact ? 300 : 356, height: isCompact ? 190 : 216)
            ) { collection in
                MacLCWatchCollectionCard(collection: collection)
            }
            MacLCWatchSurpriseCard(collections: collections) { title in
                onOpenRoute(.title(title))
            }
        }

        let tops = model.topCatalogs(using: watch)
        ForEach(tops) { catalog in
            if !model.failedCatalogIDs.contains(catalog.id) {
                let heading = "Top 10 \(maclcWatchPlural(catalog.type))"
                let titles = (model.catalogTitles[catalog.id] ?? []).prefix(10)
                let ranked = Array(titles.enumerated()).map { RankedTitle(rank: $0.offset + 1, title: $0.element) }
                MacLCWatchShelf(
                    heading,
                    subtitle: catalog.isPrimaryAddon ? nil : catalog.addonName,
                    items: ranked,
                    isLoading: model.isCatalogLoading(catalog),
                    placeholderSize: posterSize,
                    seeAll: .catalog(catalog, genre: nil, heading: heading)
                ) { entry in
                    MacLCWatchPoster(title: entry.title, width: posterWidth, rank: entry.rank)
                }
            }
        }

        // Two of this week's collections as their titles, between the catalogs.
        if let first = collections.first {
            MacLCWatchSpotlightShelf(collection: first, posterWidth: posterWidth)
        }

        MacLCWatchBecauseYouWatchedShelf(mediaType: model.mediaType, posterWidth: posterWidth)

        let genres = watch.genres(for: model.mediaType)
        if !genres.isEmpty {
            let genreCatalog = genreDestinationCatalog(using: watch)
            MacLCWatchShelf(
                "Browse by Genre",
                items: genres.map { GenreTileItem(name: $0) },
                placeholderSize: CGSize(width: isCompact ? 164 : 196, height: isCompact ? 96 : 110)
            ) { genre in
                let heading = model.mediaType == "series"
                    ? "\(genre.name) TV Shows"
                    : "\(genre.name) Movies"
                MacLCWatchGenreTile(
                    genre: genre.name,
                    posters: model.posters(forGenre: genre.name, using: watch),
                    route: genreCatalog.map { .catalog($0, genre: genre.name, heading: heading) }
                )
            }
        }

        let topIDs = Set(tops.map(\.id))
        let otherCatalogs = watch.shelfCatalogs(for: model.mediaType).filter {
            !topIDs.contains($0.id) && !model.failedCatalogIDs.contains($0.id)
        }
        ForEach(Array(otherCatalogs.enumerated()), id: \.element.id) { index, catalog in
            if index == 2, collections.count > 1 {
                MacLCWatchSpotlightShelf(collection: collections[1], posterWidth: posterWidth)
            }
            let title = shelfHeading(for: catalog)
            let titles = model.catalogTitles[catalog.id] ?? []
            if model.isCatalogLoading(catalog) || !titles.isEmpty {
                MacLCWatchShelf(
                    title,
                    subtitle: catalog.isPrimaryAddon ? nil : catalog.addonName,
                    items: titles,
                    isLoading: model.isCatalogLoading(catalog),
                    placeholderSize: posterSize,
                    seeAll: .catalog(catalog, genre: nil, heading: title)
                ) { item in
                    MacLCWatchPoster(title: item, width: posterWidth)
                }
            }
        }
        if otherCatalogs.count <= 2, collections.count > 1 {
            MacLCWatchSpotlightShelf(collection: collections[1], posterWidth: posterWidth)
        }

        if let mediaType = model.mediaType, let top = watch.topCatalog(for: mediaType) ?? tops.first {
            ForEach(top.genres, id: \.self) { genre in
                if !model.genreShelfFailed.contains(genre) {
                    let heading = "Popular in \(genre)"
                    let titles = model.genreShelfTitles[genre]
                    MacLCWatchShelf(
                        heading,
                        subtitle: top.isPrimaryAddon ? nil : top.addonName,
                        items: titles ?? [],
                        isLoading: titles == nil,
                        placeholderSize: posterSize,
                        seeAll: .catalog(top, genre: genre, heading: heading)
                    ) { item in
                        MacLCWatchPoster(title: item, width: posterWidth)
                    }
                    .onAppear {
                        model.loadGenreShelfIfNeeded(genre, catalog: top, using: watch)
                    }
                }
            }
        }
    }

    // MARK: - Scoped Content

    @ViewBuilder
    private func scopedContent(for service: WatchService) -> some View {
        let allTitles = model.serviceTitles(for: service, using: watch)
        let isLoading = model.isServiceLoading(service, using: watch)

        if !isLoading && allTitles.isEmpty {
            ContentUnavailableView(
                "Nothing on \(service.name)",
                systemImage: "tv",
                description: Text("No titles are available for \(service.name) right now.")
            )
            .padding(.vertical, 32)
        } else {
            let topHeading = "Top on \(service.name)"
            let ranked = Array(allTitles.prefix(10).enumerated()).map {
                RankedTitle(rank: $0.offset + 1, title: $0.element)
            }
            let seeAllCatalog = model.mediaType.flatMap { watch.catalog(for: service, type: $0) }
            MacLCWatchShelf(
                topHeading,
                items: ranked,
                isLoading: isLoading && allTitles.isEmpty,
                placeholderSize: posterSize,
                seeAll: seeAllCatalog.map { .catalog($0, genre: nil, heading: topHeading) }
            ) { entry in
                MacLCWatchPoster(title: entry.title, width: posterWidth, rank: entry.rank)
            }

            let genres = serviceGenres(from: allTitles)
            ForEach(genres, id: \.self) { genre in
                let matched = allTitles.filter {
                    $0.genres.contains { $0.caseInsensitiveCompare(genre) == .orderedSame }
                }
                if matched.count >= 4 {
                    MacLCWatchShelf(
                        "\(service.name) · \(genre)",
                        items: matched,
                        placeholderSize: posterSize
                    ) { item in
                        MacLCWatchPoster(title: item, width: posterWidth)
                    }
                }
            }
        }
    }

    // MARK: - Callout & Empty States

    private var noStreamSourceCallout: some View {
        HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension")
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Add a stream add-on to play titles")
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            Button("Browse Add-ons") {
                app.section = .watchAddons
            }
            .maclcGlassButton()
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    private var noCatalogsView: some View {
        VStack(spacing: 16) {
            if !watch.hasStreamSource {
                noStreamSourceCallout
                    .padding(.horizontal, sideInset)
                    .padding(.top, 12)
            }
            ContentUnavailableView {
                Label("No Catalogs", systemImage: "film.stack")
            } description: {
                Text("Install an add-on with catalogs to see movies and shows here.")
            } actions: {
                Button("Browse Add-ons") {
                    app.section = .watchAddons
                }
                .maclcGlassButton(prominent: true)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var allFailedView: some View {
        let title = model.lastError?.title ?? "Can't Load Add-ons"
        let detail = model.lastError?.detail ?? "Check your internet connection and try again."
        let message = title == "Can't Load Add-ons" ? detail : "\(title). \(detail)"
        return ContentUnavailableView {
            Label("Can't Load Add-ons", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") {
                Task { await model.reload(using: watch) }
            }
            .maclcGlassButton()
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var searchResultsView: some View {
        if model.isSearching && model.searchSections == nil {
            VStack(spacing: 12) {
                ProgressView()
                Text("Searching…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let groups = model.searchSections, groups.isEmpty {
            ContentUnavailableView(
                "No Results for “\(model.activeSearchQuery)”",
                systemImage: "magnifyingglass",
                description: Text("Check the spelling or try a different search.")
            )
        } else if let groups = model.searchSections {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.name.isEmpty ? maclcWatchPlural(group.type) : group.name)
                                .font(.title2.bold())
                                .padding(.horizontal, sideInset)
                                .accessibilityAddTraits(.isHeader)

                            MacLCWatchPosterGrid(titles: group.titles)
                        }
                    }
                }
                .padding(.vertical, 16)
            }
        } else {
            Color.clear
        }
    }

    // MARK: - Helpers

    private var editSubtitle: String {
        let nextDate = watch.nextEditDate()
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return "New collections every week · Next on \(formatter.string(from: nextDate))"
    }

    private func shelfHeading(for catalog: WatchCatalog) -> String {
        let plural = maclcWatchPlural(catalog.type)
        if !plural.isEmpty, !catalog.name.localizedCaseInsensitiveContains(plural) {
            return "\(catalog.name) \(plural)"
        }
        return catalog.name
    }

    private func genreDestinationCatalog(using watch: WatchStore) -> WatchCatalog? {
        if let mediaType = model.mediaType {
            return watch.topCatalog(for: mediaType) ?? watch.shelfCatalogs(for: mediaType).first
        }
        return watch.topCatalog(for: "movie") ?? watch.shelfCatalogs(for: nil).first
    }

    private func serviceGenres(from titles: [WatchTitle]) -> [String] {
        var result = watch.genres(for: model.mediaType)
        var seen = Set(result.map { $0.lowercased() })
        for title in titles {
            for genre in title.genres where seen.insert(genre.lowercased()).inserted {
                result.append(genre)
            }
        }
        return result
    }
}

private struct ScrollEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
        content
        #else
        content.scrollEdgeEffectStyle(.soft, for: .top)
        #endif
    }
}

#Preview("Watch Browse") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCWatchBrowseView(section: .watchHome, mediaType: nil) { _ in }
    }
    .maclcEnvironment(app)
}
