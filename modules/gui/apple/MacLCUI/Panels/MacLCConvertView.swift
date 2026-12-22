/*****************************************************************************
 * MacLCConvertView.swift: Convert & Save transcoding and streaming panel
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

/* Replaces windows/convertandsave/VLCConvertAndSaveWindowController.h/.m,
 * UI/ConvertAndSave.xib, windows/convertandsave/VLCOutput.h/.m and
 * UI/StreamOutput.xib. Lets the user pick a media source, select or customize
 * an encoding profile, choose a file folder or network stream destination and
 * monitor conversion progress. */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Models

/// Encapsulation container supported by Convert & Save profiles.
public enum ConvertContainer: String, CaseIterable, Identifiable, Sendable {
    case mp4, mkv, webm, ts, ogg, avi, wav, flac, raw

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mp4: String(localized: "MP4 / MOV")
        case .mkv: String(localized: "Matroska (MKV)")
        case .webm: String(localized: "WebM")
        case .ts: String(localized: "MPEG-TS")
        case .ogg: String(localized: "Ogg / OGM")
        case .avi: String(localized: "AVI")
        case .wav: String(localized: "WAV")
        case .flac: String(localized: "FLAC")
        case .raw: String(localized: "Raw")
        }
    }

    public var fileExtension: String {
        switch self {
        case .mp4: "mp4"
        case .mkv: "mkv"
        case .webm: "webm"
        case .ts: "ts"
        case .ogg: "ogg"
        case .avi: "avi"
        case .wav: "wav"
        case .flac: "flac"
        case .raw: "mp3"
        }
    }

    /// Containers that cannot be streamed directly over HTTP.
    public var supportsHTTPStreaming: Bool {
        switch self {
        case .mp4, .mkv, .wav: false
        default: true
        }
    }
}

/// Transcoding preset describing container, video, audio and subtitle options.
public struct ConvertProfile: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var container: ConvertContainer
    public var includeVideo: Bool
    public var keepOriginalVideo: Bool
    public var videoCodec: String
    public var videoBitrateKbps: Int
    public var videoFramerate: Double
    public var videoWidth: Int
    public var videoHeight: Int
    public var includeAudio: Bool
    public var keepOriginalAudio: Bool
    public var audioCodec: String
    public var audioBitrateKbps: Int
    public var audioChannels: Int
    public var audioSampleRate: Int
    public var includeSubtitles: Bool
    public var overlaySubtitles: Bool
    public var subtitleCodec: String
    public var isBuiltIn: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        container: ConvertContainer,
        includeVideo: Bool = true,
        keepOriginalVideo: Bool = false,
        videoCodec: String = "H.264",
        videoBitrateKbps: Int = 0,
        videoFramerate: Double = 0,
        videoWidth: Int = 0,
        videoHeight: Int = 0,
        includeAudio: Bool = true,
        keepOriginalAudio: Bool = false,
        audioCodec: String = "AAC",
        audioBitrateKbps: Int = 128,
        audioChannels: Int = 2,
        audioSampleRate: Int = 44_100,
        includeSubtitles: Bool = false,
        overlaySubtitles: Bool = false,
        subtitleCodec: String = "DVB subtitle",
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.container = container
        self.includeVideo = includeVideo
        self.keepOriginalVideo = keepOriginalVideo
        self.videoCodec = videoCodec
        self.videoBitrateKbps = videoBitrateKbps
        self.videoFramerate = videoFramerate
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.includeAudio = includeAudio
        self.keepOriginalAudio = keepOriginalAudio
        self.audioCodec = audioCodec
        self.audioBitrateKbps = audioBitrateKbps
        self.audioChannels = audioChannels
        self.audioSampleRate = audioSampleRate
        self.includeSubtitles = includeSubtitles
        self.overlaySubtitles = overlaySubtitles
        self.subtitleCodec = subtitleCodec
        self.isBuiltIn = isBuiltIn
    }

    public var summary: String {
        var parts = [container.title]
        if includeVideo {
            parts.append(keepOriginalVideo ? "Original video" : videoCodec)
        }
        if includeAudio {
            parts.append(keepOriginalAudio ? "Original audio" : "\(audioCodec) \(audioBitrateKbps) kb/s")
        }
        return parts.joined(separator: " · ")
    }

    public static let videoCodecs = [
        "H.264", "H.265", "AV1", "VP9", "VP8", "MPEG-4", "MPEG-2", "Theora",
    ]
    public static let audioCodecs = [
        "AAC", "MP3", "Opus", "FLAC", "Vorbis", "AC-3", "WAV",
    ]
    public static let subtitleCodecs = [
        "DVB subtitle", "T.140",
    ]
    public static let sampleRates = [8_000, 11_025, 22_050, 44_100, 48_000]
}

/// Output target for Convert & Save.
public enum ConvertDestination: Hashable, Sendable {
    case file(URL)
    case stream(protocolName: String, address: String, port: Int, ttl: Int, sapChannel: String?)
}

/// Live conversion job progress and completion status.
public enum ConvertJobState: Hashable, Sendable {
    case idle
    case running(progress: Double, status: String)
    case completed(URL?)
    case failed(String)
    case cancelled

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

// MARK: - Backend & Store

public protocol ConvertBackend: AnyObject {
    func attach(_ store: ConvertStore)
    func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination)
    func cancelConversion()
    func saveCustomProfile(_ profile: ConvertProfile)
    func deleteProfile(id: ConvertProfile.ID)
}

@Observable
public final class ConvertStore {
    public var profiles: [ConvertProfile] = []
    public var state: ConvertJobState = .idle

    @ObservationIgnored let backend: any ConvertBackend

    public init(backend: any ConvertBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func start(source: URL, profile: ConvertProfile, destination: ConvertDestination) {
        backend.startConversion(source: source, profile: profile, destination: destination)
    }

    public func cancel() {
        backend.cancelConversion()
    }

    public func saveCustomProfile(_ profile: ConvertProfile) {
        backend.saveCustomProfile(profile)
    }

    public func deleteProfile(id: ConvertProfile.ID) {
        backend.deleteProfile(id: id)
    }
}

// MARK: - View

public struct MacLCConvertView: View {
    private enum OutputMode: String, CaseIterable, Identifiable {
        case file = "Save as file"
        case stream = "Stream"
        var id: String { rawValue }
    }

    private enum StreamProtocol: String, CaseIterable, Identifiable {
        case http = "HTTP"
        case mmsh = "MMSH"
        case rtp = "RTP"
        case udp = "UDP"
        var id: String { rawValue }
        var supportsMulticastOptions: Bool { self == .rtp || self == .udp }
    }

    @Environment(ConvertStore.self) private var store
    @Environment(PlayerStore.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var sourceURL: URL?
    @State private var selectedProfileID: ConvertProfile.ID = ""
    @State private var customOverride: ConvertProfile?
    @State private var outputMode: OutputMode = .file
    @State private var destinationFolderURL: URL?
    @State private var outputFilename = ""

    @State private var streamProtocol: StreamProtocol = .rtp
    @State private var streamAddress = ""
    @State private var streamPort = 8080
    @State private var streamTTL = 1
    @State private var sapAnnouncement = false
    @State private var sapChannelName = ""

    private enum ActiveImporter {
        case source
        case destinationFolder
    }

    @State private var activeImporter: ActiveImporter?
    @State private var showingCustomize = false
    @State private var validationMessage: String?

    public init() {}

    private var activeProfile: ConvertProfile? {
        if let customOverride, customOverride.id == selectedProfileID {
            return customOverride
        }
        return store.profiles.first { $0.id == selectedProfileID } ?? store.profiles.first
    }

    private var resolvedFileDestination: URL? {
        guard let folder = destinationFolderURL else { return nil }
        let trimmed = outputFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return folder.appendingPathComponent(trimmed)
    }

    private var canStart: Bool {
        guard !store.state.isRunning, sourceURL != nil, activeProfile != nil else { return false }
        switch outputMode {
        case .file:
            return resolvedFileDestination != nil
        case .stream:
            return !streamAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var validationPresented: Binding<Bool> {
        Binding(
            get: { validationMessage != nil },
            set: { if !$0 { validationMessage = nil } }
        )
    }

    public var body: some View {
        Form {
            sourceSection
            profileSection
            destinationSection
            progressSection
        }
        .formStyle(.grouped)
        .navigationTitle("Convert and save")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                if store.state.isRunning {
                    Button("Cancel", role: .destructive) {
                        store.cancel()
                    }
                } else {
                    Button(outputMode == .file ? "Convert" : "Stream") {
                        startConversion()
                    }
                    .disabled(!canStart)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { activeImporter != nil },
                set: { if !$0 { activeImporter = nil } }
            ),
            allowedContentTypes: activeImporter == .destinationFolder
                ? [.folder]
                : [.audiovisualContent, .movie, .audio, .data]
        ) { result in
            let kind = activeImporter
            activeImporter = nil
            if case .success(let url) = result {
                switch kind {
                case .source:
                    selectSource(url)
                case .destinationFolder:
                    destinationFolderURL = url
                case nil:
                    break
                }
            }
        }
        .dropDestination(for: URL.self) { items, _ in
            guard let first = items.first else { return false }
            selectSource(first)
            return true
        }
        .sheet(isPresented: $showingCustomize) {
            if let profile = activeProfile {
                NavigationStack {
                    ConvertProfileEditorSheet(
                        profile: profile,
                        onApply: { edited in
                            customOverride = edited
                            selectedProfileID = edited.id
                            syncFilenameExtension(for: edited)
                        },
                        onSaveNew: { created in
                            store.saveCustomProfile(created)
                            customOverride = nil
                            selectedProfileID = created.id
                            syncFilenameExtension(for: created)
                        },
                        onDelete: profile.isBuiltIn ? nil : {
                            store.deleteProfile(id: profile.id)
                            customOverride = nil
                            selectedProfileID = store.profiles.first?.id ?? ""
                        }
                    )
                }
            }
        }
        .alert("Cannot start conversion", isPresented: validationPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(validationMessage ?? "")
        }
        .onAppear {
            if selectedProfileID.isEmpty, let first = store.profiles.first {
                selectedProfileID = first.id
            }
        }
        .onChange(of: selectedProfileID) { _, newID in
            if customOverride?.id != newID {
                customOverride = nil
            }
            if let profile = activeProfile {
                syncFilenameExtension(for: profile)
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 460, idealHeight: 580)
        #endif
    }

    // MARK: Sections

    private var sourceSection: some View {
        Section {
            if let sourceURL {
                LabeledContent("Media") {
                    Text(sourceURL.lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(sourceURL.path(percentEncoded: false))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text("Choose a file or drop media onto this panel.")
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    activeImporter = .source
                } label: {
                    Label("Choose file…", systemImage: "folder")
                }
                .maclcGlassButton()

                if let playingURL = player.current?.url {
                    Button {
                        selectSource(playingURL)
                    } label: {
                        Label("Use current media", systemImage: "play.circle")
                    }
                    .maclcGlassButton()
                }
            }
        } header: {
            Text("Source")
        }
    }

    private var profileSection: some View {
        Section {
            Picker("Profile", selection: $selectedProfileID) {
                ForEach(store.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }

            if let profile = activeProfile {
                Text(profile.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                showingCustomize = true
            } label: {
                Label("Customize profile…", systemImage: "slider.horizontal.3")
            }
            .maclcGlassButton()
            .disabled(activeProfile == nil)
        } header: {
            Text("Profile")
        }
    }

    private var destinationSection: some View {
        Section {
            Picker("Output", selection: $outputMode) {
                ForEach(OutputMode.allCases) { mode in
                    Text(LocalizedStringKey(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if outputMode == .file {
                LabeledContent("Folder") {
                    Text(destinationFolderURL?.lastPathComponent ?? String(localized: "Not chosen"))
                        .foregroundStyle(destinationFolderURL == nil ? .secondary : .primary)
                        .lineLimit(1)
                }
                TextField("File name", text: $outputFilename)
                Button {
                    activeImporter = .destinationFolder
                } label: {
                    Label("Choose folder…", systemImage: "folder.badge.plus")
                }
                .maclcGlassButton()

                if let destination = resolvedFileDestination {
                    Text(destination.path(percentEncoded: false))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } else {
                Picker("Protocol", selection: $streamProtocol) {
                    ForEach(StreamProtocol.allCases) { proto in
                        Text(proto.rawValue).tag(proto)
                    }
                }
                TextField("Address", text: $streamAddress, prompt: Text("239.255.1.1 or host"))
                TextField("Port", value: $streamPort, format: .number.grouping(.never))
                if streamProtocol.supportsMulticastOptions {
                    Stepper("TTL: \(streamTTL)", value: $streamTTL, in: 1...255)
                    Toggle("SAP announcement", isOn: $sapAnnouncement)
                    if sapAnnouncement {
                        TextField("Channel name", text: $sapChannelName)
                    }
                }
            }
        } header: {
            Text("Destination")
        }
    }

    private var progressSection: some View {
        Section {
            switch store.state {
            case .idle:
                Button {
                    startConversion()
                } label: {
                    Label(outputMode == .file ? "Start conversion" : "Start stream", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .maclcGlassButton(prominent: true)
                .disabled(!canStart)

            case .running(let progress, let status):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(status)
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: min(max(progress, 0), 1))
                    Button(role: .destructive) {
                        store.cancel()
                    } label: {
                        Label("Cancel conversion", systemImage: "xmark.circle")
                    }
                    .maclcGlassButton()
                }
                .padding(.vertical, 4)

            case .completed(let url):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Conversion complete", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.headline)
                    if let url {
                        Text(url.path(percentEncoded: false))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Button {
                        startConversion()
                    } label: {
                        Label("Convert again", systemImage: "arrow.clockwise")
                    }
                    .maclcGlassButton()
                    .disabled(!canStart)
                }
                .padding(.vertical, 4)

            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Conversion failed", systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                        .font(.headline)
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        startConversion()
                    } label: {
                        Label("Try again", systemImage: "arrow.clockwise")
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(!canStart)
                }
                .padding(.vertical, 4)

            case .cancelled:
                VStack(alignment: .leading, spacing: 8) {
                    Label("Conversion cancelled", systemImage: "minus.circle")
                        .foregroundStyle(.secondary)
                    Button {
                        startConversion()
                    } label: {
                        Label("Start conversion", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(!canStart)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Progress")
        }
    }

    // MARK: Actions

    private func selectSource(_ url: URL) {
        sourceURL = url
        if destinationFolderURL == nil, url.isFileURL {
            destinationFolderURL = url.deletingLastPathComponent()
        }
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = activeProfile?.container.fileExtension ?? "mp4"
        outputFilename = "\(stem)-converted.\(ext)"
    }

    private func syncFilenameExtension(for profile: ConvertProfile) {
        guard !outputFilename.isEmpty else { return }
        let url = URL(fileURLWithPath: outputFilename)
        let stem = url.deletingPathExtension().lastPathComponent
        outputFilename = "\(stem).\(profile.container.fileExtension)"
    }

    private func startConversion() {
        guard let sourceURL, let profile = activeProfile else { return }

        let destination: ConvertDestination
        switch outputMode {
        case .file:
            guard let target = resolvedFileDestination else {
                validationMessage = "Choose an output folder and file name."
                return
            }
            destination = .file(target)

        case .stream:
            let address = streamAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty else {
                validationMessage = "Enter a destination address to stream."
                return
            }
            if streamProtocol == .http, !profile.container.supportsHTTPStreaming {
                validationMessage = "Media in \(profile.container.title) cannot be streamed over HTTP. Choose MPEG-TS, WebM or Ogg."
                return
            }
            if streamProtocol.supportsMulticastOptions, sapAnnouncement,
               sapChannelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationMessage = "Enter a channel name for SAP stream announcement."
                return
            }
            destination = .stream(
                protocolName: streamProtocol.rawValue,
                address: address,
                port: streamPort,
                ttl: streamTTL,
                sapChannel: sapAnnouncement ? sapChannelName.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            )
        }

        store.start(source: sourceURL, profile: profile, destination: destination)
    }
}

// MARK: - Profile Editor Sheet

private struct ConvertProfileEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ConvertProfile
    @State private var showingSaveAs = false
    @State private var newProfileName = ""

    let onApply: (ConvertProfile) -> Void
    let onSaveNew: (ConvertProfile) -> Void
    let onDelete: (() -> Void)?

    init(
        profile: ConvertProfile,
        onApply: @escaping (ConvertProfile) -> Void,
        onSaveNew: @escaping (ConvertProfile) -> Void,
        onDelete: (() -> Void)?
    ) {
        _draft = State(initialValue: profile)
        self.onApply = onApply
        self.onSaveNew = onSaveNew
        self.onDelete = onDelete
    }

    var body: some View {
        Form {
            Section("Encapsulation") {
                Picker("Container", selection: $draft.container) {
                    ForEach(ConvertContainer.allCases) { container in
                        Text(container.title).tag(container)
                    }
                }
            }

            Section("Video") {
                Toggle("Include video", isOn: $draft.includeVideo)
                if draft.includeVideo {
                    Toggle("Keep original video track", isOn: $draft.keepOriginalVideo)
                    if !draft.keepOriginalVideo {
                        Picker("Codec", selection: $draft.videoCodec) {
                            ForEach(ConvertProfile.videoCodecs, id: \.self) { Text($0).tag($0) }
                        }
                        TextField("Bitrate (kb/s, 0 = auto)", value: $draft.videoBitrateKbps, format: .number)
                        TextField("Frame rate (0 = source)", value: $draft.videoFramerate, format: .number)
                        TextField("Width (0 = auto)", value: $draft.videoWidth, format: .number)
                        TextField("Height (0 = auto)", value: $draft.videoHeight, format: .number)
                    }
                }
            }

            Section("Audio") {
                Toggle("Include audio", isOn: $draft.includeAudio)
                if draft.includeAudio {
                    Toggle("Keep original audio track", isOn: $draft.keepOriginalAudio)
                    if !draft.keepOriginalAudio {
                        Picker("Codec", selection: $draft.audioCodec) {
                            ForEach(ConvertProfile.audioCodecs, id: \.self) { Text($0).tag($0) }
                        }
                        TextField("Bitrate (kb/s)", value: $draft.audioBitrateKbps, format: .number)
                        Stepper("Channels: \(draft.audioChannels)", value: $draft.audioChannels, in: 1...8)
                        Picker("Sample rate", selection: $draft.audioSampleRate) {
                            ForEach(ConvertProfile.sampleRates, id: \.self) { rate in
                                Text("\(rate) Hz").tag(rate)
                            }
                        }
                    }
                }
            }

            Section("Subtitles") {
                Toggle("Include subtitles", isOn: $draft.includeSubtitles)
                if draft.includeSubtitles {
                    Picker("Codec", selection: $draft.subtitleCodec) {
                        ForEach(ConvertProfile.subtitleCodecs, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("Overlay subtitles on video", isOn: $draft.overlaySubtitles)
                }
            }

            Section {
                Button {
                    newProfileName = "\(draft.name) Copy"
                    showingSaveAs = true
                } label: {
                    Label("Save as new profile…", systemImage: "plus.rectangle.on.folder")
                }
                if let onDelete {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Delete profile", systemImage: "trash")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Customize profile")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    onApply(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .alert("Save as new profile", isPresented: $showingSaveAs) {
            TextField("Profile name", text: $newProfileName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                var saved = draft
                saved.id = UUID().uuidString
                saved.name = trimmed
                saved.isBuiltIn = false
                onSaveNew(saved)
                dismiss()
            }
        } message: {
            Text("Enter a name for the new conversion profile.")
        }
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 500, minHeight: 460, idealHeight: 560)
        #endif
    }
}

// MARK: - Demo Backend

private final class DemoConvertState {
    weak var store: ConvertStore?
    var task: Task<Void, Never>?
}

private enum DemoConvertRegistry {
    static let states = NSMapTable<MacLCDemoBackend, DemoConvertState>.weakToStrongObjects()

    static func state(for backend: MacLCDemoBackend) -> DemoConvertState {
        if let existing = states.object(forKey: backend) { return existing }
        let created = DemoConvertState()
        states.setObject(created, forKey: backend)
        return created
    }
}

extension MacLCDemoBackend: ConvertBackend {
    public func attach(_ store: ConvertStore) {
        let state = DemoConvertRegistry.state(for: self)
        state.store = store
        store.profiles = [
            ConvertProfile(id: "mp4-h264", name: "Video — H.264 + AAC (MP4)", container: .mp4,
                           videoCodec: "H.264", audioCodec: "AAC", audioBitrateKbps: 192, isBuiltIn: true),
            ConvertProfile(id: "mp4-hevc", name: "Video — H.265 + AAC (MP4)", container: .mp4,
                           videoCodec: "H.265", audioCodec: "AAC", audioBitrateKbps: 192, isBuiltIn: true),
            ConvertProfile(id: "webm-vp9", name: "Video — VP9 + Opus (WebM)", container: .webm,
                           videoCodec: "VP9", videoBitrateKbps: 2000, audioCodec: "Opus", audioBitrateKbps: 128, isBuiltIn: true),
            ConvertProfile(id: "ts-h264", name: "Video — H.264 + MP3 (TS)", container: .ts,
                           videoCodec: "H.264", videoBitrateKbps: 1500, audioCodec: "MP3", audioBitrateKbps: 128, isBuiltIn: true),
            ConvertProfile(id: "mkv-h264", name: "Video — H.264 + AAC (MKV)", container: .mkv,
                           videoCodec: "H.264", audioCodec: "AAC", audioBitrateKbps: 192, isBuiltIn: true),
            ConvertProfile(id: "audio-mp3", name: "Audio — MP3", container: .raw,
                           includeVideo: false, audioCodec: "MP3", audioBitrateKbps: 192, isBuiltIn: true),
            ConvertProfile(id: "audio-flac", name: "Audio — FLAC", container: .flac,
                           includeVideo: false, audioCodec: "FLAC", audioBitrateKbps: 0, isBuiltIn: true),
            ConvertProfile(id: "audio-wav", name: "Audio — WAV", container: .wav,
                           includeVideo: false, audioCodec: "WAV", audioBitrateKbps: 0, isBuiltIn: true),
        ]
    }

    public func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination) {
        let state = DemoConvertRegistry.state(for: self)
        state.task?.cancel()
        let outputURL: URL? = switch destination {
        case .file(let url): url
        case .stream: nil
        }

        state.store?.state = .running(progress: 0, status: "Preparing \(source.lastPathComponent)…")
        state.task = Task { [weak state] in
            for step in 1...20 {
                try? await Task.sleep(for: .milliseconds(150))
                if Task.isCancelled { return }
                let fraction = Double(step) / 20.0
                state?.store?.state = .running(progress: fraction, status: "Converting with \(profile.name)…")
            }
            if !Task.isCancelled {
                state?.store?.state = .completed(outputURL)
            }
        }
    }

    public func cancelConversion() {
        let state = DemoConvertRegistry.state(for: self)
        state.task?.cancel()
        state.task = nil
        state.store?.state = .cancelled
    }

    public func saveCustomProfile(_ profile: ConvertProfile) {
        guard let store = DemoConvertRegistry.state(for: self).store else { return }
        if let idx = store.profiles.firstIndex(where: { $0.id == profile.id }) {
            store.profiles[idx] = profile
        } else {
            store.profiles.append(profile)
        }
    }

    public func deleteProfile(id: ConvertProfile.ID) {
        DemoConvertRegistry.state(for: self).store?.profiles.removeAll { $0.id == id }
    }
}

#Preview("Convert and Save") {
    let app = MacLCDemoBackend.makeApp()
    let convert = ConvertStore(backend: MacLCDemoBackend())
    NavigationStack {
        MacLCConvertView()
    }
    .maclcEnvironment(app)
    .environment(convert)
}
