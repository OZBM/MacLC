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

/* Movie and TV show detail page for macOS, iPadOS, iPhone and visionOS.
 * Reads WatchStore from the environment, loads full WatchMeta and related
 * titles asynchronously, presents wide two-column details (or stacked on
 * compact widths), scenes viewer, trailers, episodes and stream picker. */

import Foundation
import SwiftUI

private struct MacLCStreamPickerRequest: Identifiable {
    let id = UUID()
    var title: WatchTitle
    var episode: WatchEpisode?
    var resumeAt: Double?
}

private struct MacLCSceneViewerRequest: Identifiable {
    let id = UUID()
    var urls: [URL]
    var initialIndex: Int
}

public struct MacLCWatchTitleView: View {
    @Environment(WatchStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    public var title: WatchTitle
    public var playNow: Bool

    @State private var meta: WatchMeta?
    @State private var asksForSupport = false
    @State private var isLoadingMeta = true
    @State private var metaError: WatchError?
    @State private var related: [WatchTitle] = []
    @State private var selectedSeason = 1
    @State private var didPickInitialSeason = false
    @State private var isSummaryExpanded = false
    @State private var summaryShownHeight: CGFloat = 0
    @State private var summaryFullHeight: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var loadedSceneURLs: Set<URL> = []
    @State private var failedSceneURLs: Set<URL> = []
    @State private var sceneViewerRequest: MacLCSceneViewerRequest?
    @State private var streamPickerRequest: MacLCStreamPickerRequest?
    /// The stream chosen in the picker, started once its sheet is gone: the
    /// player cannot be presented while the sheet is still on screen.
    @State private var pendingPlay: (stream: WatchStream, request: MacLCStreamPickerRequest, at: Double?)?
    @State private var handledPlayNow = false
    @State private var reloadToken = 0

    private func startPendingPlay() {
        guard let play = pendingPlay else { return }
        pendingPlay = nil
        store.play(play.stream, title: play.request.title, episode: play.request.episode, resumeAt: play.at)
        MacLCWatchSubtitles.attach(app: app, title: play.request.title, episode: play.request.episode)
    }

    public init(title: WatchTitle, playNow: Bool = false) {
        self.title = title
        self.playNow = playNow
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var isWideLayout: Bool {
        !isCompact && (containerWidth == 0 || containerWidth >= 760)
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    private var effectiveTitle: WatchTitle {
        meta?.title ?? title
    }

    private var entry: WatchEntry? {
        store.entry(for: effectiveTitle)
    }

    private var isFavorite: Bool {
        store.isFavorite(effectiveTitle)
    }

    private var isSeries: Bool {
        effectiveTitle.isSeries || !(meta?.episodes.isEmpty ?? true)
    }

    private var backgroundURL: URL? {
        effectiveTitle.backgroundURL ?? effectiveTitle.posterURL
    }

    private var summaryText: String {
        effectiveTitle.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var summaryIsTruncated: Bool {
        !summaryText.isEmpty && summaryFullHeight > summaryShownHeight + 2
    }

    private var trailerID: String? {
        guard let id = meta?.trailerYouTubeID, !id.isEmpty else { return nil }
        return id
    }

    private var trailerIDs: [String] {
        meta?.trailerYouTubeIDs ?? []
    }

    private var allSceneURLs: [URL] {
        meta?.sceneURLs ?? []
    }

    private var visibleSceneURLs: [URL] {
        allSceneURLs.filter { loadedSceneURLs.contains($0) && !failedSceneURLs.contains($0) }
    }

    private var pendingSceneURLs: [URL] {
        allSceneURLs.filter { !loadedSceneURLs.contains($0) && !failedSceneURLs.contains($0) }
    }

    private var seasons: [Int] {
        meta?.seasons ?? []
    }

    private var currentSeasonEpisodes: [WatchEpisode] {
        (meta?.episodes ?? [])
            .filter { $0.season == selectedSeason }
            .sorted { $0.episode < $1.episode }
    }

    /// "2019 · Drama, Fantasy · ★ 8.4 · 142 min"
    private var factsLine: String {
        var parts: [String] = []
        if let release = effectiveTitle.releaseInfo, !release.isEmpty {
            parts.append(release)
        }
        if !effectiveTitle.genres.isEmpty {
            parts.append(effectiveTitle.genres.prefix(3).joined(separator: ", "))
        }
        if let rating = effectiveTitle.imdbRating, !rating.isEmpty {
            parts.append(rating.contains("★") ? rating : "★ \(rating)")
        }
        if let runtime = effectiveTitle.runtime, !runtime.isEmpty {
            parts.append(runtime)
        }
        return parts.joined(separator: " · ")
    }

    private var formattedReleasedDate: String? {
        if let released = meta?.released {
            return released.formatted(date: .long, time: .omitted)
        }
        if let info = effectiveTitle.releaseInfo, !info.isEmpty {
            return info
        }
        return nil
    }

    private var formattedRating: String? {
        guard let rating = effectiveTitle.imdbRating, !rating.isEmpty else { return nil }
        return rating.contains("★") ? "\(rating) IMDb" : "★ \(rating) IMDb"
    }

    private var hasDetailsContent: Bool {
        formattedReleasedDate != nil
            || !(effectiveTitle.runtime?.isEmpty ?? true)
            || formattedRating != nil
            || !(meta?.country?.isEmpty ?? true)
            || !(meta?.awards?.isEmpty ?? true)
            || !effectiveTitle.genres.isEmpty
            || !(meta?.directors.isEmpty ?? true)
            || !(meta?.writers.isEmpty ?? true)
            || !(meta?.cast.isEmpty ?? true)
    }

    private var playDescriptor: (label: String, symbol: String, remaining: String?, fraction: Double?, canStartOver: Bool) {
        if !isSeries {
            let movieProgress = entry?.progress(for: effectiveTitle.id) ?? entry?.progress.first
            let isResumable = entry?.resume?.kind == .resume
                || (movieProgress.map { !$0.isWatched && $0.fraction > 0.01 } ?? false)
            if isResumable {
                let remaining = resumeRemainingText(entry: entry, progress: movieProgress)
                let fraction = movieProgress?.fraction ?? entry?.fraction
                return ("Resume", "play.fill", remaining, fraction, true)
            }
            if entry?.isWatched == true || movieProgress?.isWatched == true {
                return ("Play Again", "arrow.counterclockwise", nil, nil, false)
            }
            return ("Play", "play.fill", nil, nil, false)
        }

        if let resume = entry?.resume {
            let epLabel = "S\(resume.season), E\(resume.episode)"
            if resume.kind == .resume {
                let prog = resume.progress ?? entry?.progress(for: resume.videoID)
                let remaining = resumeRemainingText(entry: entry, progress: prog)
                return ("Resume \(epLabel)", "play.fill", remaining, prog?.fraction, true)
            }
            return ("Play \(epLabel)", "play.fill", nil, nil, false)
        }

        if let first = firstPlayableEpisode, first.season >= 1, first.episode >= 1 {
            return ("Play \(first.shortLabel)", "play.fill", nil, nil, false)
        }
        return ("Play", "play.fill", nil, nil, false)
    }

    private var firstPlayableEpisode: WatchEpisode? {
        let episodes = meta?.episodes ?? []
        let regular = episodes.filter { $0.season >= 1 }
        return (regular.isEmpty ? episodes : regular).min { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    public var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: isCompact ? 24 : 32) {
                heroBanner

                if asksForSupport {
                    MacLCSupportAskCard {
                        app.openSupport()
                        withAnimation(.smooth) { asksForSupport = false }
                    } dismiss: {
                        withAnimation(.smooth) { asksForSupport = false }
                    }
                    .padding(.horizontal, sideInset)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                overviewAndDetailsSection

                if let metaError {
                    errorSection(metaError)
                } else if isSeries {
                    episodesSection
                }

                if !visibleSceneURLs.isEmpty {
                    scenesSection
                }

                if trailerIDs.count > 1 {
                    trailersSection
                }

                if !related.isEmpty {
                    MacLCWatchShelf(
                        String(localized: "More Like This"),
                        items: related,
                        placeholderSize: CGSize(width: isCompact ? 120 : 150, height: isCompact ? 180 : 225)
                    ) { item in
                        MacLCWatchPoster(title: item, width: isCompact ? 120 : 150)
                    }
                }
            }
            .padding(.bottom, 48)
        }
        .background {
            sceneProbeView
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            if abs(newWidth - containerWidth) > 1 {
                containerWidth = newWidth
            }
        }
        #if !os(visionOS)
        .scrollEdgeEffectStyle(.soft, for: .top)
        #endif
        .ignoresSafeArea(.container, edges: .top)
        .navigationTitle(effectiveTitle.name)
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: "\(title.id)#\(reloadToken)") {
            await loadTitleData()
        }
        .onAppear {
            triggerPlayNowIfReady()
            // Not when the person came to play right away.
            if !playNow, !asksForSupport, app.askForSupport() {
                withAnimation(.smooth.delay(1.2)) { asksForSupport = true }
            }
        }
        .sheet(item: $streamPickerRequest, onDismiss: startPendingPlay) { request in
            MacLCWatchStreamPicker(title: request.title, episode: request.episode, resumeAt: request.resumeAt) { stream, at in
                pendingPlay = (stream, request, at)
            }
        }
        .sheet(item: $sceneViewerRequest) { request in
            MacLCWatchSceneViewer(
                title: effectiveTitle.name,
                urls: request.urls,
                initialIndex: request.initialIndex
            )
            #if !os(macOS)
            .presentationSizing(.page)
            #endif
        }
    }

    // MARK: - Hero Banner

    private var heroBanner: some View {
        ZStack(alignment: .bottomLeading) {
            headerArtwork(height: isCompact ? 340 : 440)
                .overlay { heroScrim }

            titleHeading(onDark: true)
                .padding(.horizontal, sideInset)
                .padding(.bottom, isCompact ? 18 : 28)
                .padding(.top, 96)
        }
        .frame(maxWidth: .infinity)
    }

    private var heroScrim: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.28), location: 0.5),
                    .init(color: .black.opacity(0.82), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.45), location: 0.0),
                    .init(color: .clear, location: 0.55),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .allowsHitTesting(false)
    }

    private func headerArtwork(height: CGFloat) -> some View {
        Rectangle()
            .fill(.quaternary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                MacLCAsyncImage(url: backgroundURL) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: isSeries ? "tv" : "film")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .clipped()
            .backgroundExtensionEffect()
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func titleHeading(onDark: Bool) -> some View {
        if let logoURL = effectiveTitle.logoURL {
            MacLCAsyncImage(url: logoURL) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: isCompact ? 260 : 380, maxHeight: isCompact ? 80 : 112, alignment: .leading)
                        .accessibilityLabel(effectiveTitle.name)
                } else {
                    plainTitleText(onDark: onDark)
                }
            }
            .accessibilityAddTraits(.isHeader)
        } else {
            plainTitleText(onDark: onDark)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func plainTitleText(onDark: Bool) -> some View {
        Text(effectiveTitle.name)
            .font(isCompact ? .title.bold() : .largeTitle.bold())
            .foregroundStyle(onDark ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .lineLimit(2)
    }

    // MARK: - Overview & Details Columns

    @ViewBuilder
    private var overviewAndDetailsSection: some View {
        if isWideLayout {
            let detailsWidth = containerWidth > 0 ? min(max(containerWidth * 0.36, 320), 420) : 360
            HStack(alignment: .top, spacing: 32) {
                overviewColumn(stackedActions: false)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if hasDetailsContent || isLoadingMeta {
                    detailsPanel
                        .frame(width: detailsWidth, alignment: .topLeading)
                }
            }
            .padding(.horizontal, sideInset)
        } else {
            VStack(alignment: .leading, spacing: 24) {
                overviewColumn(stackedActions: isCompact)

                if hasDetailsContent || isLoadingMeta {
                    detailsPanel
                }
            }
            .padding(.horizontal, sideInset)
        }
    }

    private func overviewColumn(stackedActions: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !factsLine.isEmpty {
                Text(factsLine)
                    .font(isCompact ? .subheadline : .callout)
                    .foregroundStyle(.secondary)
            }

            resumeStatusView

            actionButtons(stacked: stackedActions)

            summaryView
        }
    }

    @ViewBuilder
    private var resumeStatusView: some View {
        let state = playDescriptor
        if state.remaining != nil || (state.fraction ?? 0) > 0.01 {
            VStack(alignment: .leading, spacing: 6) {
                if let remaining = state.remaining {
                    Text(remaining)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if let fraction = state.fraction, fraction > 0.01 {
                    ProgressView(value: min(max(fraction, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                        .frame(maxWidth: isCompact ? .infinity : 260)
                }
            }
        }
    }

    @ViewBuilder
    private var summaryView: some View {
        if !summaryText.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(summaryText)
                    .font(.body)
                    .lineSpacing(4)
                    .foregroundStyle(.primary)
                    .lineLimit(isSummaryExpanded ? nil : (isWideLayout ? 6 : 4))
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        if !isSummaryExpanded { summaryShownHeight = $0 }
                    }
                    .background(alignment: .topLeading) {
                        Text(summaryText)
                            .font(.body)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                summaryFullHeight = $0
                            }
                    }

                if summaryIsTruncated || isSummaryExpanded {
                    Button(isSummaryExpanded ? "Less" : "More") {
                        if reduceMotion {
                            isSummaryExpanded.toggle()
                        } else {
                            withAnimation(.snappy) { isSummaryExpanded.toggle() }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
                    .accessibilityLabel(isSummaryExpanded ? "Show less description" : "Show full description")
                }
            }
        }
    }

    @ViewBuilder
    private func actionButtons(stacked: Bool) -> some View {
        let state = playDescriptor
        let favoriteLabel = isFavorite ? "Remove from Favorites" : "Add to Favorites"

        let playButton = Button(action: playPressed) {
            Label(state.label, systemImage: state.symbol)
                .frame(maxWidth: stacked ? .infinity : nil)
        }
        .maclcGlassButton(prominent: true)
        .controlSize(.large)
        .accessibilityLabel(state.remaining.map { "\(state.label), \($0)" } ?? state.label)

        let secondaryButtons = HStack(spacing: 10) {
            if let trailerID {
                Button {
                    store.playTrailer(youTubeID: trailerID, title: effectiveTitle)
                } label: {
                    Label("Trailer", systemImage: "film")
                }
                .maclcGlassButton()
                .controlSize(.large)
                .accessibilityLabel("Play Trailer")
            }

            Button {
                store.toggleFavorite(effectiveTitle)
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundStyle(isFavorite ? AnyShapeStyle(.pink) : AnyShapeStyle(.primary))
                    .frame(width: 22, height: 22)
            }
            .maclcGlassButton()
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .accessibilityLabel(favoriteLabel)

            Menu {
                MacLCWatchTitleMenu(title: effectiveTitle)

                if state.canStartOver {
                    Button {
                        startOverPressed()
                    } label: {
                        Label("Start Over", systemImage: "arrow.counterclockwise")
                    }
                }

                if isSeries, !currentSeasonEpisodes.isEmpty {
                    Divider()
                    let target = releasedEpisodesInCurrentSeason
                    let allWatched = !target.isEmpty && target.allSatisfy {
                        entry?.progress(for: $0.id)?.isWatched == true
                    }
                    let seasonName = selectedSeason == 0 ? String(localized: "Specials") : String(localized: "Season \(selectedSeason)")
                    Button {
                        store.markWatched(effectiveTitle, episodes: target, !allWatched)
                    } label: {
                        allWatched
                            ? Label("Mark \(seasonName) as Unwatched", systemImage: "eye.slash")
                            : Label("Mark \(seasonName) as Watched", systemImage: "checkmark.circle")
                    }
                }
            } label: {
                // Same box as the heart, so both circles match.
                Image(systemName: "ellipsis")
                    .frame(width: 22, height: 22)
            }
            .menuIndicator(.hidden)
            .maclcGlassButton()
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .accessibilityLabel("More Options")
        }

        MacLCGlassGroup(spacing: 10) {
            if stacked {
                VStack(alignment: .leading, spacing: 10) {
                    playButton
                    secondaryButtons
                }
            } else {
                HStack(spacing: 10) {
                    playButton
                    secondaryButtons
                }
            }
        }
    }

    // MARK: - Details Glass Panel

    private var detailsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Details")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            if isLoadingMeta && !hasDetailsContent {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<4, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary)
                            .frame(maxWidth: index.isMultiple(of: 2) ? 200 : 260)
                            .frame(height: 14)
                    }
                }
                .accessibilityHidden(true)
            } else {
                detailsFactsList

                if !effectiveTitle.genres.isEmpty {
                    genresGroup
                }

                if let directors = meta?.directors, !directors.isEmpty {
                    peopleGroup(label: String(localized: "Directed by"), names: directors, role: .director)
                }

                if let writers = meta?.writers, !writers.isEmpty {
                    peopleGroup(label: String(localized: "Written by"), names: writers, role: .writer)
                }

                if let cast = meta?.cast, !cast.isEmpty {
                    peopleGroup(label: String(localized: "Starring"), names: cast, role: .actor)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .maclcGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private var detailsFactsList: some View {
        let items: [(label: String, value: String)] = [
            formattedReleasedDate.map { ("Released", $0) },
            effectiveTitle.runtime.flatMap { $0.isEmpty ? nil : ("Runtime", $0) },
            formattedRating.map { ("Rating", $0) },
            meta?.country.flatMap { $0.isEmpty ? nil : ("Country", $0) },
            meta?.awards.flatMap { $0.isEmpty ? nil : ("Awards", $0) },
        ].compactMap { $0 }

        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items, id: \.label) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(item.value)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var genresGroup: some View {
        let topCatalog = store.topCatalog(for: effectiveTitle.type)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Genres")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            MacLCWatchFlowLayout(spacing: 8) {
                ForEach(effectiveTitle.genres, id: \.self) { genre in
                    if let topCatalog,
                       let matchedGenre = topCatalog.genres.first(where: {
                           $0.caseInsensitiveCompare(genre) == .orderedSame
                       }) {
                        NavigationLink(
                            value: MacLCWatchRoute.catalog(topCatalog, genre: matchedGenre, heading: genre)
                        ) {
                            Text(genre)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .maclcGlassCapsule(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .maclcHover()
                        .accessibilityLabel("\(genre), browse \(maclcWatchPlural(effectiveTitle.type))")
                    } else {
                        Text(genre)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                }
            }
        }
    }

    private func peopleGroup(label: String, names: [String], role: MacLCWatchPersonRole) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            MacLCWatchFlowLayout(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    NavigationLink(value: MacLCWatchRoute.person(name: name, role: role)) {
                        HStack(spacing: 6) {
                            MacLCWatchInitialsCircle(
                                name: name,
                                size: 22,
                                font: .caption2.weight(.semibold)
                            )
                            Text(name)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 10)
                        .padding(.vertical, 4)
                        .maclcGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .maclcHover()
                    .accessibilityLabel("\(name), \(role.displayTitle)")
                }
            }
        }
    }

    // MARK: - Scenes

    @ViewBuilder
    private var sceneProbeView: some View {
        if !pendingSceneURLs.isEmpty {
            HStack(spacing: 0) {
                ForEach(pendingSceneURLs, id: \.self) { url in
                    MacLCAsyncImage(url: url) { phase in
                        switch phase {
                        case .success:
                            Color.clear
                                .frame(width: 1, height: 1)
                                .onAppear { loadedSceneURLs.insert(url) }
                        case .failure:
                            Color.clear
                                .frame(width: 1, height: 1)
                                .onAppear { failedSceneURLs.insert(url) }
                        case .empty:
                            Color.clear
                                .frame(width: 1, height: 1)
                        @unknown default:
                            Color.clear
                                .frame(width: 1, height: 1)
                        }
                    }
                }
            }
            .opacity(0.001)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var scenesSection: some View {
        let scenes = visibleSceneURLs
        let cardWidth: CGFloat = isCompact ? 240 : 300
        // Wider than the 16:9 stills: filling it crops the letterbox bars of scope trailers.
        let cardHeight: CGFloat = cardWidth / 2.2

        return VStack(alignment: .leading, spacing: 12) {
            Text("Scenes")
                .font(.title3.bold())
                .padding(.horizontal, sideInset)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 16) {
                    ForEach(Array(scenes.enumerated()), id: \.element) { index, url in
                        Button {
                            sceneViewerRequest = MacLCSceneViewerRequest(urls: scenes, initialIndex: index)
                        } label: {
                            MacLCAsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: cardWidth, height: cardHeight)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
                                case .failure:
                                    Color.clear
                                        .frame(width: 0, height: 0)
                                        .onAppear { failedSceneURLs.insert(url) }
                                case .empty:
                                    RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                                        .fill(.quaternary)
                                        .frame(width: cardWidth, height: cardHeight)
                                @unknown default:
                                    EmptyView()
                                }
                            }
                            .maclcCardShadow(opacity: 0.14)
                        }
                        .buttonStyle(.plain)
                        .maclcHover()
                        .accessibilityLabel("Scene \(index + 1) of \(scenes.count)")
                        .accessibilityHint("Opens full-size viewer")
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, sideInset)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    // MARK: - Trailers

    private var trailersSection: some View {
        let cardWidth: CGFloat = isCompact ? 220 : 260
        let cardHeight: CGFloat = cardWidth * 9 / 16

        return VStack(alignment: .leading, spacing: 12) {
            Text("Trailers")
                .font(.title3.bold())
                .padding(.horizontal, sideInset)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(trailerIDs.enumerated()), id: \.element) { index, ytID in
                        Button {
                            store.playTrailer(youTubeID: ytID, title: effectiveTitle)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                MacLCArtwork(
                                    url: URL(string: "https://i.ytimg.com/vi/\(ytID)/hqdefault.jpg"),
                                    symbol: "film",
                                    cornerRadius: MacLCMetrics.corner
                                )
                                .frame(width: cardWidth, height: cardHeight)
                                .clipped()
                                .overlay {
                                    Image(systemName: "play.fill")
                                        .font(.title3)
                                        .foregroundStyle(.white)
                                        .padding(12)
                                        .maclcGlass(in: Circle())
                                }
                                .maclcCardShadow(cornerRadius: 0, opacity: 0.16)

                                Text("Trailer \(index + 1)")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                            }
                            .frame(width: cardWidth, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .maclcHover()
                        .accessibilityLabel("Play Trailer \(index + 1)")
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, sideInset)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    // MARK: - Error State

    private func errorSection(_ error: WatchError) -> some View {
        ContentUnavailableView {
            Label(error.title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(error.detail)
        } actions: {
            Button("Try Again") {
                reloadToken += 1
            }
            .maclcGlassButton()
        }
        .padding(.horizontal, sideInset)
        .padding(.vertical, 16)
    }

    // MARK: - Episodes

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Episodes")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)

                if !seasons.isEmpty {
                    Picker("Season", selection: $selectedSeason) {
                        ForEach(seasons, id: \.self) { season in
                            Text(season == 0 ? String(localized: "Specials") : String(localized: "Season \(season)")).tag(season)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("Season")
                }

                Spacer(minLength: 0)

                if !currentSeasonEpisodes.isEmpty {
                    Text(currentSeasonEpisodes.count == 1 ? "1 episode" : "\(currentSeasonEpisodes.count) episodes")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, sideInset)

            if isLoadingMeta && (meta?.episodes.isEmpty ?? true) {
                episodePlaceholders
            } else if currentSeasonEpisodes.isEmpty {
                Text("No episodes available for this season.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, sideInset)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(currentSeasonEpisodes.enumerated()), id: \.element.id) { index, episode in
                        MacLCWatchEpisodeRow(
                            episode: episode,
                            progress: entry?.progress(for: episode.id),
                            isCompact: isCompact,
                            onActivate: { openEpisode(episode) },
                            onToggleWatched: { watched in
                                store.markWatched(effectiveTitle, episodes: [episode], watched)
                            }
                        )
                        .padding(.vertical, 12)

                        if index < currentSeasonEpisodes.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, sideInset)
                .id("season-\(selectedSeason)")
                .maclcTabContent(id: selectedSeason)
            }
        }
    }

    private var episodePlaceholders: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                        .fill(.quaternary)
                        .frame(width: isCompact ? 132 : 216, height: isCompact ? 74 : 122)

                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary)
                            .frame(maxWidth: 200)
                            .frame(height: 15)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary.opacity(0.7))
                            .frame(maxWidth: 320)
                            .frame(height: 12)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary.opacity(0.5))
                            .frame(maxWidth: 240)
                            .frame(height: 12)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, sideInset)
        .accessibilityHidden(true)
    }

    // MARK: - Loading & Actions

    private func loadTitleData() async {
        isLoadingMeta = true
        metaError = nil
        loadedSceneURLs = []
        failedSceneURLs = []

        do {
            let loaded = try await store.meta(for: title)
            if Task.isCancelled { return }
            meta = loaded
            isLoadingMeta = false
            pickInitialSeasonIfNeeded(loaded)
            triggerPlayNowIfReady()

            let relatedTitles = await store.related(to: loaded.title)
            if !Task.isCancelled {
                related = relatedTitles.filter { $0.id != title.id }
            }
        } catch is CancellationError {
            return
        } catch let error as WatchError {
            metaError = error
            isLoadingMeta = false
            triggerPlayNowIfReady()
        } catch {
            metaError = WatchError(title: "Couldn't Load Details", detail: error.localizedDescription)
            isLoadingMeta = false
            triggerPlayNowIfReady()
        }
    }

    private func pickInitialSeasonIfNeeded(_ loaded: WatchMeta) {
        guard !didPickInitialSeason else { return }
        let available = loaded.seasons
        guard !available.isEmpty else { return }
        didPickInitialSeason = true

        if let resumeSeason = entry?.resume?.season, available.contains(resumeSeason) {
            selectedSeason = resumeSeason
        } else if available.contains(1) {
            selectedSeason = 1
        } else if let first = available.first {
            selectedSeason = first
        }
    }

    private var releasedEpisodesInCurrentSeason: [WatchEpisode] {
        let now = Date()
        let released = currentSeasonEpisodes.filter { $0.released.map { $0 <= now } ?? true }
        return released.isEmpty ? currentSeasonEpisodes : released
    }

    private func triggerPlayNowIfReady() {
        guard playNow, !handledPlayNow else { return }
        if !isSeries || entry?.resume != nil || !isLoadingMeta {
            handledPlayNow = true
            playPressed()
        }
    }

    private func playPressed() {
        if !isSeries {
            if let resume = entry?.resume, resume.kind == .resume {
                let pos = resume.progress?.position ?? entry?.progress(for: effectiveTitle.id)?.position
                streamPickerRequest = MacLCStreamPickerRequest(
                    title: effectiveTitle,
                    episode: nil,
                    resumeAt: (pos ?? 0) > 0 ? pos : nil
                )
                return
            }
            if let prog = entry?.progress(for: effectiveTitle.id) ?? entry?.progress.first,
               !prog.isWatched, prog.position > 0 {
                streamPickerRequest = MacLCStreamPickerRequest(
                    title: effectiveTitle,
                    episode: nil,
                    resumeAt: prog.position
                )
                return
            }
            streamPickerRequest = MacLCStreamPickerRequest(title: effectiveTitle, episode: nil, resumeAt: nil)
            return
        }

        if let resume = entry?.resume {
            let episode = matchingEpisode(for: resume)
                ?? WatchEpisode(id: resume.videoID, season: resume.season, episode: resume.episode, name: resume.episodeName)
            let resumeAt: Double? = if resume.kind == .resume {
                resume.progress?.position ?? entry?.progress(for: resume.videoID)?.position
            } else {
                nil
            }
            streamPickerRequest = MacLCStreamPickerRequest(
                title: effectiveTitle,
                episode: episode,
                resumeAt: (resumeAt ?? 0) > 0 ? resumeAt : nil
            )
            return
        }

        streamPickerRequest = MacLCStreamPickerRequest(
            title: effectiveTitle,
            episode: firstPlayableEpisode,
            resumeAt: nil
        )
    }

    private func startOverPressed() {
        if !isSeries {
            streamPickerRequest = MacLCStreamPickerRequest(title: effectiveTitle, episode: nil, resumeAt: nil)
        } else if let resume = entry?.resume {
            let episode = matchingEpisode(for: resume)
                ?? WatchEpisode(id: resume.videoID, season: resume.season, episode: resume.episode, name: resume.episodeName)
            streamPickerRequest = MacLCStreamPickerRequest(title: effectiveTitle, episode: episode, resumeAt: nil)
        } else {
            streamPickerRequest = MacLCStreamPickerRequest(title: effectiveTitle, episode: firstPlayableEpisode, resumeAt: nil)
        }
    }

    private func openEpisode(_ episode: WatchEpisode) {
        let prog = entry?.progress(for: episode.id)
        let resumeAt = (prog.map { !$0.isWatched && $0.position > 0 } == true) ? prog?.position : nil
        streamPickerRequest = MacLCStreamPickerRequest(title: effectiveTitle, episode: episode, resumeAt: resumeAt)
    }

    private func matchingEpisode(for resume: WatchResume) -> WatchEpisode? {
        meta?.episodes.first {
            $0.id == resume.videoID || ($0.season == resume.season && $0.episode == resume.episode)
        }
    }

    private func resumeRemainingText(entry: WatchEntry?, progress: WatchProgress?) -> String? {
        if let progress, progress.remaining > 0 {
            return maclcWatchFormatRemaining(progress.remaining)
        }
        if let detail = entry?.resume?.detailText, !detail.isEmpty {
            return detail
        }
        return nil
    }
}

// MARK: - Wrapping Flow Layout

private struct MacLCWatchFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let itemProposal = maxWidth.isFinite ? ProposedViewSize(width: maxWidth, height: nil) : .unspecified
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if x > 0 && x + size.width > maxWidth {
                maxLineWidth = max(maxLineWidth, x - spacing)
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }

        if x > 0 {
            maxLineWidth = max(maxLineWidth, x - spacing)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : maxLineWidth, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let itemProposal = ProposedViewSize(width: bounds.width, height: nil)
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height)
            )
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

// MARK: - Scene Viewer

private struct MacLCWatchSceneViewer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var title: String
    var urls: [URL]
    @State private var currentIndex: Int

    init(title: String, urls: [URL], initialIndex: Int) {
        self.title = title
        self.urls = urls
        let clamped = urls.isEmpty ? 0 : min(max(initialIndex, 0), urls.count - 1)
        _currentIndex = State(initialValue: clamped)
    }

    private var canGoPrevious: Bool { currentIndex > 0 }
    private var canGoNext: Bool { currentIndex < urls.count - 1 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            #if os(macOS)
            if urls.indices.contains(currentIndex) {
                sceneImage(url: urls[currentIndex], index: currentIndex)
                    .id(urls[currentIndex])
                    .padding(.horizontal, 64)
                    .padding(.vertical, 56)
            }
            #else
            TabView(selection: $currentIndex) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    sceneImage(url: url, index: index)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 56)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            #endif

            VStack {
                topBar
                Spacer()
                #if os(macOS)
                if urls.count > 1 {
                    pageIndicator
                }
                #endif
            }
            .padding(20)

            #if os(macOS)
            if urls.count > 1 {
                HStack {
                    navigationButton(
                        symbol: "chevron.left",
                        label: String(localized: "Previous Scene"),
                        enabled: canGoPrevious,
                        shortcut: .leftArrow,
                        action: goPrevious
                    )
                    Spacer()
                    navigationButton(
                        symbol: "chevron.right",
                        label: String(localized: "Next Scene"),
                        enabled: canGoNext,
                        shortcut: .rightArrow,
                        action: goNext
                    )
                }
                .padding(.horizontal, 20)
            }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 820, idealWidth: 1040, minHeight: 520, idealHeight: 640)
        #endif
    }

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if urls.count > 1 {
                    Text("Scene \(currentIndex + 1) of \(urls.count)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .maclcGlassCapsule()

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 22, height: 22)
            }
            .maclcGlassButton()
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
        }
    }

    #if os(macOS)
    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(urls.indices, id: \.self) { index in
                Button {
                    select(index)
                } label: {
                    Circle()
                        .fill(index == currentIndex ? Color.white : Color.white.opacity(0.35))
                        .frame(width: 8, height: 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scene \(index + 1)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .maclcGlassCapsule()
    }

    private func navigationButton(
        symbol: String,
        label: String,
        enabled: Bool,
        shortcut: KeyEquivalent,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        .maclcGlassButton()
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .keyboardShortcut(shortcut, modifiers: [])
        .accessibilityLabel(label)
    }

    private func goPrevious() {
        guard canGoPrevious else { return }
        select(currentIndex - 1)
    }

    private func goNext() {
        guard canGoNext else { return }
        select(currentIndex + 1)
    }

    private func select(_ index: Int) {
        if reduceMotion {
            currentIndex = index
        } else {
            withAnimation(.snappy) {
                currentIndex = index
            }
        }
    }
    #endif

    private func sceneImage(url: URL, index: Int) -> some View {
        MacLCAsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
                    .accessibilityLabel("Scene \(index + 1) of \(urls.count)")
            case .failure:
                ContentUnavailableView("Couldn't Load Scene", systemImage: "photo")
                    .foregroundStyle(.white.opacity(0.8))
            case .empty:
                ProgressView()
                    .tint(.white)
            @unknown default:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Episode Row

private struct MacLCWatchEpisodeRow: View {
    var episode: WatchEpisode
    var progress: WatchProgress?
    var isCompact: Bool
    var onActivate: () -> Void
    var onToggleWatched: (Bool) -> Void

    private var isWatched: Bool {
        progress?.isWatched == true
    }

    private var fraction: Double {
        guard let progress, !progress.isWatched, progress.fraction > 0.01 else { return 0 }
        return min(progress.fraction, 1)
    }

    private var headingText: String {
        let baseName = episode.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if episode.episode > 0 {
            if let baseName, !baseName.isEmpty {
                return "\(episode.episode). \(baseName)"
            }
            return String(localized: "Episode \(episode.episode)")
        }
        if let baseName, !baseName.isEmpty {
            return baseName
        }
        return episode.shortLabel
    }

    private var airDateText: String? {
        guard let released = episode.released else { return nil }
        if released > Date() { return String(localized: "Upcoming") }
        return released.formatted(date: .abbreviated, time: .omitted)
    }

    private var overviewText: String? {
        guard let overview = episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines),
              !overview.isEmpty else {
            return nil
        }
        return overview
    }

    var body: some View {
        Button(action: onActivate) {
            if isCompact {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        thumbnail(width: 132, height: 74)
                        headerMetadata
                        Spacer(minLength: 0)
                    }
                    if let overviewText {
                        Text(overviewText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
                .contentShape(.rect)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    thumbnail(width: 216, height: 122)

                    VStack(alignment: .leading, spacing: 6) {
                        headerMetadata
                        if let overviewText {
                            Text(overviewText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .maclcHover()
        .contextMenu {
            Button(action: onActivate) {
                Label("Choose a Version…", systemImage: "play.fill")
            }
            Button {
                onToggleWatched(!isWatched)
            } label: {
                isWatched
                    ? Label("Mark as Unwatched", systemImage: "eye.slash")
                    : Label("Mark as Watched", systemImage: "checkmark.circle")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(accessibilityValueText)
    }

    private func thumbnail(width: CGFloat, height: CGFloat) -> some View {
        MacLCArtwork(url: episode.thumbnailURL, symbol: "tv", cornerRadius: MacLCMetrics.corner)
            .frame(width: width, height: height)
            .clipped()
            .opacity(isWatched ? 0.65 : 1)
            .overlay(alignment: .topTrailing) {
                if isWatched {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.tint)
                        .padding(7)
                        .maclcGlass(in: .circle)
                        .padding(4)
                        .accessibilityLabel("Watched")
                }
            }
            .overlay(alignment: .bottom) {
                if fraction > 0 {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(.white)
                        .padding(8)
                }
            }
    }

    private var headerMetadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(headingText)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let airDateText {
                Text(airDateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var accessibilityLabelText: String {
        var parts = [episode.shortLabel, headingText]
        if let airDateText { parts.append(airDateText) }
        if let overviewText { parts.append(overviewText) }
        return parts.joined(separator: ", ")
    }

    private var accessibilityValueText: String {
        if isWatched { return String(localized: "Watched") }
        if fraction > 0 {
            return String(localized: "In progress, \(Int((fraction * 100).rounded())) percent")
        }
        return ""
    }
}

/// Formats remaining playback duration in plain English ("23 min left", "1 h 20 min left").
func maclcWatchFormatRemaining(_ seconds: Double) -> String {
    let minutes = max(1, Int((seconds / 60).rounded(.up)))
    if minutes < 60 {
        return String(localized: "\(minutes) min left")
    }
    let hours = minutes / 60
    let rem = minutes % 60
    return rem > 0 ? "\(hours) h \(rem) min left" : "\(hours) h left"
}

#Preview("Title Page") {
    let app = MacLCDemoBackend.makeApp()
    let sample = WatchTitle(
        id: "tt0944947",
        type: "series",
        name: "Northwind Chronicles",
        releaseInfo: "2019–2024",
        summary: "An expedition charting the northern ice shelf uncovers an abandoned signal station broadcasting messages from decades in the future.",
        genres: ["Drama", "Sci-Fi", "Mystery"],
        imdbRating: "8.4",
        runtime: "54 min"
    )
    NavigationStack {
        MacLCWatchTitleView(title: sample)
            .maclcWatchDestinations()
    }
    .maclcEnvironment(app)
}

/// Now and then on a title page (MacLCAppModel.askForSupport decides): a
/// quiet card suggesting a gift, never in the way of playing.
struct MacLCSupportAskCard: View {
    var support: () -> Void
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "heart.fill")
                .font(.title2)
                .foregroundStyle(.pink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Enjoying MacLC?").font(.headline)
                Text("It’s free, with no ads and no tracking. A gift helps reach the next goal.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button("Not Now", action: dismiss)
                        .maclcGlassButton()
                    Button("Support MacLC", action: support)
                        .maclcGlassButton(prominent: true)
                        .tint(.pink)
                }
            }
        }
        .padding(16)
        .maclcGlass(in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous), interactive: true)
    }
}

