/*****************************************************************************
 * MacLCEffectsView.swift: audio and video effects, synchronisation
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

/* Replaces VLCAudioEffectsWindowController (AudioEffects.xib),
 * VLCVideoEffectsWindowController (VideoEffects.xib),
 * VLCTrackSynchronizationWindowController (SyncTracks.xib), and
 * MacLCSoundPanelViewController. Hosts the EffectsBackend / EffectsStore
 * option-name-keyed API for filters and options PlayerStore lacks. */

import Foundation
import Observation
import SwiftUI

// MARK: - Effects backend and store

/// Option-name-keyed backend for audio/video effects, filters, sound modes
/// and subtitle timing options that PlayerStore does not expose directly.
public protocol EffectsBackend: AnyObject {
    func attach(_ store: EffectsStore)
    func option(_ name: String) -> SettingValue?
    func setOption(_ value: SettingValue, for name: String)
}

@Observable
public final class EffectsStore {
    /// Bumped on every write or backend notification so option readers redraw.
    private var revision = 0

    @ObservationIgnored public let backend: any EffectsBackend
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isRestoring = false

    private static let customEQKey = "MacLCCustomEQPresets"
    private static let audioProfilesKey = "MacLCAudioEffectProfiles"
    private static let selectedAudioProfileKey = "MacLCSelectedAudioProfileID"
    private static let videoProfilesKey = "MacLCVideoEffectProfiles"
    private static let selectedVideoProfileKey = "MacLCSelectedVideoProfileID"

    /// Saved custom equalizer curves keyed by display name.
    public var customEqualizerPresets: [EqualizerPreset] = [] {
        didSet { persist(customEqualizerPresets, forKey: Self.customEQKey) }
    }

    /// Saved Audio Effects profiles (snapshot of option values).
    public var audioProfiles: [EffectProfile] = [] {
        didSet { persist(audioProfiles, forKey: Self.audioProfilesKey) }
    }
    public var selectedAudioProfileID: String = EffectProfile.defaultID {
        didSet { if !isRestoring { defaults.set(selectedAudioProfileID, forKey: Self.selectedAudioProfileKey) } }
    }

    /// Saved Video Effects profiles (snapshot of option values).
    public var videoProfiles: [EffectProfile] = [] {
        didSet { persist(videoProfiles, forKey: Self.videoProfilesKey) }
    }
    public var selectedVideoProfileID: String = EffectProfile.defaultID {
        didSet { if !isRestoring { defaults.set(selectedVideoProfileID, forKey: Self.selectedVideoProfileKey) } }
    }

    public init(backend: any EffectsBackend, defaults: UserDefaults = .standard) {
        self.backend = backend
        self.defaults = defaults
        isRestoring = true
        if let presets: [EqualizerPreset] = Self.load(forKey: Self.customEQKey, from: defaults) {
            self.customEqualizerPresets = presets
        }
        if let profiles: [EffectProfile] = Self.load(forKey: Self.audioProfilesKey, from: defaults) {
            self.audioProfiles = profiles
        }
        if let savedAudioID = defaults.string(forKey: Self.selectedAudioProfileKey), !savedAudioID.isEmpty {
            self.selectedAudioProfileID = savedAudioID
        }
        if let profiles: [EffectProfile] = Self.load(forKey: Self.videoProfilesKey, from: defaults) {
            self.videoProfiles = profiles
        }
        if let savedVideoID = defaults.string(forKey: Self.selectedVideoProfileKey), !savedVideoID.isEmpty {
            self.selectedVideoProfileID = savedVideoID
        }
        isRestoring = false
        backend.attach(self)
    }

    private func persist<T: Encodable>(_ value: T, forKey key: String) {
        guard !isRestoring, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(forKey key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    public func option(_ name: String) -> SettingValue? {
        _ = revision
        return backend.option(name)
    }

    public func setOption(_ value: SettingValue, for name: String) {
        backend.setOption(value, for: name)
        revision += 1
    }

    /// Called by backends when external state changes outside setOption.
    public func reload() {
        revision += 1
    }

    // MARK: Typed helpers

    public func bool(_ name: String, default fallback: Bool = false) -> Bool {
        if case .bool(let v) = option(name) { return v }
        return fallback
    }

    public func int(_ name: String, default fallback: Int = 0) -> Int {
        switch option(name) {
        case .int(let v): return v
        case .double(let v): return Int(v)
        default: return fallback
        }
    }

    public func double(_ name: String, default fallback: Double = 0) -> Double {
        switch option(name) {
        case .double(let v): return v
        case .int(let v): return Double(v)
        default: return fallback
        }
    }

    public func string(_ name: String, default fallback: String = "") -> String {
        if case .string(let v) = option(name) { return v }
        return fallback
    }

    public func bindingBool(_ name: String, default fallback: Bool = false) -> Binding<Bool> {
        Binding(
            get: { self.bool(name, default: fallback) },
            set: { self.setOption(.bool($0), for: name) }
        )
    }

    public func bindingInt(_ name: String, default fallback: Int = 0, in range: ClosedRange<Int>? = nil) -> Binding<Int> {
        Binding(
            get: {
                let raw = self.int(name, default: fallback)
                return range.map { min(max(raw, $0.lowerBound), $0.upperBound) } ?? raw
            },
            set: { newValue in
                let clamped = range.map { min(max(newValue, $0.lowerBound), $0.upperBound) } ?? newValue
                self.setOption(.int(clamped), for: name)
            }
        )
    }

    public func bindingDouble(_ name: String, default fallback: Double = 0, in range: ClosedRange<Double>? = nil) -> Binding<Double> {
        Binding(
            get: {
                let raw = self.double(name, default: fallback)
                return range.map { min(max(raw, $0.lowerBound), $0.upperBound) } ?? raw
            },
            set: { newValue in
                let clamped = range.map { min(max(newValue, $0.lowerBound), $0.upperBound) } ?? newValue
                self.setOption(.double(clamped), for: name)
            }
        )
    }

    public func bindingString(_ name: String, default fallback: String = "") -> Binding<String> {
        Binding(
            get: { self.string(name, default: fallback) },
            set: { self.setOption(.string($0), for: name) }
        )
    }

    // MARK: Reset helpers

    public func resetCompressor() {
        for (key, value) in EffectsDefaults.compressor {
            setOption(value, for: key)
        }
    }

    public func resetSpatializer() {
        for (key, value) in EffectsDefaults.spatializer {
            setOption(value, for: key)
        }
    }

    public func resetAdvancedAudio() {
        for (key, value) in EffectsDefaults.advancedAudio {
            setOption(value, for: key)
        }
    }

    public func resetCrop() {
        for key in ["crop-top", "crop-bottom", "crop-left", "crop-right"] {
            setOption(.int(0), for: key)
        }
    }
}

// MARK: - Presets, profiles & defaults

public struct SoundModePreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let description: String
    public let baseBands: [Double]
    public let defaultIntensity: Double
    public let baseDialogueAmount: Double
    public let hasCompressor: Bool
    public let compressorRMSPeak: Double
    public let compressorAttack: Double
    public let compressorRelease: Double
    public let compressorThreshold: Double
    public let compressorRatio: Double
    public let compressorKnee: Double
    public let compressorMakeupGain: Double

    public func scaledBands(intensity: Double) -> [Double] {
        let s = id == "custom" ? 1.0 : min(max(intensity, 0), 1)
        return (0..<10).map { i in
            let raw = (i < baseBands.count ? baseBands[i] : 0) * s
            return abs(raw) < 1e-5 ? 0 : raw
        }
    }

    public func scaledDialogueAmount(intensity: Double) -> Double {
        baseDialogueAmount * min(max(intensity, 0), 1)
    }

    public func scaledCompressorRatio(intensity: Double) -> Double {
        guard hasCompressor else { return 1.0 }
        let s = min(max(intensity, 0), 1)
        return 1.0 + (compressorRatio - 1.0) * s
    }

    public func scaledCompressorMakeup(intensity: Double) -> Double {
        guard hasCompressor else { return 0.0 }
        let s = min(max(intensity, 0), 1)
        return compressorMakeupGain * s
    }

    public static func calculatePreamp(for bands: [Double]) -> Double {
        let peak = max(0, bands.prefix(10).max() ?? 0)
        var adjacentBoost = false
        for i in 0..<max(0, min(9, bands.count - 1)) {
            if bands[i] > 0 && bands[i + 1] > 0 {
                adjacentBoost = true
                break
            }
        }
        return min(max(12.0 - peak - (adjacentBoost ? 1.0 : 0.0), -20.0), 20.0)
    }

    /// Ported verbatim from MacLCSoundPresets.m.
    public static let all: [SoundModePreset] = [
        SoundModePreset(
            id: "voice", title: "Voice Boost", symbolName: "person.wave.2.fill",
            description: "Makes dialogue louder and clearer without raising music and effects.",
            baseBands: [-6, -4, -1, -1, 0, 1, 2, 1.5, -1, -3],
            defaultIntensity: 0.7, baseDialogueAmount: 1.0,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "night", title: "Night", symbolName: "moon.fill",
            description: "Evens out loud and quiet moments so you can keep the volume low.",
            baseBands: [-8, -5, -1, -1, 0, 1, 2, 1.5, -1, -4],
            defaultIntensity: 0.7, baseDialogueAmount: 0.8,
            hasCompressor: true, compressorRMSPeak: 0.2, compressorAttack: 15, compressorRelease: 150,
            compressorThreshold: -24, compressorRatio: 6, compressorKnee: 4, compressorMakeupGain: 8
        ),
        SoundModePreset(
            id: "cinema", title: "Cinema", symbolName: "film.fill",
            description: "Fuller bass and crisper detail for movies and series.",
            baseBands: [3, 3, 1.5, 0, -0.5, 0, 1, 2, 2.5, 2],
            defaultIntensity: 0.6, baseDialogueAmount: 0.3,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "music", title: "Music", symbolName: "music.note",
            description: "Livelier bass and treble for songs and concerts.",
            baseBands: [4, 3.5, 2, -0.5, -1.5, -1, 0, 2, 3.5, 4],
            defaultIntensity: 0.6, baseDialogueAmount: 0,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "bass", title: "Bass Boost", symbolName: "speaker.wave.3.fill",
            description: "Adds weight to the low end.",
            baseBands: [6, 5.5, 3.5, 1.5, 0, 0, 0, 0, 0, 0],
            defaultIntensity: 0.6, baseDialogueAmount: 0,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "spoken", title: "Spoken Word", symbolName: "mic.fill",
            description: "Focuses on voices for podcasts, audiobooks and lectures.",
            baseBands: [-10, -6, 1, -1, 1, 2.5, 3.5, 2.5, -1.5, -6],
            defaultIntensity: 0.7, baseDialogueAmount: 0.5,
            hasCompressor: true, compressorRMSPeak: 0.2, compressorAttack: 20, compressorRelease: 200,
            compressorThreshold: -20, compressorRatio: 3, compressorKnee: 4, compressorMakeupGain: 4
        ),
        SoundModePreset(
            id: "headphones", title: "Headphones", symbolName: "headphones",
            description: "A balanced curve tuned for headphones and earbuds.",
            baseBands: [3, 2, 0, -1, 0, 1, 2, -1.5, -2, 1.5],
            defaultIntensity: 0.6, baseDialogueAmount: 0,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "speakers", title: "Small Speakers", symbolName: "laptopcomputer",
            description: "Brings out detail on laptop and other small speakers.",
            baseBands: [-8, -3, 3, 1.5, 0, -1, 1.5, 3.5, 4, 3],
            defaultIntensity: 0.6, baseDialogueAmount: 0.2,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
        SoundModePreset(
            id: "custom", title: "Custom", symbolName: "slider.vertical.3",
            description: "Your own equalizer settings.",
            baseBands: Array(repeating: 0, count: 10),
            defaultIntensity: 1.0, baseDialogueAmount: 0,
            hasCompressor: false, compressorRMSPeak: 0, compressorAttack: 0, compressorRelease: 0,
            compressorThreshold: 0, compressorRatio: 1, compressorKnee: 0, compressorMakeupGain: 0
        ),
    ]

    public static func preset(for id: String) -> SoundModePreset? {
        all.first { $0.id == id }
    }
}

nonisolated public struct EqualizerPreset: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let title: String
    public let preamp: Double
    public let bands: [Double]
    public let isBuiltIn: Bool

    public init(id: String, title: String, preamp: Double, bands: [Double], isBuiltIn: Bool = false) {
        self.id = id
        self.title = title
        self.preamp = preamp
        self.bands = bands
        self.isBuiltIn = isBuiltIn
    }

    /// The 18 standard presets from modules/audio_filter/equalizer_presets.h.
    public static let builtIn: [EqualizerPreset] = [
        EqualizerPreset(id: "flat", title: "Flat", preamp: 12.0, bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], isBuiltIn: true),
        EqualizerPreset(id: "classical", title: "Classical", preamp: 12.0, bands: [0, 0, 0, 0, 0, 0, -7.2, -7.2, -7.2, -9.6], isBuiltIn: true),
        EqualizerPreset(id: "club", title: "Club", preamp: 6.0, bands: [0, 0, 8.0, 5.6, 5.6, 5.6, 3.2, 0, 0, 0], isBuiltIn: true),
        EqualizerPreset(id: "dance", title: "Dance", preamp: 5.0, bands: [9.6, 7.2, 2.4, 0, 0, -5.6, -7.2, -7.2, 0, 0], isBuiltIn: true),
        EqualizerPreset(id: "fullbass", title: "Full bass", preamp: 5.0, bands: [-8.0, 9.6, 9.6, 5.6, 1.6, -4.0, -8.0, -10.4, -11.2, -11.2], isBuiltIn: true),
        EqualizerPreset(id: "fullbasstreble", title: "Full bass and treble", preamp: 4.0, bands: [7.2, 5.6, 0, -7.2, -4.8, 1.6, 8.0, 11.2, 12.0, 12.0], isBuiltIn: true),
        EqualizerPreset(id: "fulltreble", title: "Full treble", preamp: 3.0, bands: [-9.6, -9.6, -9.6, -4.0, 2.4, 11.2, 16.0, 16.0, 16.0, 16.8], isBuiltIn: true),
        EqualizerPreset(id: "headphones", title: "Headphones", preamp: 4.0, bands: [4.8, 11.2, 5.6, -3.2, -2.4, 1.6, 4.8, 9.6, 12.8, 14.4], isBuiltIn: true),
        EqualizerPreset(id: "largehall", title: "Large hall", preamp: 5.0, bands: [10.4, 10.4, 5.6, 5.6, 0, -4.8, -4.8, -4.8, 0, 0], isBuiltIn: true),
        EqualizerPreset(id: "live", title: "Live", preamp: 7.0, bands: [-4.8, 0, 4.0, 5.6, 5.6, 5.6, 4.0, 2.4, 2.4, 2.4], isBuiltIn: true),
        EqualizerPreset(id: "party", title: "Party", preamp: 6.0, bands: [7.2, 7.2, 0, 0, 0, 0, 0, 0, 7.2, 7.2], isBuiltIn: true),
        EqualizerPreset(id: "pop", title: "Pop", preamp: 6.0, bands: [-1.6, 4.8, 7.2, 8.0, 5.6, 0, -2.4, -2.4, -1.6, -1.6], isBuiltIn: true),
        EqualizerPreset(id: "reggae", title: "Reggae", preamp: 8.0, bands: [0, 0, 0, -5.6, 0, 6.4, 6.4, 0, 0, 0], isBuiltIn: true),
        EqualizerPreset(id: "rock", title: "Rock", preamp: 5.0, bands: [8.0, 4.8, -5.6, -8.0, -3.2, 4.0, 8.8, 11.2, 11.2, 11.2], isBuiltIn: true),
        EqualizerPreset(id: "ska", title: "Ska", preamp: 6.0, bands: [-2.4, -4.8, -4.0, 0, 4.0, 5.6, 8.8, 9.6, 11.2, 9.6], isBuiltIn: true),
        EqualizerPreset(id: "soft", title: "Soft", preamp: 5.0, bands: [4.8, 1.6, 0, -2.4, 0, 4.0, 8.0, 9.6, 11.2, 12.0], isBuiltIn: true),
        EqualizerPreset(id: "softrock", title: "Soft rock", preamp: 7.0, bands: [4.0, 4.0, 2.4, 0, -4.0, -5.6, -3.2, 0, 2.4, 8.8], isBuiltIn: true),
        EqualizerPreset(id: "techno", title: "Techno", preamp: 5.0, bands: [8.0, 5.6, 0, -5.6, -4.8, 0, 8.0, 9.6, 9.6, 8.8], isBuiltIn: true),
    ]
}

nonisolated public struct EffectProfile: Identifiable, Hashable, Sendable, Codable {
    public static let defaultID = "default"
    public let id: String
    public var name: String
    public var options: [String: SettingValue]
    public var equalizer: Equalizer?
    public var videoAdjust: VideoAdjust?

    public init(id: String = UUID().uuidString, name: String, options: [String: SettingValue],
                equalizer: Equalizer? = nil, videoAdjust: VideoAdjust? = nil) {
        self.id = id
        self.name = name
        self.options = options
        self.equalizer = equalizer
        self.videoAdjust = videoAdjust
    }
}

enum EffectsDefaults {
    static let compressor: [String: SettingValue] = [
        "compressor-rms-peak": .double(0.0),
        "compressor-attack": .double(25.0),
        "compressor-release": .double(100.0),
        "compressor-threshold": .double(-11.0),
        "compressor-ratio": .double(8.0),
        "compressor-knee": .double(2.5),
        "compressor-makeup-gain": .double(7.0),
    ]

    static let spatializer: [String: SettingValue] = [
        "spatializer-roomsize": .double(0.85),
        "spatializer-width": .double(1.0),
        "spatializer-wet": .double(0.4),
        "spatializer-dry": .double(0.5),
        "spatializer-damp": .double(0.5),
    ]

    static let advancedAudio: [String: SettingValue] = [
        "pitch-shift": .double(0.0),
        "pan-control": .double(0.5),
    ]

    static let audioOptionKeys: [String] = [
        "sound-mode-enabled", "sound-mode-preset", "sound-mode-intensity", "sound-mode-custom-bands",
        "equalizer-2pass", "equalizer-vlcfreqs", "maclc-dialogue-amount",
        "compressor", "compressor-rms-peak", "compressor-attack", "compressor-release",
        "compressor-threshold", "compressor-ratio", "compressor-knee", "compressor-makeup-gain",
        "spatializer", "spatializer-roomsize", "spatializer-width", "spatializer-wet",
        "spatializer-dry", "spatializer-damp",
        "headphone", "normvol", "norm-max-level", "karaoke", "scaletempo", "stereo_widen",
        "scaletempo_pitch", "pitch-shift", "stereo_pan", "pan-control",
    ]

    static let videoOptionKeys: [String] = [
        "brightness-threshold",
        "sharpen", "sharpen-sigma",
        "gradfun", "gradfun-radius",
        "grain", "grain-variance",
        "crop-top", "crop-bottom", "crop-left", "crop-right",
        "transform", "transform-type", "magnify",
        "puzzle", "puzzle-rows", "puzzle-cols",
        "clone", "clone-count", "wall", "wall-rows", "wall-cols",
        "colorthres", "colorthres-color", "colorthres-saturationthres", "colorthres-similaritythres",
        "sepia", "sepia-intensity",
        "gradient", "gradient-mode", "gradient-color", "gradient-cartoon",
        "extract", "extract-component",
        "invert",
        "posterize", "posterize-level",
        "motionblur", "blur-factor",
        "motiondetect", "ripple", "wave", "psychedelic",
        "marq", "marq-marquee", "marq-position",
        "logo", "logo-file", "logo-position", "logo-opacity",
        "anaglyph",
    ]

    static let all: [String: SettingValue] = {
        var dict: [String: SettingValue] = [
            "sound-mode-enabled": .bool(false),
            "sound-mode-preset": .string("voice"),
            "sound-mode-intensity": .double(0.7),
            "sound-mode-custom-bands": .string("0 0 0 0 0 0 0 0 0 0"),
            "equalizer-2pass": .bool(false),
            "equalizer-vlcfreqs": .bool(true),
            "maclc-dialogue-amount": .double(0.6),
            "brightness-threshold": .bool(false),
            "crop-top": .int(0),
            "crop-bottom": .int(0),
            "crop-left": .int(0),
            "crop-right": .int(0),
            "norm-max-level": .double(2.0),
            "sharpen-sigma": .double(0.05),
            "gradfun-radius": .int(16),
            "grain-variance": .double(2.0),
            "transform-type": .string("90"),
            "puzzle-rows": .int(4),
            "puzzle-cols": .int(4),
            "clone-count": .int(2),
            "wall-rows": .int(3),
            "wall-cols": .int(3),
            "colorthres-color": .int(0xFF0000),
            "colorthres-saturationthres": .int(20),
            "colorthres-similaritythres": .int(15),
            "sepia-intensity": .int(120),
            "gradient-mode": .string("gradient"),
            "gradient-color": .bool(true),
            "gradient-cartoon": .bool(false),
            "extract-component": .int(0xFF0000),
            "posterize-level": .int(6),
            "blur-factor": .int(80),
            "marq-marquee": .string("MacLC"),
            "marq-position": .int(0),
            "logo-file": .string(""),
            "logo-position": .int(0),
            "logo-opacity": .int(255),
            "sub-fps": .double(1.0),
            "subsdelay-factor": .double(0.0),
        ]
        for (k, v) in compressor { dict[k] = v }
        for (k, v) in spatializer { dict[k] = v }
        for (k, v) in advancedAudio { dict[k] = v }
        return dict
    }()
}

// MARK: - MacLCDemoBackend conformance

private final class DemoEffectsStorage: NSObject {
    weak var store: EffectsStore?
    var options: [String: SettingValue] = EffectsDefaults.all
}

@MainActor
private let demoEffectsTable = NSMapTable<MacLCDemoBackend, DemoEffectsStorage>.weakToStrongObjects()

extension MacLCDemoBackend: EffectsBackend {
    private var effectsStorage: DemoEffectsStorage {
        if let existing = demoEffectsTable.object(forKey: self) {
            return existing
        }
        let created = DemoEffectsStorage()
        demoEffectsTable.setObject(created, forKey: self)
        return created
    }

    public func attach(_ store: EffectsStore) {
        effectsStorage.store = store
    }

    public func option(_ name: String) -> SettingValue? {
        effectsStorage.options[name]
    }

    public func setOption(_ value: SettingValue, for name: String) {
        effectsStorage.options[name] = value
    }
}

// MARK: - Main Effects Sheet

public enum MacLCEffectsTab: String, CaseIterable, Identifiable, Sendable {
    case audio = "Audio"
    case video = "Video"
    case sync = "Sync"

    public var id: String { rawValue }
}

public struct MacLCEffectsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EffectsStore.self) private var injectedEffects: EffectsStore?
    @State private var fallbackEffects = EffectsStore(backend: MacLCDemoBackend())
    @State private var tab: MacLCEffectsTab = .audio

    public init(initialTab: MacLCEffectsTab = .audio) {
        _tab = State(initialValue: initialTab)
    }

    private var activeEffects: EffectsStore { injectedEffects ?? fallbackEffects }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MacLCGlassTabBar(
                    items: [
                        .init(value: .audio, title: "Audio", symbol: "speaker.wave.2"),
                        .init(value: .video, title: "Video", symbol: "slider.horizontal.below.rectangle"),
                        .init(value: .sync, title: "Sync", symbol: "arrow.triangle.2.circlepath"),
                    ],
                    selection: $tab
                )
                .padding(.horizontal)
                .padding(.vertical, 10)

                Divider()

                Group {
                    switch tab {
                    case .audio:
                        MacLCEqualizerView()
                    case .video:
                        MacLCVideoEffectsView()
                    case .sync:
                        MacLCSyncView()
                    }
                }
                .environment(activeEffects)
                .maclcTabContent(id: tab)
            }
            .navigationTitle("Effects")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 580, minHeight: 540, idealHeight: 640)
        #endif
    }
}

#Preview("Effects Sheet") {
    let app = MacLCDemoBackend.makeApp()
    MacLCEffectsView()
        .maclcEnvironment(app)
        .environment(EffectsStore(backend: MacLCDemoBackend()))
}
