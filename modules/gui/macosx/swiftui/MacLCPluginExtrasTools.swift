/*****************************************************************************
 * MacLCPluginExtrasTools.swift: the plugin's secondary-screen backends, tools half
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

/* Open options, effects, messages, convert, errors and HDR telemetry of
 * MacLCPluginExtrasBackend (see MacLCPluginExtrasLibrary.swift). The
 * protocol methods forward to MacLCPluginExtrasTools, which owns the
 * MacLCExtrasToolsBridge and holds the state. */

import Foundation

private struct StoredConvertProfile: Codable {
    var id: String
    var name: String
    var container: String
    var includeVideo: Bool
    var keepOriginalVideo: Bool
    var videoCodec: String
    var videoBitrateKbps: Int
    var videoFramerate: Double
    var videoWidth: Int
    var videoHeight: Int
    var includeAudio: Bool
    var keepOriginalAudio: Bool
    var audioCodec: String
    var audioBitrateKbps: Int
    var audioChannels: Int
    var audioSampleRate: Int
    var includeSubtitles: Bool
    var overlaySubtitles: Bool
    var subtitleCodec: String

    init(from profile: ConvertProfile) {
        id = profile.id
        name = profile.name
        container = profile.container.rawValue
        includeVideo = profile.includeVideo
        keepOriginalVideo = profile.keepOriginalVideo
        videoCodec = profile.videoCodec
        videoBitrateKbps = profile.videoBitrateKbps
        videoFramerate = profile.videoFramerate
        videoWidth = profile.videoWidth
        videoHeight = profile.videoHeight
        includeAudio = profile.includeAudio
        keepOriginalAudio = profile.keepOriginalAudio
        audioCodec = profile.audioCodec
        audioBitrateKbps = profile.audioBitrateKbps
        audioChannels = profile.audioChannels
        audioSampleRate = profile.audioSampleRate
        includeSubtitles = profile.includeSubtitles
        overlaySubtitles = profile.overlaySubtitles
        subtitleCodec = profile.subtitleCodec
    }

    func toConvertProfile() -> ConvertProfile {
        ConvertProfile(
            id: id,
            name: name,
            container: ConvertContainer(rawValue: container) ?? .mp4,
            includeVideo: includeVideo,
            keepOriginalVideo: keepOriginalVideo,
            videoCodec: videoCodec,
            videoBitrateKbps: videoBitrateKbps,
            videoFramerate: videoFramerate,
            videoWidth: videoWidth,
            videoHeight: videoHeight,
            includeAudio: includeAudio,
            keepOriginalAudio: keepOriginalAudio,
            audioCodec: audioCodec,
            audioBitrateKbps: audioBitrateKbps,
            audioChannels: audioChannels,
            audioSampleRate: audioSampleRate,
            includeSubtitles: includeSubtitles,
            overlaySubtitles: overlaySubtitles,
            subtitleCodec: subtitleCodec,
            isBuiltIn: false
        )
    }
}

final class MacLCPluginExtrasTools {
    private static let customProfilesDefaultsKey = "MacLCConvertCustomProfiles"

    private let bridge = MacLCExtrasToolsBridge()

    private weak var openMediaStore: OpenMediaStore?
    private weak var effectsStore: EffectsStore?
    private weak var messagesStore: MessagesStore?
    private weak var convertStore: ConvertStore?
    private weak var errorsStore: ErrorsStore?
    private weak var hdrTelemetryStore: HDRTelemetryStore?

    /// Fallback cache for effect options written while no audio/video output is running.
    var options: [String: SettingValue] = [:]
    private var customProfiles: [ConvertProfile] = []

    init() {
        customProfiles = Self.loadCustomProfiles()
        wireCallbacks()
    }

    private func wireCallbacks() {
        bridge.devicesDidChange = { [weak self] bridgeDiscs, bridgeDevices in
            guard let self, let store = self.openMediaStore else { return }
            let discs = bridgeDiscs.map(Self.discSource(from:))
            let captureDevices = bridgeDevices.map(Self.captureDevice(from:))
            if store.discs != discs { store.discs = discs }
            if store.captureDevices != captureDevices { store.captureDevices = captureDevices }
        }

        bridge.effectsDidChange = { [weak self] in
            self?.effectsStore?.reload()
        }

        bridge.didReceiveLogEntries = { [weak self] batch in
            guard let store = self?.messagesStore, !batch.isEmpty else { return }
            store.entries.append(contentsOf: batch.map(Self.logEntry(from:)))
        }

        bridge.didReceiveError = { [weak self] title, message, isWarning in
            guard let store = self?.errorsStore else { return }
            let entry = ErrorEntry(
                title: title.isEmpty ? "Playback error" : title,
                message: message,
                severity: isWarning ? .warning : .error
            )
            store.entries.append(entry)
            if store.entries.count > 1_000 {
                store.entries.removeFirst(store.entries.count - 1_000)
            }
        }

        bridge.conversionProgress = { [weak self] progress, status in
            self?.convertStore?.state = .running(progress: progress, status: status)
        }

        bridge.conversionCompleted = { [weak self] outputURL in
            self?.convertStore?.state = .completed(outputURL)
        }

        bridge.conversionFailed = { [weak self] message in
            self?.convertStore?.state = .failed(message)
        }

        bridge.conversionCancelled = { [weak self] in
            self?.convertStore?.state = .cancelled
        }

        bridge.hdrTelemetryDidChange = { [weak self] telemetry in
            guard let store = self?.hdrTelemetryStore else { return }
            let snapshot = Self.hdrSnapshot(from: telemetry)
            if store.snapshot != snapshot {
                store.snapshot = snapshot
            }
        }
    }

    // MARK: - Open Media

    func attach(_ store: OpenMediaStore) {
        openMediaStore = store
        refreshDevices()
    }

    func refreshDevices() {
        bridge.refreshDevices()
    }

    func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) {
        let hasStart = (options.startTimeSeconds ?? 0) > 0
        let hasStop = (options.stopTimeSeconds ?? 0) > 0
        let hasSlave = options.synchronousMediaURL != nil
        let hasSubtitle = options.subtitleURL != nil
        let hasCustomTiming = options.subtitleOverrideTiming
        let needsPrepare = hasStart || hasStop || hasSlave || options.treatAsPipe || hasSubtitle || hasCustomTiming
        guard needsPrepare else { return }

        let playable = items.compactMap { item -> (URL, String)? in
            guard let url = item.url else { return nil }
            return (url, item.title)
        }
        guard !playable.isEmpty else { return }

        var playbackOptions: [String] = []
        if let start = options.startTimeSeconds, start > 0 {
            playbackOptions.append(String(format: "start-time=%.3f", start))
        }
        if let stop = options.stopTimeSeconds, stop > 0 {
            playbackOptions.append(String(format: "stop-time=%.3f", stop))
        }
        if let slaveURL = options.synchronousMediaURL {
            playbackOptions.append("input-slave=\(slaveURL.absoluteString)")
        }
        if let subtitleURL = options.subtitleURL {
            playbackOptions.append("sub-file=\(subtitleURL.path(percentEncoded: false))")
            if !options.subtitleEncoding.isEmpty {
                playbackOptions.append("subsdec-encoding=\(options.subtitleEncoding)")
            }
            playbackOptions.append("subsdec-align=\(options.subtitleAlignment)")
        }
        if options.subtitleOverrideTiming {
            playbackOptions.append(String(format: "sub-delay=%.3f", options.subtitleDelaySeconds * 10.0))
            if let fps = options.subtitleFPS, fps > 0 {
                playbackOptions.append(String(format: "sub-fps=%.3f", fps))
            }
        }

        bridge.prepareOpenMedia(
            for: playable.map(\.0),
            titles: playable.map(\.1),
            options: playbackOptions,
            treatAsPipe: options.treatAsPipe,
            overrideSubTiming: options.subtitleOverrideTiming,
            subDelay: options.subtitleDelaySeconds,
            subFPS: options.subtitleFPS ?? 0
        )
    }

    // MARK: - Effects

    func attach(_ store: EffectsStore) {
        effectsStore = store
        store.reload()
    }

    func option(_ name: String) -> SettingValue? {
        if let bridged = bridge.effectOption(forName: name) {
            return Self.settingValue(from: bridged)
        }
        return options[name]
    }

    func setOption(_ value: SettingValue, for name: String) {
        options[name] = value
        switch value {
        case .bool(let flag):
            bridge.setEffectBool(flag, forName: name)
        case .int(let number):
            bridge.setEffectInt(Int64(number), forName: name)
        case .double(let number):
            bridge.setEffectDouble(number, forName: name)
        case .string(let text):
            bridge.setEffectString(text, forName: name)
        }
    }

    // MARK: - Messages

    func attach(_ store: MessagesStore) {
        messagesStore = store
    }

    func startLogging() {
        bridge.startLogging()
    }

    func stopLogging() {
        bridge.stopLogging()
    }

    func refreshMessages() {
        bridge.refreshMessages()
    }

    func clearMessages() {
        bridge.clearMessages()
        messagesStore?.entries.removeAll()
    }

    // MARK: - Convert & Save

    func attach(_ store: ConvertStore) {
        convertStore = store
        syncConvertProfiles()
    }

    func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination) {
        let options = Self.soutOptions(for: profile, destination: destination)
        let outputURL: URL? = switch destination {
        case .file(let url): url
        case .stream: nil
        }
        bridge.startConversion(
            withSourceURL: source,
            options: options,
            outputURL: outputURL,
            profileName: profile.name
        )
    }

    func cancelConversion() {
        bridge.cancelConversion()
    }

    func saveCustomProfile(_ profile: ConvertProfile) {
        var saved = profile
        saved.isBuiltIn = false
        if let idx = customProfiles.firstIndex(where: { $0.id == saved.id }) {
            customProfiles[idx] = saved
        } else {
            customProfiles.append(saved)
        }
        Self.persistCustomProfiles(customProfiles)
        syncConvertProfiles()
    }

    func deleteProfile(id: ConvertProfile.ID) {
        customProfiles.removeAll { $0.id == id }
        Self.persistCustomProfiles(customProfiles)
        syncConvertProfiles()
    }

    private func syncConvertProfiles() {
        convertStore?.profiles = Self.builtInConvertProfiles + customProfiles
    }

    // MARK: - Errors

    func attach(_ store: ErrorsStore) {
        errorsStore = store
        bridge.startObservingErrors()
    }

    func clearErrors() {
        errorsStore?.entries.removeAll()
    }

    func dismissError(id: ErrorEntry.ID) {
        errorsStore?.entries.removeAll { $0.id == id }
    }

    // MARK: - HDR Telemetry

    func attach(_ store: HDRTelemetryStore) {
        hdrTelemetryStore = store
        store.snapshot = Self.hdrSnapshot(from: bridge.currentHDRTelemetry())
    }

    func refreshTelemetry() {
        bridge.refreshHDRTelemetry()
    }

    // MARK: - Mapping Helpers

    private static func discSource(from bridgeDisc: MacLCBridgeDiscSource) -> OpenDiscSource {
        let kind: OpenDiscSource.Kind = switch bridgeDisc.kind {
        case .DVD: .dvd
        case .audioCD: .audioCD
        case .VCD: .vcd
        case .bluray: .bluray
        @unknown default: .dvd
        }
        return OpenDiscSource(
            id: bridgeDisc.identifier,
            title: bridgeDisc.title,
            kind: kind,
            url: bridgeDisc.url,
            trackCount: bridgeDisc.trackCount >= 0 ? bridgeDisc.trackCount : nil
        )
    }

    private static func captureDevice(from bridgeDevice: MacLCBridgeCaptureDevice) -> OpenCaptureDevice {
        let kind: OpenCaptureDevice.Kind = switch bridgeDevice.kind {
        case .video: .video
        case .audio: .audio
        case .screen: .screen
        @unknown default: .video
        }
        return OpenCaptureDevice(
            id: bridgeDevice.identifier,
            name: bridgeDevice.name,
            kind: kind,
            url: bridgeDevice.url
        )
    }

    private static func settingValue(from value: MacLCBridgeEffectValue) -> SettingValue {
        switch value.kind {
        case .bool: .bool(value.boolValue)
        case .int: .int(Int(value.intValue))
        case .double: .double(value.doubleValue)
        case .string: .string(value.stringValue)
        @unknown default: .string(value.stringValue)
        }
    }

    private static func logEntry(from entry: MacLCBridgeLogEntry) -> LogEntry {
        let level: LogVerbosity = switch entry.level {
        case .error: .error
        case .warning: .warning
        case .info: .info
        case .debug: .debug
        @unknown default: .debug
        }
        return LogEntry(
            timestamp: entry.timestamp,
            level: level,
            component: entry.component,
            message: entry.message,
            function: entry.functionName,
            location: entry.location
        )
    }

    private static func hdrSnapshot(from telemetry: MacLCBridgeHDRTelemetry) -> HDRTelemetrySnapshot {
        HDRTelemetrySnapshot(
            displayName: telemetry.displayName,
            supportsHDR: telemetry.supportsHDR,
            currentHeadroom: telemetry.currentHeadroom,
            maxHeadroom: telemetry.maxHeadroom,
            activeEngine: telemetry.activeEngine,
            playbackStatus: telemetry.playbackStatus
        )
    }

    // MARK: - Convert Profiles & Sout Chain

    private static let builtInConvertProfiles: [ConvertProfile] = [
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

    private static func loadCustomProfiles() -> [ConvertProfile] {
        guard let data = UserDefaults.standard.data(forKey: customProfilesDefaultsKey),
              let stored = try? JSONDecoder().decode([StoredConvertProfile].self, from: data) else {
            return []
        }
        return stored.map { $0.toConvertProfile() }
    }

    private static func persistCustomProfiles(_ profiles: [ConvertProfile]) {
        let stored = profiles.map(StoredConvertProfile.init(from:))
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: customProfilesDefaultsKey)
        }
    }

    private static func muxName(for container: ConvertContainer) -> String {
        switch container {
        case .mp4: "mp4"
        case .mkv: "mkv"
        case .webm: "webm"
        case .ts: "ts"
        case .ogg: "ogg"
        case .avi: "avi"
        case .wav: "wav"
        case .flac, .raw: "raw"
        }
    }

    private static func videoFourCC(for codec: String) -> String {
        switch codec {
        case "H.264": "h264"
        case "H.265": "h265"
        case "AV1": "av01"
        case "VP9": "VP90"
        case "VP8": "VP80"
        case "MPEG-4": "mp4v"
        case "MPEG-2": "mp2v"
        case "Theora": "theo"
        default: "h264"
        }
    }

    private static func audioFourCC(for codec: String) -> String {
        switch codec {
        case "AAC": "mp4a"
        case "MP3": "mp3"
        case "Opus": "opus"
        case "FLAC": "flac"
        case "Vorbis": "vorb"
        case "AC-3": "a52"
        case "WAV": "s16l"
        default: "mp4a"
        }
    }

    private static func subtitleFourCC(for codec: String) -> String {
        switch codec {
        case "T.140": "t140"
        default: "dvbs"
        }
    }

    private static func escapeSoutString(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func soutOptions(for profile: ConvertProfile, destination: ConvertDestination) -> [String] {
        var transcodeParts: [String] = []

        if profile.includeVideo {
            if !profile.keepOriginalVideo {
                transcodeParts.append("vcodec=\(videoFourCC(for: profile.videoCodec))")
                if profile.videoBitrateKbps > 0 {
                    transcodeParts.append("vb=\(profile.videoBitrateKbps)")
                }
                if profile.videoFramerate > 0 {
                    transcodeParts.append(String(format: "fps=%.3f", profile.videoFramerate))
                }
                if profile.videoWidth > 0 {
                    transcodeParts.append("width=\(profile.videoWidth)")
                }
                if profile.videoHeight > 0 {
                    transcodeParts.append("height=\(profile.videoHeight)")
                }
            }
        } else {
            transcodeParts.append("vcodec=none")
        }

        if profile.includeAudio {
            if !profile.keepOriginalAudio {
                transcodeParts.append("acodec=\(audioFourCC(for: profile.audioCodec))")
                if profile.audioBitrateKbps > 0 {
                    transcodeParts.append("ab=\(profile.audioBitrateKbps)")
                }
                if profile.audioChannels > 0 {
                    transcodeParts.append("channels=\(profile.audioChannels)")
                }
                if profile.audioSampleRate > 0 {
                    transcodeParts.append("samplerate=\(profile.audioSampleRate)")
                }
            }
        } else {
            transcodeParts.append("acodec=none")
        }

        if profile.includeSubtitles {
            transcodeParts.append("scodec=\(subtitleFourCC(for: profile.subtitleCodec))")
            if profile.overlaySubtitles {
                transcodeParts.append("soverlay")
            }
        } else {
            transcodeParts.append("scodec=none")
        }

        let mux = muxName(for: profile.container)
        var sout = ":sout=#"
        if !transcodeParts.isEmpty {
            sout += "transcode{\(transcodeParts.joined(separator: ","))}:"
        }

        var extraOptions: [String] = []
        switch destination {
        case .file(let url):
            let dst = escapeSoutString(url.path(percentEncoded: false))
            sout += "standard{mux=\(mux),access=file{no-overwrite},dst=\"\(dst)\"}"

        case .stream(let protocolName, let address, let port, let ttl, let sapChannel):
            let escapedAddr = escapeSoutString(address)
            let dst = "\"\(escapedAddr):\(port)\""
            switch protocolName.uppercased() {
            case "RTP":
                sout += "rtp{mux=ts,dst=\(escapedAddr),port=\(port)"
            case "UDP":
                sout += "standard{mux=ts,dst=\(dst),access=udp"
            case "MMSH":
                sout += "standard{mux=asfh,dst=\(dst),access=mmsh"
            default:
                sout += "standard{mux=\(mux),dst=\(dst),access=http"
            }
            if let sap = sapChannel, !sap.isEmpty {
                sout += ",sap,name=\"\(escapeSoutString(sap))\""
            }
            sout += "}"
            extraOptions.append("ttl=\(ttl)")
        }

        return [sout] + extraOptions
    }
}

extension MacLCPluginExtrasBackend {
    func attach(_ store: OpenMediaStore) { tools.attach(store) }
    func refreshDevices() { tools.refreshDevices() }
    func prepareOptions(_ options: OpenMediaOptions, for items: [MediaItem]) { tools.prepareOptions(options, for: items) }

    func attach(_ store: EffectsStore) { tools.attach(store) }
    func option(_ name: String) -> SettingValue? { tools.option(name) }
    func setOption(_ value: SettingValue, for name: String) { tools.setOption(value, for: name) }

    func attach(_ store: MessagesStore) { tools.attach(store) }
    func startLogging() { tools.startLogging() }
    func stopLogging() { tools.stopLogging() }
    func refreshMessages() { tools.refreshMessages() }
    func clearMessages() { tools.clearMessages() }

    func attach(_ store: ConvertStore) { tools.attach(store) }
    func startConversion(source: URL, profile: ConvertProfile, destination: ConvertDestination) {
        tools.startConversion(source: source, profile: profile, destination: destination)
    }
    func cancelConversion() { tools.cancelConversion() }
    func saveCustomProfile(_ profile: ConvertProfile) { tools.saveCustomProfile(profile) }
    func deleteProfile(id: ConvertProfile.ID) { tools.deleteProfile(id: id) }

    func attach(_ store: ErrorsStore) { tools.attach(store) }
    func clearErrors() { tools.clearErrors() }
    func dismissError(id: ErrorEntry.ID) { tools.dismissError(id: id) }

    func attach(_ store: HDRTelemetryStore) { tools.attach(store) }
    func refreshTelemetry() { tools.refreshTelemetry() }
}
