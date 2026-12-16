/*****************************************************************************
 * MacLCMediaInfoView.swift: media metadata, codec details and live statistics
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

/* Replaces panels/VLCInformationWindowController.h/.m and
 * UI/VLCInformationWindow.xib. Three tabs — General (editable metadata,
 * location copy and artwork picker), Codec details (per-stream tree), and
 * Statistics (live input, demux, video and audio counters) — presented in a
 * sheet or window across macOS, iPadOS, iOS and visionOS. */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Models

/// Editable and read-only metadata for a media item.
public struct MediaMetadata: Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var genre: String
    public var trackNumber: String
    public var trackTotal: String
    public var date: String
    public var language: String
    public var publisher: String
    public var copyright: String
    public var showName: String
    public var season: String
    public var episode: String
    public var director: String
    public var actors: String
    public var description: String
    public var encodedBy: String
    public var nowPlaying: String
    public var location: String
    public var artworkURL: URL?

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        genre: String = "",
        trackNumber: String = "",
        trackTotal: String = "",
        date: String = "",
        language: String = "",
        publisher: String = "",
        copyright: String = "",
        showName: String = "",
        season: String = "",
        episode: String = "",
        director: String = "",
        actors: String = "",
        description: String = "",
        encodedBy: String = "",
        nowPlaying: String = "",
        location: String = "",
        artworkURL: URL? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.trackNumber = trackNumber
        self.trackTotal = trackTotal
        self.date = date
        self.language = language
        self.publisher = publisher
        self.copyright = copyright
        self.showName = showName
        self.season = season
        self.episode = episode
        self.director = director
        self.actors = actors
        self.description = description
        self.encodedBy = encodedBy
        self.nowPlaying = nowPlaying
        self.location = location
        self.artworkURL = artworkURL
    }
}

/// One key-value property inside a codec stream.
public struct CodecDetailItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var value: String

    public init(id: String? = nil, name: String, value: String) {
        self.id = id ?? "\(name):\(value)"
        self.name = name
        self.value = value
    }
}

/// One elementary stream or container category shown in Codec details.
public struct CodecStreamInfo: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var details: [CodecDetailItem]

    public init(id: String? = nil, name: String, details: [CodecDetailItem]) {
        self.id = id ?? name
        self.name = name
        self.details = details
    }
}

/// Live playback counters from the demuxer and decoders.
public struct MediaStatistics: Hashable, Sendable {
    public var inputReadBytes: Int64
    public var inputReadPackets: Int
    public var inputBitrateKbps: Double
    public var demuxReadBytes: Int64
    public var demuxReadPackets: Int
    public var demuxBitrateKbps: Double
    public var demuxCorrupted: Int
    public var demuxDiscontinuities: Int
    public var decodedVideoBlocks: Int
    public var displayedFrames: Int
    public var lateFrames: Int
    public var lostFrames: Int
    public var decodedAudioBlocks: Int
    public var playedAudioBuffers: Int
    public var lostAudioBuffers: Int

    public init(
        inputReadBytes: Int64 = 0,
        inputReadPackets: Int = 0,
        inputBitrateKbps: Double = 0,
        demuxReadBytes: Int64 = 0,
        demuxReadPackets: Int = 0,
        demuxBitrateKbps: Double = 0,
        demuxCorrupted: Int = 0,
        demuxDiscontinuities: Int = 0,
        decodedVideoBlocks: Int = 0,
        displayedFrames: Int = 0,
        lateFrames: Int = 0,
        lostFrames: Int = 0,
        decodedAudioBlocks: Int = 0,
        playedAudioBuffers: Int = 0,
        lostAudioBuffers: Int = 0
    ) {
        self.inputReadBytes = inputReadBytes
        self.inputReadPackets = inputReadPackets
        self.inputBitrateKbps = inputBitrateKbps
        self.demuxReadBytes = demuxReadBytes
        self.demuxReadPackets = demuxReadPackets
        self.demuxBitrateKbps = demuxBitrateKbps
        self.demuxCorrupted = demuxCorrupted
        self.demuxDiscontinuities = demuxDiscontinuities
        self.decodedVideoBlocks = decodedVideoBlocks
        self.displayedFrames = displayedFrames
        self.lateFrames = lateFrames
        self.lostFrames = lostFrames
        self.decodedAudioBlocks = decodedAudioBlocks
        self.playedAudioBuffers = playedAudioBuffers
        self.lostAudioBuffers = lostAudioBuffers
    }
}

// MARK: - Backend & Store

public protocol MediaInfoBackend: AnyObject {
    func attach(_ store: MediaInfoStore)
    func load(item: MediaItem?)
    func saveMetadata(_ metadata: MediaMetadata) throws
    func setArtwork(_ url: URL)
    func startStatisticsUpdates()
    func stopStatisticsUpdates()
}

@Observable
public final class MediaInfoStore {
    public var item: MediaItem?
    public var metadata = MediaMetadata()
    public var streams: [CodecStreamInfo] = []
    public var statistics = MediaStatistics()
    public var statisticsAvailable = true
    public var lastError: String?

    @ObservationIgnored let backend: any MediaInfoBackend

    public init(backend: any MediaInfoBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func load(item: MediaItem? = nil) {
        lastError = nil
        backend.load(item: item)
    }

    @discardableResult
    public func saveMetadata(_ metadata: MediaMetadata) -> Bool {
        do {
            try backend.saveMetadata(metadata)
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    public func setArtwork(_ url: URL) {
        backend.setArtwork(url)
    }

    public func startStatisticsUpdates() {
        backend.startStatisticsUpdates()
    }

    public func stopStatisticsUpdates() {
        backend.stopStatisticsUpdates()
    }
}

// MARK: - View

public struct MacLCMediaInfoView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case codecs = "Codec details"
        case statistics = "Statistics"
        var id: String { rawValue }
    }

    @Environment(MediaInfoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var item: MediaItem?

    @State private var selectedTab: Tab = .general
    @State private var draft = MediaMetadata()
    @State private var baseline = MediaMetadata()
    @State private var importingArtwork = false
    @State private var copiedLocation = false
    @State private var expandedStreams: Set<CodecStreamInfo.ID> = []

    public init(item: MediaItem? = nil) {
        self.item = item
    }

    private var availableTabs: [Tab] {
        store.statisticsAvailable ? Tab.allCases : [.general, .codecs]
    }

    private var hasUnsavedChanges: Bool {
        draft != baseline
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            MacLCGlassTabBar(
                items: availableTabs.map { .init(value: $0, title: $0.rawValue) },
                selection: $selectedTab
            )
            .padding(.horizontal, MacLCMetrics.sideInset)
            .padding(.vertical, 10)

            Divider()

            Group {
                switch selectedTab {
                case .general:
                    generalTab
                case .codecs:
                    codecsTab
                case .statistics:
                    statisticsTab
                }
            }
            .maclcTabContent(id: selectedTab)
        }
        .navigationTitle(draft.title.isEmpty ? "Media information" : draft.title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            if selectedTab == .general {
                if hasUnsavedChanges {
                    ToolbarItem(placement: .automatic) {
                        Button("Revert") { draft = baseline }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!hasUnsavedChanges)
                        .keyboardShortcut("s", modifiers: .command)
                }
            }
        }
        .fileImporter(isPresented: $importingArtwork, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result {
                draft.artworkURL = url
                store.setArtwork(url)
            }
        }
        .alert("Could not save metadata", isPresented: errorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "MacLC was unable to save the metadata.")
        }
        .onAppear {
            store.load(item: item)
            baseline = store.metadata
            draft = store.metadata
            expandedStreams = Set(store.streams.map(\.id))
            if store.statisticsAvailable {
                store.startStatisticsUpdates()
            }
        }
        .onChange(of: item?.id) { _, _ in
            store.load(item: item)
            baseline = store.metadata
            draft = store.metadata
        }
        .onDisappear {
            store.stopStatisticsUpdates()
        }
        .onChange(of: store.metadata) { _, updated in
            let wasClean = (draft == baseline)
            let previousArtwork = baseline.artworkURL
            baseline = updated
            if wasClean {
                draft = updated
            } else if draft.artworkURL == previousArtwork {
                draft.artworkURL = updated.artworkURL
            }
        }
        .onChange(of: store.streams) { _, updated in
            expandedStreams.formUnion(updated.map(\.id))
        }
        .onChange(of: store.statisticsAvailable) { _, available in
            if !available, selectedTab == .statistics {
                selectedTab = .general
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 460, idealHeight: 600)
        #endif
    }

    // MARK: General Tab

    private var generalTab: some View {
        Form {
            Section {
                HStack(alignment: .center, spacing: 16) {
                    Button {
                        importingArtwork = true
                    } label: {
                        MacLCArtwork(
                            url: draft.artworkURL,
                            symbol: store.item?.kind.symbol ?? "film",
                            cornerRadius: MacLCMetrics.corner
                        )
                        .frame(width: 88, height: 88)
                    }
                    .buttonStyle(.plain)
                    .maclcHover()
                    .accessibilityLabel("Change artwork")

                    VStack(alignment: .leading, spacing: 8) {
                        Text(draft.title.isEmpty ? "Untitled media" : draft.title)
                            .font(.headline)
                            .lineLimit(2)
                        if !draft.artist.isEmpty {
                            Text(draft.artist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Button {
                            importingArtwork = true
                        } label: {
                            Label("Choose artwork…", systemImage: "photo")
                        }
                        .maclcGlassButton()
                    }
                }
                .padding(.vertical, 4)
            }

            Section("General") {
                TextField("Title", text: $draft.title)
                TextField("Artist", text: $draft.artist)
                TextField("Album", text: $draft.album)
                TextField("Genre", text: $draft.genre)
                TextField("Date", text: $draft.date)
                TextField("Track number", text: $draft.trackNumber)
                if !draft.trackTotal.isEmpty {
                    LabeledContent("Track total", value: draft.trackTotal)
                }
            }

            Section("Show and credits") {
                TextField("Show", text: $draft.showName)
                if !draft.season.isEmpty {
                    LabeledContent("Season", value: draft.season)
                }
                if !draft.episode.isEmpty {
                    LabeledContent("Episode", value: draft.episode)
                }
                TextField("Director", text: $draft.director)
                TextField("Actors", text: $draft.actors)
                TextField("Description", text: $draft.description, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section("Publishing") {
                TextField("Language", text: $draft.language)
                TextField("Publisher", text: $draft.publisher)
                TextField("Copyright", text: $draft.copyright)
                if !draft.encodedBy.isEmpty {
                    LabeledContent("Encoded by", value: draft.encodedBy)
                }
                if !draft.nowPlaying.isEmpty {
                    LabeledContent("Now playing", value: draft.nowPlaying)
                }
            }

            Section("Location") {
                if draft.location.isEmpty {
                    Text("No location")
                        .foregroundStyle(.secondary)
                } else {
                    Text(draft.location)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                    HStack(spacing: 12) {
                        Button {
                            copyToPasteboard(draft.location)
                            copiedLocation = true
                        } label: {
                            Label(copiedLocation ? "Copied" : "Copy location", systemImage: copiedLocation ? "checkmark" : "doc.on.doc")
                        }
                        .maclcGlassButton()

                        if let url = URL(string: draft.location) {
                            ShareLink(item: url) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .maclcGlassButton()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Codec Details Tab

    private var codecsTab: some View {
        Group {
            if store.streams.isEmpty {
                ContentUnavailableView(
                    "No codec details",
                    systemImage: "waveform.badge.magnifyingglass",
                    description: Text("Stream and codec details appear once the media is parsed.")
                )
            } else {
                List {
                    ForEach(store.streams) { stream in
                        DisclosureGroup(isExpanded: bindingForStream(stream.id)) {
                            ForEach(stream.details) { detail in
                                LabeledContent(detail.name) {
                                    Text(detail.value)
                                        .multilineTextAlignment(.trailing)
                                        .textSelection(.enabled)
                                }
                                .contextMenu {
                                    Button {
                                        copyToPasteboard("\(detail.name): \(detail.value)")
                                    } label: {
                                        Label("Copy", systemImage: "doc.on.doc")
                                    }
                                }
                            }
                        } label: {
                            Label(stream.name, systemImage: symbol(for: stream))
                                .font(.headline)
                        }
                    }
                }
            }
        }
    }

    // MARK: Statistics Tab

    private var statisticsTab: some View {
        let stats = store.statistics
        return Form {
            Section("Input") {
                LabeledContent("Read at media", value: formatKiB(stats.inputReadBytes))
                    .monospacedDigit()
                LabeledContent("Input bitrate", value: formatBitrate(stats.inputBitrateKbps))
                    .monospacedDigit()
                LabeledContent("Read packets", value: stats.inputReadPackets.formatted())
                    .monospacedDigit()
            }

            Section("Demux") {
                LabeledContent("Demuxed", value: formatKiB(stats.demuxReadBytes))
                    .monospacedDigit()
                LabeledContent("Stream bitrate", value: formatBitrate(stats.demuxBitrateKbps))
                    .monospacedDigit()
                LabeledContent("Demuxed packets", value: stats.demuxReadPackets.formatted())
                    .monospacedDigit()
                LabeledContent("Corrupted", value: stats.demuxCorrupted.formatted())
                    .monospacedDigit()
                LabeledContent("Discontinuities", value: stats.demuxDiscontinuities.formatted())
                    .monospacedDigit()
            }

            Section("Video") {
                LabeledContent("Decoded blocks", value: stats.decodedVideoBlocks.formatted())
                    .monospacedDigit()
                LabeledContent("Displayed frames", value: stats.displayedFrames.formatted())
                    .monospacedDigit()
                LabeledContent("Late frames", value: stats.lateFrames.formatted())
                    .monospacedDigit()
                LabeledContent("Lost frames", value: stats.lostFrames.formatted())
                    .monospacedDigit()
            }

            Section("Audio") {
                LabeledContent("Decoded blocks", value: stats.decodedAudioBlocks.formatted())
                    .monospacedDigit()
                LabeledContent("Played buffers", value: stats.playedAudioBuffers.formatted())
                    .monospacedDigit()
                LabeledContent("Lost buffers", value: stats.lostAudioBuffers.formatted())
                    .monospacedDigit()
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Helpers

    private func save() {
        store.saveMetadata(draft)
        if store.lastError == nil {
            baseline = draft
        }
    }

    private func bindingForStream(_ id: CodecStreamInfo.ID) -> Binding<Bool> {
        Binding(
            get: { expandedStreams.contains(id) },
            set: { expanded in
                if expanded { expandedStreams.insert(id) } else { expandedStreams.remove(id) }
            }
        )
    }

    private func symbol(for stream: CodecStreamInfo) -> String {
        let typeValue = stream.details.first { $0.name.caseInsensitiveCompare("Type") == .orderedSame }?.value.lowercased() ?? ""
        if typeValue.contains("video") { return "film" }
        if typeValue.contains("audio") { return "waveform" }
        if typeValue.contains("subtitle") { return "captions.bubble" }
        return "doc.text"
    }

    private func formatKiB(_ bytes: Int64) -> String {
        let kib = Double(bytes) / 1024.0
        if kib >= 1024.0 {
            return String(format: "%.1f MiB", kib / 1024.0)
        }
        return String(format: "%.1f KiB", kib)
    }

    private func formatBitrate(_ kbps: Double) -> String {
        String(format: "%.0f kb/s", kbps)
    }

    private func copyToPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Demo Backend

private final class DemoMediaInfoState {
    weak var store: MediaInfoStore?
    var statsTask: Task<Void, Never>?
}

private enum DemoMediaInfoRegistry {
    static let states = NSMapTable<MacLCDemoBackend, DemoMediaInfoState>.weakToStrongObjects()

    static func state(for backend: MacLCDemoBackend) -> DemoMediaInfoState {
        if let existing = states.object(forKey: backend) { return existing }
        let created = DemoMediaInfoState()
        states.setObject(created, forKey: backend)
        return created
    }
}

extension MacLCDemoBackend: MediaInfoBackend {
    public func attach(_ store: MediaInfoStore) {
        let state = DemoMediaInfoRegistry.state(for: self)
        state.store = store
        load(item: nil)
    }

    public func load(item: MediaItem?) {
        guard let store = DemoMediaInfoRegistry.state(for: self).store else { return }
        let target = item ?? Self.videos.first
        store.item = target
        store.metadata = MediaMetadata(
            title: target?.title ?? "Sample Video 1",
            artist: target?.subtitle ?? "Hazen Studio",
            album: "Demo Collection",
            genre: "Documentary",
            trackNumber: target?.trackNumber.map(String.init) ?? "1",
            trackTotal: "12",
            date: target?.year.map(String.init) ?? "2026",
            language: "English",
            publisher: "Hazen Studio",
            copyright: "Copyright © 2026 Hazen Studio",
            director: "Alex Mercer",
            actors: "Jordan Blake, Samira Chen",
            description: "High dynamic range reference recording for playback inspection.",
            encodedBy: "MacLC Encoder",
            location: target?.url?.absoluteString ?? "file:///Movies/sample1.mkv",
            artworkURL: target?.artworkURL
        )
        store.streams = [
            CodecStreamInfo(id: "stream-0", name: "Stream 0", details: [
                CodecDetailItem(name: "Type", value: "Video"),
                CodecDetailItem(name: "Codec", value: "HEVC (H.265) Main 10"),
                CodecDetailItem(name: "Video resolution", value: "3840×2160"),
                CodecDetailItem(name: "Frame rate", value: "23.976 fps"),
                CodecDetailItem(name: "Color primaries", value: "ITU-R BT.2020"),
                CodecDetailItem(name: "Color transfer function", value: "SMPTE ST2084 (PQ)"),
            ]),
            CodecStreamInfo(id: "stream-1", name: "Stream 1", details: [
                CodecDetailItem(name: "Type", value: "Audio"),
                CodecDetailItem(name: "Codec", value: "Dolby Digital Plus (E-AC-3)"),
                CodecDetailItem(name: "Language", value: "English"),
                CodecDetailItem(name: "Channels", value: "3F2M/LFE (5.1)"),
                CodecDetailItem(name: "Sample rate", value: "48000 Hz"),
            ]),
            CodecStreamInfo(id: "stream-2", name: "Stream 2", details: [
                CodecDetailItem(name: "Type", value: "Subtitle"),
                CodecDetailItem(name: "Codec", value: "UTF-8 Plain Text"),
                CodecDetailItem(name: "Language", value: "English"),
            ]),
        ]
        store.statistics = MediaStatistics(
            inputReadBytes: 48_120_320,
            inputReadPackets: 31_420,
            inputBitrateKbps: 18_450,
            demuxReadBytes: 47_890_432,
            demuxReadPackets: 31_200,
            demuxBitrateKbps: 18_210,
            demuxCorrupted: 0,
            demuxDiscontinuities: 0,
            decodedVideoBlocks: 4_320,
            displayedFrames: 4_318,
            lateFrames: 2,
            lostFrames: 0,
            decodedAudioBlocks: 8_410,
            playedAudioBuffers: 8_410,
            lostAudioBuffers: 0
        )
        store.statisticsAvailable = true
    }

    public func saveMetadata(_ metadata: MediaMetadata) throws {
        guard let store = DemoMediaInfoRegistry.state(for: self).store else { return }
        store.metadata = metadata
    }

    public func setArtwork(_ url: URL) {
        guard let store = DemoMediaInfoRegistry.state(for: self).store else { return }
        store.metadata.artworkURL = url
    }

    public func startStatisticsUpdates() {
        let state = DemoMediaInfoRegistry.state(for: self)
        state.statsTask?.cancel()
        state.statsTask = Task { [weak state] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let store = state?.store else { break }
                store.statistics.inputReadBytes += 2_304_000
                store.statistics.inputReadPackets += 1_510
                store.statistics.demuxReadBytes += 2_290_000
                store.statistics.demuxReadPackets += 1_500
                store.statistics.decodedVideoBlocks += 24
                store.statistics.displayedFrames += 24
                store.statistics.decodedAudioBlocks += 47
                store.statistics.playedAudioBuffers += 47
            }
        }
    }

    public func stopStatisticsUpdates() {
        let state = DemoMediaInfoRegistry.state(for: self)
        state.statsTask?.cancel()
        state.statsTask = nil
    }
}

#Preview("Media Information") {
    let app = MacLCDemoBackend.makeApp()
    let mediaInfo = MediaInfoStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCMediaInfoView()
    }
    .maclcEnvironment(app)
    .environment(mediaInfo)
}
