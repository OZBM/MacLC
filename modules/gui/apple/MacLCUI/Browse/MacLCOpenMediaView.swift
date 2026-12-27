/*****************************************************************************
 * MacLCOpenMediaView.swift: open files, URLs, discs and capture devices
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

/* Replaces VLCOpenWindowController and UI/Open.xib (including netUDPPanel and
 * fileSubSheet). File and Network work on all platforms; Disc and Capture are
 * macOS-only where the plugin backend supplies mounted optical discs and
 * AVFoundation capture devices. */

import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Open Media Backend & Store

/// Extra open options that MediaItem alone does not carry (custom timing,
/// synchronous media, external subtitle parameters, and macOS disc/capture
/// discovery).
public struct OpenMediaOptions: Hashable, Sendable {
    public var startTimeSeconds: TimeInterval?
    public var stopTimeSeconds: TimeInterval?
    public var synchronousMediaURL: URL?
    public var treatAsPipe: Bool
    public var subtitleURL: URL?
    public var subtitleOverrideTiming: Bool
    public var subtitleDelaySeconds: Double
    public var subtitleFPS: Double?
    public var subtitleEncoding: String
    public var subtitleAlignment: Int

    public init(startTimeSeconds: TimeInterval? = nil,
                stopTimeSeconds: TimeInterval? = nil,
                synchronousMediaURL: URL? = nil,
                treatAsPipe: Bool = false,
                subtitleURL: URL? = nil,
                subtitleOverrideTiming: Bool = false,
                subtitleDelaySeconds: Double = 0,
                subtitleFPS: Double? = nil,
                subtitleEncoding: String = "UTF-8",
                subtitleAlignment: Int = 0) {
        self.startTimeSeconds = startTimeSeconds
        self.stopTimeSeconds = stopTimeSeconds
        self.synchronousMediaURL = synchronousMediaURL
        self.treatAsPipe = treatAsPipe
        self.subtitleURL = subtitleURL
        self.subtitleOverrideTiming = subtitleOverrideTiming
        self.subtitleDelaySeconds = subtitleDelaySeconds
        self.subtitleFPS = subtitleFPS
        self.subtitleEncoding = subtitleEncoding
        self.subtitleAlignment = subtitleAlignment
    }
}

/// Discovered optical disc for the macOS Disc tab (filled by the plugin backend).
public struct OpenDiscSource: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case dvd, audioCD, vcd, bluray }
    public var id: String
    public var title: String
    public var kind: Kind
    public var url: URL
    public var trackCount: Int?

    public init(id: String, title: String, kind: Kind, url: URL, trackCount: Int? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.url = url
        self.trackCount = trackCount
    }
}

/// Discovered capture device or display for the macOS Capture tab (filled by the plugin backend).
public struct OpenCaptureDevice: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case video, audio, screen }
    public var id: String
    public var name: String
    public var kind: Kind
    public var url: URL

    public init(id: String, name: String, kind: Kind, url: URL) {
        self.id = id
        self.name = name
        self.kind = kind
        self.url = url
    }
}

public protocol OpenMediaBackend: AnyObject {
    func attach(_ store: OpenMediaStore)
    func refreshDevices()
    func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem])
}

@Observable
public final class OpenMediaStore {
    public var discs: [OpenDiscSource] = []
    public var captureDevices: [OpenCaptureDevice] = []
    public var lastPreparedOptions: OpenMediaOptions?

    @ObservationIgnored let backend: any OpenMediaBackend

    public init(backend: any OpenMediaBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func refreshDevices() { backend.refreshDevices() }
    public func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) {
        lastPreparedOptions = options
        backend.prepareOptions(options, for: items)
    }
}

extension MacLCDemoBackend: OpenMediaBackend {
    public func attach(_ store: OpenMediaStore) {
        populateDemoOpenDevices(store)
    }

    public func refreshDevices() {
        // Sample data is static in the demo backend; the macOS plugin backend
        // rescans mounted discs and AVFoundation / CGDisplay capture sources.
    }

    public func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) {
        if let start = options.startTimeSeconds, start > 0,
           let length = player?.length, length.seconds > 0 {
            player?.seek(to: min(max(start / length.seconds, 0), 1))
        }
    }

    private func populateDemoOpenDevices(_ store: OpenMediaStore) {
        #if os(macOS)
        store.discs = [
            OpenDiscSource(id: "demo-dvd", title: "Sample Movie DVD", kind: .dvd,
                           url: URL(string: "dvdnav:///dev/rdisk2")!),
            OpenDiscSource(id: "demo-cd", title: "Audio CD", kind: .audioCD,
                           url: URL(string: "cdda:///dev/rdisk3")!, trackCount: 12),
        ]
        store.captureDevices = [
            OpenCaptureDevice(id: "cam-1", name: "Built-in Camera", kind: .video,
                              url: URL(string: "avcapture://built-in-camera")!),
            OpenCaptureDevice(id: "mic-1", name: "Built-in Microphone", kind: .audio,
                              url: URL(string: "avaudiocapture://built-in-mic")!),
            OpenCaptureDevice(id: "scr-1", name: "Main Display (2560×1440)", kind: .screen,
                              url: URL(string: "screen://")!),
        ]
        #endif
    }
}

// MARK: - Open Media View

public struct MacLCOpenMediaView: View {
    public enum Tab: String, CaseIterable, Identifiable, Hashable, Sendable {
        case file
        case network
        #if os(macOS)
        case disc
        case capture
        #endif

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .file: String(localized: "File")
            case .network: String(localized: "Network")
            #if os(macOS)
            case .disc: String(localized: "Disc")
            case .capture: String(localized: "Capture")
            #endif
            }
        }

        public var symbol: String {
            switch self {
            case .file: "doc"
            case .network: "network"
            #if os(macOS)
            case .disc: "opticaldisc"
            case .capture: "video"
            #endif
            }
        }
    }

    @Environment(MacLCAppModel.self) private var app
    @Environment(OpenMediaStore.self) private var openMediaStore: OpenMediaStore?
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Tab

    // File tab
    @State private var selectedFiles: [URL] = []
    @State private var importingFiles = false
    @State private var treatAsPipe = false
    @State private var useSubtitleFile = false
    @State private var subtitleURL: URL?
    @State private var importingSubtitle = false
    @State private var showSubtitleOptions = false
    @State private var subtitleOverrideTiming = false
    @State private var subtitleDelaySeconds = 0.0
    @State private var subtitleFPS = 1.0
    @State private var subtitleEncoding = "UTF-8"
    @State private var subtitleAlignment = 0

    // Network tab
    @State private var networkURLText = ""
    @AppStorage("MacLCOpenRecentNetworkURLs") private var recentNetworkURLsData = "[]"
    @State private var showUDPSheet = false

    // Advanced options
    @State private var showAdvanced = false
    @State private var useCustomTiming = false
    @State private var startTimeText = ""
    @State private var stopTimeText = ""
    @State private var useSynchronousMedia = false
    @State private var synchronousMediaURL: URL?
    @State private var importingSynchronousMedia = false

    // Disc & Capture (macOS only; filled by the plugin backend)
    #if os(macOS)
    @State private var selectedDiscID: String?
    @State private var customDiscFolderURL: URL?
    @State private var importingDiscFolder = false
    @State private var disableDVDMenus = false
    @State private var discTitle = 1
    @State private var discChapter = 1

    enum CaptureMode: String, CaseIterable, Identifiable {
        case inputDevices = "Input Devices"
        case screen = "Screen"
        var id: String { rawValue }
    }
    @State private var captureMode: CaptureMode = .inputDevices
    @State private var captureVideoEnabled = true
    @State private var captureAudioEnabled = false
    @State private var selectedVideoDeviceID: String?
    @State private var selectedAudioDeviceID: String?
    @State private var selectedScreenID: String?
    @State private var screenFPS = 30
    @State private var screenLeft = 0
    @State private var screenTop = 0
    @State private var screenWidth = 0
    @State private var screenHeight = 0
    @State private var screenFollowMouse = false
    @State private var screenCaptureAudio = false
    #endif

    public init(initialTab: Tab = .file) {
        _selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Input Type", selection: $selectedTab) {
                        ForEach(Tab.allCases) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                switch selectedTab {
                case .file:
                    fileTabSections
                case .network:
                    networkTabSections
                #if os(macOS)
                case .disc:
                    discTabSections
                case .capture:
                    captureTabSections
                #endif
                }

                advancedSection
            }
            .formStyle(.grouped)
            .navigationTitle("Open Media")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open", action: openSelectedMedia)
                        .maclcGlassButton(prominent: true)
                        .disabled(!canOpen)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .fileImporter(isPresented: $importingFiles,
                          allowedContentTypes: [.audiovisualContent, .data],
                          allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    for url in urls where !selectedFiles.contains(url) {
                        selectedFiles.append(url)
                    }
                }
            }
            .fileImporter(isPresented: $importingSubtitle,
                          allowedContentTypes: [.plainText, .data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let first = urls.first {
                    subtitleURL = first
                    useSubtitleFile = true
                }
            }
            .fileImporter(isPresented: $importingSynchronousMedia,
                          allowedContentTypes: [.audiovisualContent, .data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let first = urls.first {
                    synchronousMediaURL = first
                    useSynchronousMedia = true
                }
            }
            #if os(macOS)
            .fileImporter(isPresented: $importingDiscFolder,
                          allowedContentTypes: [.folder],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let first = urls.first {
                    customDiscFolderURL = first
                }
            }
            #endif
            .sheet(isPresented: $showSubtitleOptions) {
                MacLCOpenSubtitleSheet(
                    subtitleURL: $subtitleURL,
                    overrideTiming: $subtitleOverrideTiming,
                    delaySeconds: $subtitleDelaySeconds,
                    fps: $subtitleFPS,
                    encoding: $subtitleEncoding,
                    alignment: $subtitleAlignment,
                    onChooseFile: { importingSubtitle = true }
                )
            }
            .sheet(isPresented: $showUDPSheet) {
                MacLCOpenUDPSheet { mrlString in
                    networkURLText = mrlString
                }
            }
            #if os(macOS)
            .onAppear {
                openMediaStore?.refreshDevices()
                if selectedDiscID == nil { selectedDiscID = openMediaStore?.discs.first?.id }
                if selectedVideoDeviceID == nil { selectedVideoDeviceID = videoCaptureDevices.first?.id }
                if selectedAudioDeviceID == nil { selectedAudioDeviceID = audioCaptureDevices.first?.id }
                if selectedScreenID == nil { selectedScreenID = screenCaptureDevices.first?.id }
            }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
    }

    // MARK: - File Tab

    @ViewBuilder
    private var fileTabSections: some View {
        Section("Media Files") {
            if selectedFiles.isEmpty {
                Button {
                    importingFiles = true
                } label: {
                    Label("Choose Files…", systemImage: "doc.badge.plus")
                }
            } else {
                ForEach(selectedFiles, id: \.self) { url in
                    HStack(spacing: 10) {
                        Image(systemName: inferredKind(for: url).symbol)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent).lineLimit(1)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            selectedFiles.removeAll { $0 == url }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .maclcHitTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(url.lastPathComponent)")
                    }
                }
                Button {
                    importingFiles = true
                } label: {
                    Label("Add Files…", systemImage: "plus")
                }
                #if os(macOS)
                Toggle("Treat as a pipe rather than as a file", isOn: $treatAsPipe)
                #endif
            }
        }

        Section("Subtitles") {
            Toggle("Add subtitle file", isOn: $useSubtitleFile)
            if useSubtitleFile {
                HStack {
                    if let subtitleURL {
                        Label(subtitleURL.lastPathComponent, systemImage: "captions.bubble")
                            .lineLimit(1)
                    } else {
                        Text("No subtitle file selected")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Choose…") { importingSubtitle = true }
                    Button("Options…") { showSubtitleOptions = true }
                }
            }
        }
    }

    // MARK: - Network Tab

    @ViewBuilder
    private var networkTabSections: some View {
        Section {
            TextField("URL", text: $networkURLText, prompt: Text("https://example.com/stream.m3u8"))
                #if !os(macOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()

            if let validationError = networkValidationMessage {
                Label(validationError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Button("Open RTP/UDP Stream…") {
                showUDPSheet = true
            }
        } header: {
            Text("Stream URL")
        } footer: {
            Text("Supports HTTP, HTTPS, RTSP, RTMP, MMS, FTP, SFTP, SMB, NFS, RTP, and UDP streams.")
        }

        if !recentNetworkURLs.isEmpty {
            Section("Recent URLs") {
                ForEach(recentNetworkURLs, id: \.self) { recent in
                    Button {
                        networkURLText = recent
                    } label: {
                        HStack {
                            Text(recent)
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Spacer()
                            if trimmedNetworkURL == recent {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            removeRecentNetworkURL(recent)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button("Use URL") { networkURLText = recent }
                        Button("Remove", role: .destructive) { removeRecentNetworkURL(recent) }
                    }
                }
                Button("Clear Recent URLs", role: .destructive) {
                    recentNetworkURLsData = "[]"
                }
            }
        }
    }

    // MARK: - Disc & Capture Tabs (macOS only)

    #if os(macOS)
    // Disc discovery (mounted optical drives, VIDEO_TS/BDMV scanning, dvdnav/cdda/vcd/bluray MRLs)
    // is populated by the macOS plugin backend via OpenMediaStore.
    @ViewBuilder
    private var discTabSections: some View {
        Section("Optical Disc") {
            let discs = openMediaStore?.discs ?? []
            if discs.isEmpty && customDiscFolderURL == nil {
                ContentUnavailableView("No Disc Inserted",
                                       systemImage: "opticaldisc",
                                       description: Text("Insert an optical disc or choose a VIDEO_TS or BDMV folder."))
            } else if !discs.isEmpty {
                Picker("Disc", selection: $selectedDiscID) {
                    ForEach(discs) { disc in
                        Text(disc.title).tag(Optional(disc.id))
                    }
                }
            }

            if let customDiscFolderURL {
                HStack {
                    Label(customDiscFolderURL.lastPathComponent, systemImage: "folder")
                    Spacer()
                    Button("Clear") { self.customDiscFolderURL = nil }
                }
            }

            Button("Open VIDEO_TS or BDMV Folder…") {
                importingDiscFolder = true
            }
        }

        if let activeDisc, activeDisc.kind == .dvd {
            Section("DVD Playback") {
                Toggle("Disable DVD menus", isOn: $disableDVDMenus)
                if disableDVDMenus {
                    Stepper("Title: \(discTitle)", value: $discTitle, in: 1...99)
                    Stepper("Chapter: \(discChapter)", value: $discChapter, in: 1...999)
                }
            }
        } else if let activeDisc, activeDisc.kind == .vcd {
            Section("VCD Playback") {
                Stepper("Title: \(discTitle)", value: $discTitle, in: 1...99)
                Stepper("Chapter: \(discChapter)", value: $discChapter, in: 1...999)
            }
        }
    }

    // Capture device & display enumeration (AVCaptureDevice + CGGetOnlineDisplayList)
    // is populated by the macOS plugin backend via OpenMediaStore.
    @ViewBuilder
    private var captureTabSections: some View {
        Section("Capture Mode") {
            Picker("Mode", selection: $captureMode) {
                ForEach(CaptureMode.allCases) { mode in
                    Text(LocalizedStringKey(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }

        switch captureMode {
        case .inputDevices:
            Section("Devices") {
                Toggle("Video capture device", isOn: $captureVideoEnabled)
                if captureVideoEnabled {
                    if videoCaptureDevices.isEmpty {
                        Text("No video devices available").foregroundStyle(.secondary)
                    } else {
                        Picker("Camera", selection: $selectedVideoDeviceID) {
                            ForEach(videoCaptureDevices) { device in
                                Text(device.name).tag(Optional(device.id))
                            }
                        }
                    }
                }

                Toggle("Audio capture device", isOn: $captureAudioEnabled)
                if captureAudioEnabled {
                    if audioCaptureDevices.isEmpty {
                        Text("No audio devices available").foregroundStyle(.secondary)
                    } else {
                        Picker("Microphone", selection: $selectedAudioDeviceID) {
                            ForEach(audioCaptureDevices) { device in
                                Text(device.name).tag(Optional(device.id))
                            }
                        }
                    }
                }
            }

        case .screen:
            Section("Screen Recording") {
                if screenCaptureDevices.isEmpty {
                    Text("Primary display (screen://)").foregroundStyle(.secondary)
                } else {
                    Picker("Screen", selection: $selectedScreenID) {
                        ForEach(screenCaptureDevices) { screen in
                            Text(screen.name).tag(Optional(screen.id))
                        }
                    }
                }
                Stepper("Frames per second: \(screenFPS)", value: $screenFPS, in: 1...120)
                Toggle("Follow the mouse", isOn: $screenFollowMouse)
                Toggle("Capture audio", isOn: $screenCaptureAudio)
                if screenCaptureAudio, !audioCaptureDevices.isEmpty {
                    Picker("Audio input", selection: $selectedAudioDeviceID) {
                        ForEach(audioCaptureDevices) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                }
            }
            Section("Capture Region") {
                Stepper("Left: \(screenLeft) px", value: $screenLeft, in: 0...8192, step: 16)
                Stepper("Top: \(screenTop) px", value: $screenTop, in: 0...8192, step: 16)
                Stepper("Width: \(screenWidth == 0 ? "Full" : "\(screenWidth) px")", value: $screenWidth, in: 0...8192, step: 16)
                Stepper("Height: \(screenHeight == 0 ? "Full" : "\(screenHeight) px")", value: $screenHeight, in: 0...8192, step: 16)
            }
        }
    }
    #endif

    // MARK: - Advanced Options

    @ViewBuilder
    private var advancedSection: some View {
        Section {
            DisclosureGroup("Advanced Options", isExpanded: $showAdvanced) {
                Toggle("Custom playback timing", isOn: $useCustomTiming)
                if useCustomTiming {
                    TextField("Start time", text: $startTimeText, prompt: Text("e.g. 1:30 or 90"))
                    TextField("Stop time", text: $stopTimeText, prompt: Text("e.g. 5:00 or 300"))
                    if timingValidationError {
                        Label("Enter times in seconds or MM:SS / HH:MM:SS.", systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Toggle("Play another media synchronously", isOn: $useSynchronousMedia)
                if useSynchronousMedia {
                    HStack {
                        if let synchronousMediaURL {
                            Label(synchronousMediaURL.lastPathComponent, systemImage: "waveform")
                                .lineLimit(1)
                        } else {
                            Text("No secondary file selected")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Choose…") { importingSynchronousMedia = true }
                    }
                }

                if let mrl = previewMRL {
                    LabeledContent("Media Resource Locator") {
                        Text(mrl)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    // MARK: - Validation & Playback

    private var trimmedNetworkURL: String {
        networkURLText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validatedNetworkURL: URL? {
        Self.validateNetworkURL(trimmedNetworkURL)
    }

    private var networkValidationMessage: String? {
        guard !trimmedNetworkURL.isEmpty, validatedNetworkURL == nil else { return nil }
        return String(localized: "Enter a valid stream URL including a scheme (such as https:// or rtsp://).")
    }

    private var timingValidationError: Bool {
        guard useCustomTiming else { return false }
        let startBad = !startTimeText.trimmingCharacters(in: .whitespaces).isEmpty && Self.parseTimeSeconds(startTimeText) == nil
        let stopBad = !stopTimeText.trimmingCharacters(in: .whitespaces).isEmpty && Self.parseTimeSeconds(stopTimeText) == nil
        return startBad || stopBad
    }

    private var canOpen: Bool {
        if timingValidationError { return false }
        switch selectedTab {
        case .file:
            return !selectedFiles.isEmpty
        case .network:
            return validatedNetworkURL != nil
        #if os(macOS)
        case .disc:
            return customDiscFolderURL != nil || activeDisc != nil
        case .capture:
            switch captureMode {
            case .inputDevices:
                return (captureVideoEnabled && selectedVideoDeviceID != nil) ||
                    (captureAudioEnabled && selectedAudioDeviceID != nil)
            case .screen:
                return true
            }
        #endif
        }
    }

    private var previewMRL: String? {
        switch selectedTab {
        case .file:
            guard let first = selectedFiles.first else { return nil }
            if treatAsPipe {
                return first.absoluteString.replacingOccurrences(of: "file://", with: "stream://")
            }
            return first.absoluteString
        case .network:
            return validatedNetworkURL?.absoluteString
        #if os(macOS)
        case .disc:
            return effectiveDiscURL?.absoluteString
        case .capture:
            return effectiveCaptureURL?.absoluteString
        #endif
        }
    }

    #if os(macOS)
    private var activeDisc: OpenDiscSource? {
        let discs = openMediaStore?.discs ?? []
        return discs.first { $0.id == selectedDiscID } ?? discs.first
    }

    private var videoCaptureDevices: [OpenCaptureDevice] {
        (openMediaStore?.captureDevices ?? []).filter { $0.kind == .video }
    }

    private var audioCaptureDevices: [OpenCaptureDevice] {
        (openMediaStore?.captureDevices ?? []).filter { $0.kind == .audio }
    }

    private var screenCaptureDevices: [OpenCaptureDevice] {
        (openMediaStore?.captureDevices ?? []).filter { $0.kind == .screen }
    }

    private var effectiveDiscURL: URL? {
        if let customDiscFolderURL { return customDiscFolderURL }
        guard let activeDisc else { return nil }
        if activeDisc.kind == .dvd && disableDVDMenus {
            let path = activeDisc.url.path
            return URL(string: "dvdread://\(path)#\(discTitle):\(discChapter)-") ?? activeDisc.url
        }
        return activeDisc.url
    }

    private var effectiveCaptureURL: URL? {
        switch captureMode {
        case .inputDevices:
            if captureVideoEnabled,
               let dev = videoCaptureDevices.first(where: { $0.id == selectedVideoDeviceID }) {
                return dev.url
            }
            if captureAudioEnabled,
               let dev = audioCaptureDevices.first(where: { $0.id == selectedAudioDeviceID }) {
                return dev.url
            }
            return nil
        case .screen:
            return screenCaptureDevices.first(where: { $0.id == selectedScreenID })?.url
                ?? URL(string: "screen://")
        }
    }
    #endif

    private func openSelectedMedia() {
        let itemsToPlay: [MediaItem]
        switch selectedTab {
        case .file:
            itemsToPlay = selectedFiles.map { url in
                MediaItem(id: url.absoluteString,
                          title: url.lastPathComponent,
                          subtitle: url.deletingLastPathComponent().lastPathComponent,
                          url: url,
                          kind: inferredKind(for: url))
            }
        case .network:
            guard let url = validatedNetworkURL else { return }
            rememberNetworkURL(url.absoluteString)
            itemsToPlay = [
                MediaItem(id: url.absoluteString,
                          title: url.host ?? url.absoluteString,
                          subtitle: url.scheme?.uppercased(),
                          url: url,
                          kind: .stream),
            ]
        #if os(macOS)
        case .disc:
            guard let discURL = effectiveDiscURL else { return }
            let title = customDiscFolderURL?.lastPathComponent ?? activeDisc?.title ?? "Disc"
            itemsToPlay = [
                MediaItem(id: discURL.absoluteString,
                          title: title,
                          url: discURL,
                          kind: .disc),
            ]
        case .capture:
            guard let captureURL = effectiveCaptureURL else { return }
            let title = captureMode == .screen ? "Screen Capture" : "Capture Device"
            itemsToPlay = [
                MediaItem(id: captureURL.absoluteString,
                          title: title,
                          url: captureURL,
                          kind: .stream),
            ]
        #endif
        }

        guard !itemsToPlay.isEmpty else { return }

        let options = OpenMediaOptions(
            startTimeSeconds: useCustomTiming ? Self.parseTimeSeconds(startTimeText) : nil,
            stopTimeSeconds: useCustomTiming ? Self.parseTimeSeconds(stopTimeText) : nil,
            synchronousMediaURL: useSynchronousMedia ? synchronousMediaURL : nil,
            treatAsPipe: treatAsPipe,
            subtitleURL: useSubtitleFile ? subtitleURL : nil,
            subtitleOverrideTiming: subtitleOverrideTiming,
            subtitleDelaySeconds: subtitleDelaySeconds,
            subtitleFPS: subtitleOverrideTiming ? subtitleFPS : nil,
            subtitleEncoding: subtitleEncoding,
            subtitleAlignment: subtitleAlignment
        )

        app.play(itemsToPlay)
        if useSubtitleFile, let subtitleURL {
            app.player.addSubtitleFile(subtitleURL)
        }
        openMediaStore?.prepareOptions(options, for: itemsToPlay)
        dismiss()
    }

    private func inferredKind(for url: URL) -> MediaKind {
        let ext = url.pathExtension.lowercased()
        let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "flac", "wav", "aac", "alac", "ogg", "oga", "opus", "aif", "aiff", "wma", "ape", "dsf", "mka"]
        return audioExtensions.contains(ext) ? .audio : .video
    }

    // MARK: - Recent URLs Persistence

    private var recentNetworkURLs: [String] {
        guard let data = recentNetworkURLsData.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveRecentNetworkURLs(_ urls: [String]) {
        guard let data = try? JSONEncoder().encode(urls),
              let json = String(data: data, encoding: .utf8) else { return }
        recentNetworkURLsData = json
    }

    private func rememberNetworkURL(_ urlString: String) {
        var updated = recentNetworkURLs.filter { $0 != urlString }
        updated.insert(urlString, at: 0)
        if updated.count > 10 {
            updated = Array(updated.prefix(10))
        }
        saveRecentNetworkURLs(updated)
    }

    private func removeRecentNetworkURL(_ urlString: String) {
        saveRecentNetworkURLs(recentNetworkURLs.filter { $0 != urlString })
    }

    // MARK: - Parsing Helpers

    static func validateNetworkURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), !scheme.isEmpty else {
            return nil
        }

        switch scheme {
        case "udp", "rtp":
            return trimmed.count > scheme.count + 3 ? url : nil
        case "magnet":
            return trimmed.lowercased().hasPrefix("magnet:?") ? url : nil
        case "file":
            return url.path.isEmpty ? nil : url
        default:
            guard let host = url.host, !host.isEmpty else { return nil }
            return url
        }
    }

    static func parseTimeSeconds(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0 else { return nil }
            total = total * 60.0 + value
        }
        return total
    }
}

// MARK: - UDP / RTP Sheet (replaces netUDPPanel)

private struct MacLCOpenUDPSheet: View {
    enum StreamProtocol: String, CaseIterable, Identifiable {
        case udp = "UDP", rtp = "RTP"
        var id: String { rawValue }
    }
    enum Mode: String, CaseIterable, Identifiable {
        case unicast = "Unicast", multicast = "Multicast"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var streamProtocol: StreamProtocol = .udp
    @State private var mode: Mode = .unicast
    @State private var unicastPort = 1234
    @State private var multicastAddress = ""
    @State private var multicastPort = 1234

    var onApply: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Stream Settings") {
                    Picker("Protocol", selection: $streamProtocol) {
                        ForEach(StreamProtocol.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .unicast {
                    Section("Unicast") {
                        Stepper("Port: \(unicastPort)", value: $unicastPort, in: 0...65535)
                    }
                } else {
                    Section("Multicast") {
                        TextField("IP Address", text: $multicastAddress, prompt: Text("239.255.1.1"))
                        Stepper("Port: \(multicastPort)", value: $multicastPort, in: 0...65535)
                    }
                }

                Section {
                    Text("In unicast mode, your device's local address is used automatically. For multicast, enter the group IP address given by the stream provider.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Open RTP/UDP Stream")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Stream") {
                        onApply(builtMRL)
                        dismiss()
                    }
                    .maclcGlassButton(prominent: true)
                    .disabled(mode == .multicast && multicastAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }

    private var builtMRL: String {
        let prefix = streamProtocol == .udp ? "udp://" : "rtp://"
        switch mode {
        case .unicast:
            return unicastPort > 0 ? "\(prefix)@:\(unicastPort)" : prefix
        case .multicast:
            let address = multicastAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            return multicastPort > 0 ? "\(prefix)@\(address):\(multicastPort)" : "\(prefix)@\(address)"
        }
    }
}

// MARK: - Subtitle Settings Sheet (replaces fileSubSheet)

private struct MacLCOpenSubtitleSheet: View {
    private static let encodings = ["UTF-8", "ISO-8859-1", "Windows-1252", "Shift_JIS", "GB18030"]
    private static let alignments = ["Center", "Left", "Right"]

    @Environment(\.dismiss) private var dismiss
    @Binding var subtitleURL: URL?
    @Binding var overrideTiming: Bool
    @Binding var delaySeconds: Double
    @Binding var fps: Double
    @Binding var encoding: String
    @Binding var alignment: Int
    var onChooseFile: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Subtitle File") {
                    HStack {
                        Text(subtitleURL?.lastPathComponent ?? String(localized: "No file selected"))
                            .foregroundStyle(subtitleURL == nil ? .secondary : .primary)
                            .lineLimit(1)
                        Spacer()
                        Button("Browse…", action: onChooseFile)
                    }
                    Toggle("Override parameters", isOn: $overrideTiming)
                    if overrideTiming {
                        Stepper(value: $delaySeconds, in: -60...60, step: 0.1) {
                            Text("Delay: \(delaySeconds, format: .number.precision(.fractionLength(1))) s")
                        }
                        Stepper(value: $fps, in: 1...120, step: 0.5) {
                            Text("FPS: \(fps, format: .number.precision(.fractionLength(2))) fps")
                        }
                    }
                }

                Section("Font Properties") {
                    Picker("Subtitle encoding", selection: $encoding) {
                        ForEach(Self.encodings, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Subtitle alignment", selection: $alignment) {
                        ForEach(Array(Self.alignments.enumerated()), id: \.offset) { index, title in
                            Text(title).tag(index)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Subtitle Options")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .maclcGlassButton(prominent: true)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }
}

#Preview("Open Media") {
    let app = MacLCDemoBackend.makeApp()
    let openStore = OpenMediaStore(backend: MacLCDemoBackend())
    MacLCOpenMediaView(initialTab: .file)
        .maclcEnvironment(app)
        .environment(openStore)
}
