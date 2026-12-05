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
 * titles asynchronously, manages season selection and episode playback, and
 * presents MacLCWatchStreamPicker as a sheet. */

import Foundation
import SwiftUI

private struct MacLCStreamPickerRequest: Identifiable {
    let id = UUID()
    var title: WatchTitle
    var episode: WatchEpisode?
    var resumeAt: Double?
}

public struct MacLCWatchTitleView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    public var title: WatchTitle
    public var playNow: Bool

    @State private var meta: WatchMeta?
    @State private var isLoadingMeta = true
    @State private var metaError: WatchError?
    @State private var related: [WatchTitle] = []
    @State private var selectedSeason = 1
    @State private var didPickInitialSeason = false
    @State private var isSummaryExpanded = false
    @State private var summaryShownHeight: CGFloat = 0
    @State private var summaryFullHeight: CGFloat = 0
    @State private var streamPickerRequest: MacLCStreamPickerRequest?
    @State private var handledPlayNow = false
    @State private var reloadToken = 0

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
                if isCompact {
                    compactHeader
                } else {
                    regularHeader
                }

                if let metaError {
                    errorSection(metaError)
                } else if isSeries {
                    episodesSection
                }

                if !related.isEmpty {
                    MacLCWatchShelf(
                        "More Like This",
                        items: related,
                        placeholderSize: CGSize(width: isCompact ? 120 : 150, height: isCompact ? 180 : 225)
                    ) { item in
                        MacLCWatchPoster(title: item, width: isCompact ? 120 : 150)
                    }
                }
            }
            .padding(.bottom, 40)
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
        }
        .sheet(item: $streamPickerRequest) { request in
            MacLCWatchStreamPicker(title: request.title, episode: request.episode, resumeAt: request.resumeAt)
        }
    }

    // MARK: - Regular Header (macOS, iPadOS, visionOS)

    private var regularHeader: some View {
        ZStack(alignment: .bottomLeading) {
            headerArtwork(height: 520)
                .overlay { regularScrims }

            HStack(alignment: .bottom, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    titleHeading(onDark: true)

                    if !factsLine.isEmpty {
                        Text(factsLine)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.85))
                    }

                    resumeStatusView(onDark: true)

                    summaryView(onDark: true)

                    actionButtons(stacked: false)
                        .padding(.top, 4)
                }
                .frame(maxWidth: 560, alignment: .leading)

                Spacer(minLength: 16)

                creditsView(onDark: true)
                    .frame(maxWidth: 300, alignment: .trailing)
            }
            .padding(.horizontal, sideInset)
            .padding(.bottom, 32)
            .padding(.top, 96)
        }
        .frame(maxWidth: .infinity, minHeight: 460)
    }

    private var regularScrims: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.35), location: 0.45),
                    .init(color: .black.opacity(0.85), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.55), location: 0.0),
                    .init(color: .clear, location: 0.58),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: - Compact Header (iPhone)

    private var compactHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            // The title sits on the picture: add-on logos are mostly white.
            headerArtwork(height: 380)
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.35),
                            .init(color: .black.opacity(0.8), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    titleHeading(onDark: true)
                        .padding(.horizontal, sideInset)
                        .padding(.bottom, 16)
                }

            VStack(alignment: .leading, spacing: 12) {

                if !factsLine.isEmpty {
                    Text(factsLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                resumeStatusView(onDark: false)

                actionButtons(stacked: true)

                summaryView(onDark: false)

                creditsView(onDark: false)
            }
            .padding(.horizontal, sideInset)
        }
    }

    private func headerArtwork(height: CGFloat) -> some View {
        Rectangle()
            .fill(.quaternary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                AsyncImage(url: backgroundURL) { phase in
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
            AsyncImage(url: logoURL) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: isCompact ? 260 : 360, maxHeight: isCompact ? 80 : 110, alignment: .leading)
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

    @ViewBuilder
    private func resumeStatusView(onDark: Bool) -> some View {
        let state = playDescriptor
        if state.remaining != nil || (state.fraction ?? 0) > 0.01 {
            VStack(alignment: .leading, spacing: 6) {
                if let remaining = state.remaining {
                    Text(remaining)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(onDark ? AnyShapeStyle(.white.opacity(0.88)) : AnyShapeStyle(.secondary))
                }
                if let fraction = state.fraction, fraction > 0.01 {
                    ProgressView(value: min(max(fraction, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(onDark ? .white : .accentColor)
                        .frame(maxWidth: isCompact ? .infinity : 220)
                }
            }
        }
    }

    @ViewBuilder
    private func summaryView(onDark: Bool) -> some View {
        if !summaryText.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(summaryText)
                    .font(.body)
                    .foregroundStyle(onDark ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.primary))
                    .lineLimit(isSummaryExpanded ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        if !isSummaryExpanded { summaryShownHeight = $0 }
                    }
                    .background(alignment: .topLeading) {
                        Text(summaryText)
                            .font(.body)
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
                    .foregroundStyle(onDark ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tint))
                    .accessibilityLabel(isSummaryExpanded ? "Show less description" : "Show full description")
                }
            }
        }
    }

    @ViewBuilder
    private func creditsView(onDark: Bool) -> some View {
        let cast = Array((meta?.cast ?? []).prefix(4))
        let directors = meta?.directors ?? []
        if !cast.isEmpty || !directors.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !cast.isEmpty {
                    creditLine(
                        label: "Starring ",
                        value: cast.joined(separator: ", "),
                        onDark: onDark
                    )
                }
                if !directors.isEmpty {
                    creditLine(
                        label: directors.count > 1 ? "Directors " : "Director ",
                        value: directors.joined(separator: ", "),
                        onDark: onDark
                    )
                }
            }
        }
    }

    private func creditLine(label: String, value: String, onDark: Bool) -> some View {
        var prefix = AttributedString(label)
        prefix.foregroundColor = onDark ? .white.opacity(0.72) : .secondary
        var names = AttributedString(value)
        names.foregroundColor = onDark ? .white : .primary
        return Text(prefix + names)
            .font(.subheadline)
            .lineLimit(3)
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
                    let seasonName = selectedSeason == 0 ? "Specials" : "Season \(selectedSeason)"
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
            HStack(alignment: .firstTextBaseline) {
                if !seasons.isEmpty {
                    Picker("Season", selection: $selectedSeason) {
                        ForEach(seasons, id: \.self) { season in
                            Text(season == 0 ? "Specials" : "Season \(season)").tag(season)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("Season")
                } else {
                    Text("Episodes")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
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
            } else if isCompact {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(currentSeasonEpisodes) { episode in
                        MacLCWatchEpisodeCard(
                            episode: episode,
                            progress: entry?.progress(for: episode.id),
                            isCompact: true,
                            onActivate: { openEpisode(episode) },
                            onToggleWatched: { watched in
                                store.markWatched(effectiveTitle, episodes: [episode], watched)
                            }
                        )
                    }
                }
                .padding(.horizontal, sideInset)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(currentSeasonEpisodes) { episode in
                            MacLCWatchEpisodeCard(
                                episode: episode,
                                progress: entry?.progress(for: episode.id),
                                isCompact: false,
                                onActivate: { openEpisode(episode) },
                                onToggleWatched: { watched in
                                    store.markWatched(effectiveTitle, episodes: [episode], watched)
                                }
                            )
                            .frame(width: 288)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, sideInset)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
                .id("season-\(selectedSeason)")
            }
        }
    }

    @ViewBuilder
    private var episodePlaceholders: some View {
        if isCompact {
            VStack(spacing: 16) {
                ForEach(0..<4, id: \.self) { _ in
                    episodePlaceholderCard(width: nil)
                }
            }
            .padding(.horizontal, sideInset)
            .accessibilityHidden(true)
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(0..<4, id: \.self) { _ in
                        episodePlaceholderCard(width: 288)
                    }
                }
                .padding(.horizontal, sideInset)
            }
            .scrollIndicators(.hidden)
            .accessibilityHidden(true)
        }
    }

    private func episodePlaceholderCard(width: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(16 / 9, contentMode: .fit)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.quaternary)
                .frame(maxWidth: 180)
                .frame(height: 14)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.quaternary.opacity(0.7))
                .frame(maxWidth: 240)
                .frame(height: 11)
        }
        .frame(width: width)
    }

    // MARK: - Loading & Actions

    private func loadTitleData() async {
        isLoadingMeta = true
        metaError = nil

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

// MARK: - Episode Card

private struct MacLCWatchEpisodeCard: View {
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
            return "Episode \(episode.episode)"
        }
        if let baseName, !baseName.isEmpty {
            return baseName
        }
        return episode.shortLabel
    }

    private var airDateText: String? {
        guard let released = episode.released else { return nil }
        if released > Date() { return "Upcoming" }
        return released.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        Button(action: onActivate) {
            VStack(alignment: .leading, spacing: 8) {
                MacLCArtwork(url: episode.thumbnailURL, symbol: "tv", cornerRadius: MacLCMetrics.corner)
                    .aspectRatio(16 / 9, contentMode: .fill)
                    .opacity(isWatched ? 0.65 : 1)
                    .overlay(alignment: .topTrailing) {
                        if isWatched {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .tint)
                                .font(.title3)
                                .padding(8)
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

                VStack(alignment: .leading, spacing: 3) {
                    Text(headingText)
                        .font(.headline)
                        .lineLimit(1)

                    if let airDateText {
                        Text(airDateText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let overview = episode.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .contentShape(.rect)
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

    private var accessibilityLabelText: String {
        var parts = [episode.shortLabel, headingText]
        if let airDateText { parts.append(airDateText) }
        if let overview = episode.overview, !overview.isEmpty { parts.append(overview) }
        return parts.joined(separator: ", ")
    }

    private var accessibilityValueText: String {
        if isWatched { return "Watched" }
        if fraction > 0 {
            return "In progress, \(Int((fraction * 100).rounded())) percent"
        }
        return ""
    }
}

/// Formats remaining playback duration in plain English ("23 min left", "1 h 20 min left").
func maclcWatchFormatRemaining(_ seconds: Double) -> String {
    let minutes = max(1, Int((seconds / 60).rounded(.up)))
    if minutes < 60 {
        return "\(minutes) min left"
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
            .navigationDestination(for: MacLCWatchRoute.self) { route in
                if case .title(let title, let playNow) = route {
                    MacLCWatchTitleView(title: title, playNow: playNow)
                }
            }
    }
    .maclcEnvironment(app)
}
