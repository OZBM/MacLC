/*****************************************************************************
 * MacLCWatchStreamPicker.swift: "Choose a Version" stream picker sheet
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

/* Presented as a sheet from the title page (or an episode card). Streams
 * arrive incrementally from installed stream add-ons as an AsyncStream of
 * WatchStreamGroup. Ranks playable streams to surface Best Match first,
 * groups all results by add-on, and remembers resolution, quality and
 * spoken language filters in UserDefaults. */

import Foundation
import SwiftUI

private enum MacLCStreamResolutionFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case uhd4k = "4K"
    case hd1080p = "1080p"
    case hd720p = "720p"

    var id: String { rawValue }

    func matches(_ resolution: String?) -> Bool {
        switch self {
        case .all:
            return true
        case .uhd4k:
            guard let lower = resolution?.lowercased() else { return false }
            return lower.contains("4k") || lower.contains("2160")
        case .hd1080p:
            guard let lower = resolution?.lowercased() else { return false }
            return lower.contains("1080")
        case .hd720p:
            guard let lower = resolution?.lowercased() else { return false }
            return lower.contains("720")
        }
    }
}

public struct MacLCWatchStreamPicker: View {
    @Environment(WatchStore.self) private var store
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    public var title: WatchTitle
    public var episode: WatchEpisode?
    public var resumeAt: Double?
    /// Runs with the chosen stream and start time (nil: the beginning) when
    /// the person plays; the presenter starts playback once the sheet is
    /// gone, so the player can come up. nil: the picker plays at once.
    public var onPlay: ((WatchStream, Double?) -> Void)?

    @AppStorage(MacLCWatchSubtitles.languageKey)
    private var subtitleLanguage = ""
    @State private var resumeQuestion: WatchStream?

    @AppStorage("MacLCWatchStreamResolutionFilter")
    private var resolutionFilterRaw: String = MacLCStreamResolutionFilter.all.rawValue
    @AppStorage("MacLCWatchStreamHidePoor")
    private var hidePoorQuality = true
    @AppStorage("MacLCWatchStreamLanguage")
    private var spokenLanguageFilter = ""

    @State private var subtitleLanguageFilter = ""
    @State private var groups: [WatchStreamGroup] = []
    @State private var isLoading = true
    @State private var selectedStreamID: String?
    @State private var userDidSelect = false
    @State private var reloadToken = 0
    @State private var showingBestMatchInfo = false

    private static let notStatedLanguageTag = "__not_stated__"

    public init(title: WatchTitle, episode: WatchEpisode? = nil, resumeAt: Double? = nil,
                onPlay: ((WatchStream, Double?) -> Void)? = nil) {
        self.title = title
        self.episode = episode
        self.resumeAt = resumeAt
        self.onPlay = onPlay
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sideInset: CGFloat { isCompact ? 16 : MacLCMetrics.sideInset }

    private var resolutionFilter: Binding<MacLCStreamResolutionFilter> {
        Binding(
            get: { MacLCStreamResolutionFilter(rawValue: resolutionFilterRaw) ?? .all },
            set: { resolutionFilterRaw = $0.rawValue }
        )
    }

    private var currentResolutionFilter: MacLCStreamResolutionFilter {
        MacLCStreamResolutionFilter(rawValue: resolutionFilterRaw) ?? .all
    }

    private var streamAddonCount: Int {
        let matching = app.addons.installed.filter {
            $0.providesStreams && ($0.types.isEmpty || $0.types.contains(title.type))
        }
        if !matching.isEmpty { return matching.count }
        return app.addons.installed.filter(\.providesStreams).count
    }

    private var allStreams: [WatchStream] {
        groups.flatMap(\.streams)
    }

    private var availableSpokenLanguages: [String] {
        Self.sortedLanguages(from: allStreams, keyPath: \.languages)
    }

    private var hasUnstatedLanguage: Bool {
        allStreams.contains { $0.facts.languages.isEmpty }
    }

    private var availableSubtitleLanguages: [String] {
        Self.sortedLanguages(from: allStreams, keyPath: \.subtitleLanguages)
    }

    private var isSpokenLanguageFallbackActive: Bool {
        !isLoading
            && !allStreams.isEmpty
            && !spokenLanguageFilter.isEmpty
            && !allStreams.contains(where: matchesSpokenLanguage)
    }

    private var spokenChoiceLabel: String {
        if spokenLanguageFilter.isEmpty { return String(localized: "Any") }
        if spokenLanguageFilter == Self.notStatedLanguageTag { return String(localized: "Not Stated") }
        return spokenLanguageFilter
    }

    private var languageMenuTitle: String {
        if subtitleLanguageFilter.isEmpty {
            return String(localized: "Language: \(spokenChoiceLabel)")
        }
        return String(localized: "Language: \(spokenChoiceLabel) · Subtitles: \(subtitleLanguageFilter)")
    }

    private var languageAccessibilityValue: String {
        if subtitleLanguageFilter.isEmpty {
            return spokenChoiceLabel
        }
        return String(localized: "\(spokenChoiceLabel), Subtitles: \(subtitleLanguageFilter)")
    }

    private var fallbackNoteText: String {
        if spokenLanguageFilter == Self.notStatedLanguageTag {
            return String(localized: "No streams without a stated language. Showing all languages.")
        }
        return String(localized: "No streams in \(spokenLanguageFilter). Showing all languages.")
    }

    private var filteredGroups: [(group: WatchStreamGroup, streams: [WatchStream])] {
        groups.map { group in
            (group, group.streams.filter(passesFilters))
        }
    }

    private var filteredStreams: [WatchStream] {
        filteredGroups.flatMap(\.streams)
    }

    private var groupErrors: [(addonName: String, message: String)] {
        groups.compactMap { group in
            guard let message = group.error, !message.isEmpty else { return nil }
            return (group.addonName, message)
        }
    }

    /// Best playable stream matching the active filters: highest verdict, then
    /// connection health, then resolution (4K > 1080p > 720p > SD), then seeders.
    private var bestMatch: WatchStream? {
        filteredStreams
            .filter(\.isPlayable)
            .max(by: Self.isLowerRanked)
    }

    private var selectedStream: WatchStream? {
        guard let selectedStreamID else { return nil }
        return filteredStreams.first { $0.id == selectedStreamID && $0.isPlayable }
    }

    private var subtitleText: String {
        if let episode {
            if let name = episode.name, !name.isEmpty {
                return "\(title.name) · \(episode.shortLabel) · \(name)"
            }
            return "\(title.name) · \(episode.shortLabel)"
        }
        return title.name
    }

    // Resuming is always asked after this button (resumeQuestion).
    private var playButtonTitle: String { "Play" }

    private static func clockText(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerBar
                Divider()
                filterBar
                Divider()
                mainContent
                #if os(macOS) || os(visionOS)
                Divider()
                footerBar
                #endif
            }
            .navigationTitle("Choose a Version")
            .confirmationDialog("Resume \(subtitleText)?", isPresented: Binding(
                get: { resumeQuestion != nil }, set: { if !$0 { resumeQuestion = nil } }
            ), titleVisibility: .visible, presenting: resumeQuestion) { stream in
                Button("Resume from \(Self.clockText(resumeAt ?? 0))") { start(stream, at: resumeAt) }
                Button("Start from the Beginning") { start(stream, at: nil) }
                Button("Cancel", role: .cancel) {}
            }
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                // macOS and visionOS have Cancel in the footer.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(playButtonTitle) { playSelected() }
                        .disabled(selectedStream == nil)
                }
                #endif
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, maxWidth: 640, minHeight: 460, idealHeight: 600)
        #elseif os(visionOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 480, idealHeight: 620)
        #else
        .frame(
            minWidth: isCompact ? nil : 560,
            idealWidth: isCompact ? nil : 600,
            maxWidth: isCompact ? nil : 640
        )
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
        .task(id: reloadToken) {
            await loadStreams()
        }
        .onChange(of: resolutionFilterRaw) {
            reconcileSelection()
        }
        .onChange(of: hidePoorQuality) {
            reconcileSelection()
        }
        .onChange(of: spokenLanguageFilter) {
            reconcileSelection()
        }
        .onChange(of: subtitleLanguageFilter) {
            reconcileSelection()
        }
    }

    // MARK: - Header & Filters

    private var headerBar: some View {
        HStack(spacing: 12) {
            MacLCArtwork(url: title.posterURL, symbol: title.isSeries ? "tv" : "film", cornerRadius: 6)
                .frame(width: 36, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.name)
                    .font(.headline)
                    .lineLimit(1)
                if let episode {
                    let episodeDetail = [episode.shortLabel, episode.name]
                        .compactMap { $0?.isEmpty == false ? $0 : nil }
                        .joined(separator: " · ")
                    Text(episodeDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    let metaLine = [title.releaseInfo, title.isSeries ? String(localized: "TV Show") : String(localized: "Movie")]
                        .compactMap { $0?.isEmpty == false ? $0 : nil }
                        .joined(separator: " · ")
                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, sideInset)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitleText)
    }

    private var filterBar: some View {
        Group {
            if isCompact {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        compactResolutionPicker.fixedSize()
                        languageMenu.fixedSize()
                        subtitlesMenu
                        Spacer(minLength: 4)
                        compactQualityToggle
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            compactResolutionPicker.fixedSize()
                            languageMenu
                            subtitlesMenu
                            Spacer(minLength: 0)
                        }
                        compactQualityToggle
                    }
                }
            } else {
                // One row when it fits, else menus on a second row (a 620 pt
                // Mac sheet clips the segments and empties the menu label).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        wideResolutionPicker
                        languageMenu.fixedSize()
                        subtitlesMenu
                        Spacer(minLength: 8)
                        wideQualityToggle
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            wideResolutionPicker
                            Spacer(minLength: 8)
                            wideQualityToggle
                        }
                        HStack(spacing: 12) {
                            languageMenu.fixedSize()
                            subtitlesMenu
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.vertical, 10)
    }

    private var wideResolutionPicker: some View {
        Picker("Resolution", selection: resolutionFilter) {
            ForEach(MacLCStreamResolutionFilter.allCases) { option in
                Text(LocalizedStringKey(option.rawValue)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel("Filter by resolution")
    }

    private var wideQualityToggle: some View {
        Toggle("Hide Poor Quality", isOn: $hidePoorQuality)
            #if os(macOS)
            .toggleStyle(.checkbox)
            #endif
            .font(.subheadline)
            .fixedSize()
    }

    private var compactResolutionPicker: some View {
        Picker("Resolution", selection: resolutionFilter) {
            ForEach(MacLCStreamResolutionFilter.allCases) { option in
                Text(LocalizedStringKey(option.rawValue)).tag(option)
            }
        }
        .pickerStyle(.menu)
        .accessibilityLabel("Filter by resolution")
    }

    private var compactQualityToggle: some View {
        Toggle("Hide Poor Quality", isOn: $hidePoorQuality)
            .toggleStyle(.switch)
            .font(.subheadline)
            .fixedSize()
    }

    private var languageMenu: some View {
        Menu {
            Picker("Language", selection: $spokenLanguageFilter) {
                Text("Any Language").tag("")
                ForEach(availableSpokenLanguages, id: \.self) { language in
                    Text(language).tag(language)
                }
                if hasUnstatedLanguage {
                    Text("Not Stated").tag(Self.notStatedLanguageTag)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Section("Subtitles") {
                Picker("Subtitles", selection: $subtitleLanguageFilter) {
                    Text("Any").tag("")
                    ForEach(availableSubtitleLanguages, id: \.self) { language in
                        Text(language).tag(language)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Text(languageMenuTitle)
                .lineLimit(1)
        }
        .maclcGlassButton()
        .accessibilityLabel("Filter by language")
        .accessibilityValue(languageAccessibilityValue)
    }

    /// Subtitles fetched from subtitle add-ons (OpenSubtitles by default)
    /// and shown when the stream plays; device languages are always added.
    @ViewBuilder
    private var subtitlesMenu: some View {
        if app.addons.installed.contains(where: \.providesSubtitles) {
            Menu {
                Picker("Subtitles", selection: $subtitleLanguage) {
                    Text("Off").tag("")
                    ForEach(MacLCWatchSubtitles.offeredLanguages, id: \.self) { code in
                        Text(MacLCWatchSubtitles.displayName(code)).tag(code)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text("Subtitles: \(subtitleLanguage.isEmpty ? String(localized: "Off") : MacLCWatchSubtitles.displayName(subtitleLanguage))")
                    .lineLimit(1)
            }
            .maclcGlassButton()
            .fixedSize()
            .help("Subtitles to show when the stream plays")
            .accessibilityLabel("Subtitles to show")
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private var mainContent: some View {
        if !isLoading && allStreams.isEmpty {
            emptyState
        } else if !isLoading && filteredStreams.isEmpty {
            filteredEmptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if isLoading {
                        loadingBanner
                    }

                    if isLoading && allStreams.isEmpty {
                        placeholderRows
                    } else {
                        if isSpokenLanguageFallbackActive {
                            languageFallbackNote
                        }

                        if let best = bestMatch {
                            bestMatchSection(best)
                        } else if !allStreams.isEmpty, !allStreams.contains(where: \.isPlayable) {
                            torrentNotice
                        }

                        ForEach(filteredGroups, id: \.group.id) { entry in
                            if !entry.streams.isEmpty || (entry.group.error?.isEmpty == false) {
                                addonGroupSection(entry.group, streams: entry.streams)
                            }
                        }
                    }
                }
                .padding(.horizontal, sideInset)
                .padding(.vertical, 14)
            }
            #if !os(visionOS)
            .scrollEdgeEffectStyle(.soft, for: .top)
            #endif
        }
    }

    private var loadingBanner: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(askingLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var askingLabel: String {
        let count = streamAddonCount
        if count > 0 {
            return count == 1 ? String(localized: "Asking 1 add-on…") : String(localized: "Asking \(count) add-ons…")
        }
        return String(localized: "Asking add-ons…")
    }

    private var placeholderRows: some View {
        VStack(spacing: 10) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.quaternary)
                        .frame(width: 52, height: 38)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary)
                            .frame(maxWidth: 220, maxHeight: 14)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(.quaternary.opacity(0.7))
                            .frame(maxWidth: 320, maxHeight: 11)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    private var languageFallbackNote: some View {
        Label(fallbackNoteText, systemImage: "globe")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Every stream is a torrent this device cannot open yet.
    private var torrentNotice: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Torrents play in MacLC for Mac").font(.headline)
                Text("On this device MacLC plays direct links only. Set up a debrid service in Torrentio's settings to get direct links for these titles.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "info.circle.fill").foregroundStyle(.tint)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .maclcGlass(in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    // MARK: - Best Match

    private func bestMatchSection(_ stream: WatchStream) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Best Match")
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(.tint)
                    .accessibilityAddTraits(.isHeader)

                Button {
                    showingBestMatchInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .maclcHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("How Best Match is chosen")
                .popover(isPresented: $showingBestMatchInfo, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("How Best Match Works", systemImage: "star.fill")
                            .font(.headline)
                            .foregroundStyle(.tint)
                        Text("MacLC picks the playable stream with the strongest quality verdict, connection health, and resolution. Streams that can't play on this device are never selected as Best Match.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: 300)
                }
                Spacer(minLength: 0)
            }

            MacLCStreamRowCard(
                stream: stream,
                isSelected: selectedStreamID == stream.id,
                isBestMatch: true,
                isCompact: isCompact,
                onSelect: { handleRowTap(stream) },
                onPlay: { play(stream) }
            )
        }
    }

    // MARK: - Add-on Groups

    private func addonGroupSection(_ group: WatchStreamGroup, streams: [WatchStream]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(group.addonName)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if !streams.isEmpty {
                    Text("\(streams.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }

            if let error = group.error, !error.isEmpty {
                Label("\(group.addonName): \(error)", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }

            ForEach(streams) { stream in
                MacLCStreamRowCard(
                    stream: stream,
                    isSelected: selectedStreamID == stream.id,
                    isBestMatch: false,
                    isCompact: isCompact,
                    onSelect: { handleRowTap(stream) },
                    onPlay: { play(stream) }
                )
            }
        }
    }

    // MARK: - Empty States

    private var emptyState: some View {
        VStack(spacing: 12) {
            ContentUnavailableView {
                Label("No Streams Found", systemImage: "play.slash")
            } description: {
                Text("Check that a stream add-on such as Torrentio is installed.")
            } actions: {
                MacLCGlassGroup(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            app.section = .watchAddons
                            dismiss()
                        } label: {
                            Label("Open Add-ons", systemImage: "puzzlepiece.extension")
                        }
                        .maclcGlassButton(prominent: true)

                        Button("Try Again") {
                            reloadToken += 1
                        }
                        .maclcGlassButton()
                    }
                }
            }

            if !groupErrors.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(groupErrors, id: \.addonName) { err in
                        Label("\(err.addonName): \(err.message)", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, sideInset)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var filteredEmptyState: some View {
        ContentUnavailableView {
            Label("No Matching Streams", systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text("All \(allStreams.count) streams are hidden by your current filters.")
        } actions: {
            Button("Clear Filters") {
                if reduceMotion {
                    clearAllFilters()
                } else {
                    withAnimation(.snappy) {
                        clearAllFilters()
                    }
                }
            }
            .maclcGlassButton(prominent: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Footer (macOS / visionOS)

    #if os(macOS) || os(visionOS)
    private var footerBar: some View {
        HStack(spacing: 12) {
            if let selected = selectedStream, let summary = selected.facts.summary, !summary.isEmpty {
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Cancel") { dismiss() }
                .maclcGlassButton()
                .keyboardShortcut(.cancelAction)
            Button(playButtonTitle) { playSelected() }
                .maclcGlassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedStream == nil)
        }
        .padding(.horizontal, sideInset)
        .padding(.vertical, 12)
    }
    #endif

    // MARK: - Actions & Ranking

    private func loadStreams() async {
        groups = []
        isLoading = true
        selectedStreamID = nil
        userDidSelect = false

        for await group in store.streams(for: title, episode: episode) {
            if Task.isCancelled { return }
            if let idx = groups.firstIndex(where: { $0.id == group.id }) {
                groups[idx] = group
            } else {
                groups.append(group)
            }
            reconcileSelection()
        }

        if !Task.isCancelled {
            isLoading = false
            reconcileSelection()
        }
    }

    private func clearAllFilters() {
        resolutionFilterRaw = MacLCStreamResolutionFilter.all.rawValue
        hidePoorQuality = false
        spokenLanguageFilter = ""
        subtitleLanguageFilter = ""
    }

    private func passesFilters(_ stream: WatchStream) -> Bool {
        if hidePoorQuality && stream.facts.verdict == .poor {
            return false
        }
        if !currentResolutionFilter.matches(stream.facts.resolution) {
            return false
        }
        if !spokenLanguageFilter.isEmpty && !isSpokenLanguageFallbackActive && !matchesSpokenLanguage(stream) {
            return false
        }
        if !subtitleLanguageFilter.isEmpty && !stream.facts.subtitleLanguages.contains(subtitleLanguageFilter) {
            return false
        }
        return true
    }

    private func matchesSpokenLanguage(_ stream: WatchStream) -> Bool {
        if spokenLanguageFilter.isEmpty {
            return true
        }
        if spokenLanguageFilter == Self.notStatedLanguageTag {
            return stream.facts.languages.isEmpty
        }
        return stream.facts.languages.contains(spokenLanguageFilter)
    }

    private static func sortedLanguages(
        from streams: [WatchStream],
        keyPath: KeyPath<WatchStreamFacts, [String]>
    ) -> [String] {
        var counts: [String: Int] = [:]
        for stream in streams {
            for language in Set(stream.facts[keyPath: keyPath]) where !language.isEmpty {
                counts[language, default: 0] += 1
            }
        }
        return counts.keys.sorted { lhs, rhs in
            let lhsCount = counts[lhs, default: 0]
            let rhsCount = counts[rhs, default: 0]
            if lhsCount != rhsCount {
                return lhsCount > rhsCount
            }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
    }

    private func reconcileSelection() {
        if userDidSelect, let selectedStreamID,
           filteredStreams.contains(where: { $0.id == selectedStreamID && $0.isPlayable }) {
            return
        }
        userDidSelect = false
        selectedStreamID = bestMatch?.id ?? filteredStreams.first(where: \.isPlayable)?.id
    }

    private func handleRowTap(_ stream: WatchStream) {
        guard stream.isPlayable else { return }
        selectedStreamID = stream.id
        userDidSelect = true
        if isCompact {
            play(stream)
        }
    }

    private func playSelected() {
        guard let stream = selectedStream else { return }
        play(stream)
    }

    private func play(_ stream: WatchStream) {
        guard stream.isPlayable else { return }
        if let resumeAt, resumeAt > 0 {
            resumeQuestion = stream  // never resume without asking
        } else {
            start(stream, at: nil)
        }
    }

    private func start(_ stream: WatchStream, at position: Double?) {
        if let onPlay {
            onPlay(stream, position)
        } else {
            store.play(stream, title: title, episode: episode, resumeAt: position)
            MacLCWatchSubtitles.attach(app: app, title: title, episode: episode)
        }
        dismiss()
    }

    /// Strict weak ordering where higher rank sorts later (used by `max(by:)`).
    private static func isLowerRanked(_ lhs: WatchStream, _ rhs: WatchStream) -> Bool {
        if lhs.facts.verdict != rhs.facts.verdict {
            return lhs.facts.verdict < rhs.facts.verdict
        }
        if lhs.facts.health.rawValue != rhs.facts.health.rawValue {
            return lhs.facts.health.rawValue < rhs.facts.health.rawValue
        }
        let lhsRes = resolutionRank(lhs.facts.resolution)
        let rhsRes = resolutionRank(rhs.facts.resolution)
        if lhsRes != rhsRes {
            return lhsRes < rhsRes
        }
        return lhs.facts.seeders < rhs.facts.seeders
    }

    private static func resolutionRank(_ resolution: String?) -> Int {
        guard let lower = resolution?.lowercased() else { return 0 }
        if lower.contains("4k") || lower.contains("2160") { return 4 }
        if lower.contains("1080") { return 3 }
        if lower.contains("720") { return 2 }
        if lower.contains("sd") || lower.contains("480") || lower.contains("576") { return 1 }
        return 0
    }
}

// MARK: - Stream Row Card

private struct MacLCStreamRowCard: View {
    var stream: WatchStream
    var isSelected: Bool
    var isBestMatch: Bool
    var isCompact: Bool
    var onSelect: () -> Void
    var onPlay: () -> Void

    private var facts: WatchStreamFacts { stream.facts }

    private var sizeText: String? {
        guard facts.sizeBytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: facts.sizeBytes, countStyle: .file)
    }

    private var languageText: String? {
        guard !facts.languages.isEmpty else { return nil }
        let shown = facts.languages.prefix(2).joined(separator: ", ")
        if facts.languages.count > 2 {
            return "\(shown) +\(facts.languages.count - 2)"
        }
        return shown
    }

    private var verdictDisplay: (word: String, symbol: String, color: Color)? {
        switch facts.verdict {
        case .great: (String(localized: "Great"), "checkmark.seal.fill", .green)
        case .good: (String(localized: "Good"), "hand.thumbsup.fill", .teal)
        case .okay: (String(localized: "Okay"), "minus.circle.fill", .secondary)
        case .poor: (String(localized: "Poor"), "exclamationmark.triangle.fill", .orange)
        case .unknown: nil
        }
    }

    private var healthColor: Color {
        switch facts.health {
        case .excellent, .good: .green
        case .fair: .yellow
        case .weak: .orange
        case .none: .red
        case .unknown: .secondary
        }
    }

    private var healthDescription: String {
        switch facts.health {
        case .excellent: String(localized: "Excellent connection")
        case .good: String(localized: "Good connection")
        case .fair: String(localized: "Fair connection")
        case .weak: String(localized: "Weak connection")
        case .none: String(localized: "No connection")
        case .unknown: ""
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(stream.headline)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 6)

                if let verdict = verdictDisplay {
                    Label(verdict.word, systemImage: verdict.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(verdict.color)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(verdict.color.opacity(0.14), in: Capsule())
                        .fixedSize()
                }
            }

            if isBestMatch, let summary = facts.summary, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            chipsRow

            if let details = stream.details, !details.isEmpty {
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            if !stream.isPlayable {
                Label(String(localized: "Can't play on this device"), systemImage: "exclamationmark.circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: shape)
        .overlay(
            shape.strokeBorder(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator.opacity(0.45)),
                lineWidth: isSelected ? 2 : 1
            )
        )
        .opacity(stream.isPlayable ? 1 : 0.52)
        .contentShape(shape)
        .onTapGesture(count: 2) {
            if stream.isPlayable { onPlay() }
        }
        .onTapGesture(count: 1) {
            if stream.isPlayable { onSelect() }
        }
        .maclcHover()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint(accessibilityHintText)
        .accessibilityAddTraits(accessibilityTraits)
        .accessibilityAction {
            if stream.isPlayable {
                if isCompact { onPlay() } else { onSelect() }
            }
        }
        .accessibilityAction(named: "Play") {
            if stream.isPlayable { onPlay() }
        }
    }

    private var chipsRow: some View {
        MacLCChipFlowLayout(spacing: 6) {
            if let resolution = facts.resolution, !resolution.isEmpty {
                chip(resolution, prominent: true)
            }
            if let dynamicRange = facts.dynamicRange, !dynamicRange.isEmpty {
                chip(dynamicRange)
            }
            if let source = facts.source, !source.isEmpty {
                chip(source)
            }
            if let firstAudio = facts.audio.first, !firstAudio.isEmpty {
                chip(firstAudio)
            }
            if let languageText {
                chip(languageText, symbol: "globe")
            }
            if let sizeText {
                chip(sizeText)
            }
            if facts.seeders >= 0 || facts.health != .unknown {
                seederChip
            }
        }
    }

    private func chip(_ text: String, symbol: String? = nil, prominent: Bool = false) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2)
            }
            Text(text)
                .font(.caption.weight(prominent ? .semibold : .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            prominent ? AnyShapeStyle(.primary.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.75)),
            in: Capsule()
        )
        .foregroundStyle(prominent ? .primary : .secondary)
    }

    private var seederChip: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(healthColor)
                .frame(width: 7, height: 7)
            if facts.seeders >= 0 {
                Text("\(facts.seeders)")
                    .font(.caption.weight(.medium).monospacedDigit())
            } else if !healthDescription.isEmpty {
                Text(healthDescription)
                    .font(.caption.weight(.medium))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.75), in: Capsule())
        .foregroundStyle(.secondary)
    }

    private var accessibilityLabelText: String {
        var parts: [String] = []
        if isBestMatch { parts.append(String(localized: "Best Match")) }
        parts.append(stream.headline)
        if let verdict = verdictDisplay { parts.append(verdict.word) }
        if let resolution = facts.resolution { parts.append(resolution) }
        if let dynamicRange = facts.dynamicRange { parts.append(dynamicRange) }
        if let source = facts.source { parts.append(source) }
        if let firstAudio = facts.audio.first { parts.append(firstAudio) }
        if let languageText { parts.append(languageText) }
        if let sizeText { parts.append(sizeText) }
        if facts.seeders >= 0 {
            parts.append(String(localized: "\(facts.seeders) seeders"))
        }
        if !healthDescription.isEmpty {
            parts.append(healthDescription)
        }
        if !stream.isPlayable {
            parts.append(String(localized: "Can't play on this device"))
        }
        return parts.joined(separator: ", ")
    }

    private var accessibilityHintText: String {
        guard stream.isPlayable else { return "" }
        return isCompact ? String(localized: "Double-tap to play") : String(localized: "Selects this stream; double-click to play")
    }

    private var accessibilityTraits: AccessibilityTraits {
        var traits: AccessibilityTraits = .isButton
        if isSelected { _ = traits.insert(.isSelected) }
        return traits
    }
}

// MARK: - Wrapping Chip Layout

private struct MacLCChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: min(usedWidth, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

#Preview("Stream Picker") {
    let app = MacLCDemoBackend.makeApp()
    let sample = WatchTitle(
        id: "tt0111161",
        type: "movie",
        name: "The Shawshank Redemption",
        releaseInfo: "1994",
        summary: "Framed in the 1940s for the double murder of his wife and her lover.",
        genres: ["Drama"],
        imdbRating: "9.3",
        runtime: "142 min"
    )
    MacLCWatchStreamPicker(title: sample)
        .maclcEnvironment(app)
}
