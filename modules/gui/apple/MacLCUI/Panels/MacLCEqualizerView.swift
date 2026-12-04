/*****************************************************************************
 * MacLCEqualizerView.swift: sound mode, equalizer, compressor and audio FX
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
 * MacLCSoundMode, MacLCSoundPresets, MacLCSoundPanelViewController and
 * MacLCEqualizerBandsView. Sound Mode and the 10-band equalizer write to
 * PlayerStore.equalizer; compressor, spatializer, filters and pitch/pan use
 * EffectsStore's option-name-keyed API. */

import SwiftUI

public struct MacLCEqualizerView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(EffectsStore.self) private var effects

    @State private var selectedEQPresetID: String = "flat"
    @State private var showSaveEQPresetAlert = false
    @State private var newEQPresetName = ""
    @State private var showRemoveEQPresetDialog = false

    @State private var showSaveProfileAlert = false
    @State private var newProfileName = ""
    @State private var duplicateNameError = false
    @State private var showRemoveProfileDialog = false

    public init() {}

    public var body: some View {
        Form {
            soundModeSection
            equalizerSection
            compressorSection
            spatializerSection
            filtersSection
            advancedSection
            profilesSection
        }
        .formStyle(.grouped)
        .onAppear {
            syncSelectedEQPresetFromPlayer()
        }
        .alert("Save Equalizer Preset", isPresented: $showSaveEQPresetAlert) {
            TextField("Preset name", text: $newEQPresetName)
            Button("Save") { saveCustomEQPreset() }
                .disabled(newEQPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) { newEQPresetName = "" }
        } message: {
            Text("Enter a name for the current equalizer curve.")
        }
        .confirmationDialog("Remove Equalizer Preset", isPresented: $showRemoveEQPresetDialog) {
            ForEach(effects.customEqualizerPresets) { preset in
                Button("Remove \"\(preset.title)\"", role: .destructive) {
                    removeCustomEQPreset(preset)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Select a custom preset to remove.")
        }
        .alert("Duplicate Current Profile", isPresented: $showSaveProfileAlert) {
            TextField("Profile name", text: $newProfileName)
            Button("Save") { saveAudioProfile() }
            Button("Cancel", role: .cancel) { newProfileName = "" }
        } message: {
            Text("Enter a unique name for the new audio effects profile.")
        }
        .alert("Profile Name Unavailable", isPresented: $duplicateNameError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please enter a unique name for the new profile.")
        }
        .confirmationDialog("Remove Profile", isPresented: $showRemoveProfileDialog) {
            ForEach(effects.audioProfiles) { profile in
                Button("Remove \"\(profile.name)\"", role: .destructive) {
                    removeAudioProfile(profile)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Select the profile you would like to remove.")
        }
    }

    // MARK: - Sound Mode (sound/*)

    private var soundModeEnabled: Bool {
        effects.bool("sound-mode-enabled")
    }

    private var activeSoundPreset: SoundModePreset {
        SoundModePreset.preset(for: effects.string("sound-mode-preset", default: "voice")) ?? SoundModePreset.all[0]
    }

    private var soundModeIntensity: Double {
        effects.double("sound-mode-intensity", default: activeSoundPreset.defaultIntensity)
    }

    private var soundModeSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { soundModeEnabled },
                set: { setSoundModeEnabled($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sound mode")
                    Text(soundModeEnabled ? "\(activeSoundPreset.title) is on" : "Off")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(SoundModePreset.all) { preset in
                    let isSelected = soundModeEnabled && activeSoundPreset.id == preset.id
                    SoundModeTileButton(preset: preset, isSelected: isSelected) {
                        selectSoundPreset(preset)
                    }
                }
            }
            .padding(.vertical, 4)

            if activeSoundPreset.id != "custom" {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("Intensity") {
                        Text("\(Int((soundModeIntensity * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.wave.1")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Slider(
                            value: Binding(
                                get: { min(max(soundModeIntensity * 100.0, 0), 100) },
                                set: { setSoundModeIntensity($0 / 100.0) }
                            ),
                            in: 0...100
                        )
                        .accessibilityLabel("Intensity")
                        .accessibilityValue("\(Int((soundModeIntensity * 100).rounded())) percent")
                        Image(systemName: "speaker.wave.3")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }

            Text(activeSoundPreset.description)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Sound")
        }
    }

    // MARK: - Equalizer

    private var isEQEnabled: Bool {
        player.equalizer != nil
    }

    private var currentBands: [Double] {
        if let eq = player.equalizer, eq.bands.count == 10 {
            return eq.bands
        }
        if soundModeEnabled {
            return effectiveSoundBands
        }
        return Array(repeating: 0, count: 10)
    }

    private var currentPreamp: Double {
        player.equalizer?.preamp ?? 12.0
    }

    private var allEQPresets: [EqualizerPreset] {
        EqualizerPreset.builtIn + effects.customEqualizerPresets
    }

    private var equalizerSection: some View {
        Section {
            Toggle("Enable equalizer", isOn: Binding(
                get: { isEQEnabled },
                set: { enabled in
                    if enabled {
                        let preset = allEQPresets.first { $0.id == selectedEQPresetID }
                        var eq = Equalizer()
                        eq.preamp = preset?.preamp ?? 12.0
                        eq.bands = preset?.bands ?? currentBands
                        eq.preset = preset?.id
                        player.setEqualizer(eq)
                    } else {
                        player.setEqualizer(nil)
                        if soundModeEnabled { leaveSoundMode() }
                    }
                }
            ))

            Toggle("2 pass", isOn: effects.bindingBool("equalizer-2pass"))
                .disabled(!isEQEnabled)
                .help("Filter the audio twice for a stronger effect.")

            Picker("Preset", selection: Binding(
                get: { selectedEQPresetID },
                set: { newID in
                    selectedEQPresetID = newID
                    if let preset = allEQPresets.first(where: { $0.id == newID }) {
                        applyEQPreset(preset)
                    }
                }
            )) {
                ForEach(EqualizerPreset.builtIn) { preset in
                    Text(preset.title).tag(preset.id)
                }
                if !effects.customEqualizerPresets.isEmpty {
                    Divider()
                    ForEach(effects.customEqualizerPresets) { preset in
                        Text(preset.title).tag(preset.id)
                    }
                }
            }
            .disabled(!isEQEnabled)

            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Preamp") {
                    Text(formatDB(currentPreamp) + " dB")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { min(max(currentPreamp, -20), 20) },
                        set: { newPreamp in
                            var eq = player.equalizer ?? Equalizer()
                            eq.preamp = newPreamp
                            player.setEqualizer(eq)
                        }
                    ),
                    in: -20...20
                )
                .disabled(!isEQEnabled)
                .accessibilityLabel("Preamp")
                .accessibilityValue("\(formatDB(currentPreamp)) decibels")
            }

            MacLCEqualizerBandsRow(
                bands: currentBands,
                useISOFrequencies: soundModeEnabled || !effects.bool("equalizer-vlcfreqs", default: true),
                isEnabled: isEQEnabled || soundModeEnabled,
                onBandChange: { index, value in
                    updateEQBand(index: index, value: value)
                }
            )
            .padding(.vertical, 6)

            HStack {
                Button("Save Preset…") {
                    newEQPresetName = ""
                    showSaveEQPresetAlert = true
                }
                .disabled(!isEQEnabled)

                if !effects.customEqualizerPresets.isEmpty {
                    Button("Remove Preset…") {
                        showRemoveEQPresetDialog = true
                    }
                }

                Spacer()

                Button("Reset") {
                    resetEqualizerToFlat()
                }
            }
        } header: {
            Text("Equalizer")
        }
    }

    // MARK: - Compressor

    private var compressorEnabled: Bool { effects.bool("compressor") }

    private var compressorSection: some View {
        Section {
            Toggle("Enable dynamic range compressor", isOn: effects.bindingBool("compressor"))

            EffectSliderRow(
                title: "RMS/peak",
                value: effects.bindingDouble("compressor-rms-peak", default: 0.0, in: 0...1),
                range: 0...1,
                formattedValue: String(format: "%.1f", effects.double("compressor-rms-peak", default: 0.0))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Attack",
                value: effects.bindingDouble("compressor-attack", default: 25.0, in: 1.5...400),
                range: 1.5...400,
                formattedValue: String(format: "%.1f ms", effects.double("compressor-attack", default: 25.0))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Release",
                value: effects.bindingDouble("compressor-release", default: 100.0, in: 2...800),
                range: 2...800,
                formattedValue: String(format: "%.1f ms", effects.double("compressor-release", default: 100.0))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Threshold",
                value: effects.bindingDouble("compressor-threshold", default: -11.0, in: -30...0),
                range: -30...0,
                formattedValue: String(format: "%.1f dB", effects.double("compressor-threshold", default: -11.0))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Ratio",
                value: effects.bindingDouble("compressor-ratio", default: 8.0, in: 1...20),
                range: 1...20,
                formattedValue: String(format: "%.1f:1", effects.double("compressor-ratio", default: 8.0))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Knee radius",
                value: effects.bindingDouble("compressor-knee", default: 2.5, in: 1...10),
                range: 1...10,
                formattedValue: String(format: "%.1f dB", effects.double("compressor-knee", default: 2.5))
            )
            .disabled(!compressorEnabled)

            EffectSliderRow(
                title: "Makeup gain",
                value: effects.bindingDouble("compressor-makeup-gain", default: 7.0, in: 0...24),
                range: 0...24,
                formattedValue: String(format: "%.1f dB", effects.double("compressor-makeup-gain", default: 7.0))
            )
            .disabled(!compressorEnabled)

            Button("Reset Compressor") {
                effects.resetCompressor()
            }
        } header: {
            Text("Compressor")
        }
    }

    // MARK: - Spatializer

    private var spatializerEnabled: Bool { effects.bool("spatializer") }

    private var spatializerSection: some View {
        Section {
            Toggle("Enable spatializer", isOn: effects.bindingBool("spatializer"))

            spatializerSlider("Size", key: "spatializer-roomsize", defaultCore: 0.85,
                              helpText: "Virtual room surface size")
            spatializerSlider("Width", key: "spatializer-width", defaultCore: 1.0,
                              helpText: "Width of the virtual room")
            spatializerSlider("Wet", key: "spatializer-wet", defaultCore: 0.4)
            spatializerSlider("Dry", key: "spatializer-dry", defaultCore: 0.5)
            spatializerSlider("Damp", key: "spatializer-damp", defaultCore: 0.5)

            Button("Reset Spatializer") {
                effects.resetSpatializer()
            }
        } header: {
            Text("Spatializer")
        }
    }

    private func spatializerSlider(_ title: String, key: String, defaultCore: Double, helpText: String? = nil) -> some View {
        // Core stores 0...1 while the Mac interface displays 0...10.
        let uiValue = min(max(effects.double(key, default: defaultCore) * 10.0, 0), 10)
        return EffectSliderRow(
            title: title,
            value: Binding(
                get: { uiValue },
                set: { effects.setOption(.double(min(max($0 / 10.0, 0), 1)), for: key) }
            ),
            range: 0...10,
            formattedValue: String(format: "%.1f", uiValue)
        )
        .disabled(!spatializerEnabled)
        .help(helpText ?? title)
    }

    // MARK: - Filters

    private var normVolEnabled: Bool { effects.bool("normvol") }

    private var filtersSection: some View {
        Section {
            Toggle("Headphone virtualization", isOn: effects.bindingBool("headphone"))
                .help("Simulates a 7.1 speaker setup on headphones.")

            Toggle("Volume normalization", isOn: effects.bindingBool("normvol"))
            EffectSliderRow(
                title: "Maximum level",
                value: effects.bindingDouble("norm-max-level", default: 2.0, in: 0.1...10.0),
                range: 0.1...10.0,
                formattedValue: String(format: "%.1f", effects.double("norm-max-level", default: 2.0))
            )
            .disabled(!normVolEnabled)

            Toggle("Karaoke", isOn: effects.bindingBool("karaoke"))
            Toggle("Scaletempo", isOn: effects.bindingBool("scaletempo"))
            Toggle("Stereo enhancer", isOn: effects.bindingBool("stereo_widen"))
        } header: {
            Text("Filters")
        }
    }

    // MARK: - Advanced (Pitch & Pan)

    private var pitchEnabled: Bool { effects.bool("scaletempo_pitch") }
    private var panEnabled: Bool { effects.bool("stereo_pan") }

    private var advancedSection: some View {
        Section {
            Toggle("Adjust pitch", isOn: effects.bindingBool("scaletempo_pitch"))
            EffectSliderRow(
                title: "Pitch",
                value: effects.bindingDouble("pitch-shift", default: 0.0, in: -12...12),
                range: -12...12,
                step: 0.25,
                formattedValue: String(format: "%.1f semitones", effects.double("pitch-shift", default: 0.0))
            )
            .disabled(!pitchEnabled)

            Toggle("Adjust pan", isOn: effects.bindingBool("stereo_pan"))
            EffectSliderRow(
                title: "Pan",
                value: effects.bindingDouble("pan-control", default: 0.5, in: 0...1),
                range: 0...1,
                step: 0.05,
                formattedValue: String(format: "%.1f", effects.double("pan-control", default: 0.5))
            )
            .disabled(!panEnabled)

            Button("Reset Pitch and Pan") {
                effects.resetAdvancedAudio()
            }
        } header: {
            Text("Advanced")
        }
    }

    // MARK: - Profiles

    private var profilesSection: some View {
        Section {
            Picker("Profile", selection: Binding(
                get: { effects.selectedAudioProfileID },
                set: { applyAudioProfile(id: $0) }
            )) {
                Text("Default").tag(EffectProfile.defaultID)
                ForEach(effects.audioProfiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }

            Button("Duplicate Current Profile…") {
                newProfileName = ""
                showSaveProfileAlert = true
            }

            if !effects.audioProfiles.isEmpty {
                Button("Remove Profile…") {
                    showRemoveProfileDialog = true
                }
            }

            Toggle("Apply profile at next launch",
                   isOn: effects.bindingBool("audio-effect-apply-on-startup"))
        } header: {
            Text("Profiles")
        }
    }

    // MARK: - Logic

    private var customSoundBands: [Double] {
        let raw = effects.string("sound-mode-custom-bands", default: "0 0 0 0 0 0 0 0 0 0")
        let parsed = raw.split(separator: " ").compactMap { Double($0) }
        if parsed.count == 10 {
            return parsed.map { min(max($0, -20), 20) }
        }
        return Array(repeating: 0, count: 10)
    }

    private var effectiveSoundBands: [Double] {
        if activeSoundPreset.id == "custom" {
            return customSoundBands
        }
        return activeSoundPreset.scaledBands(intensity: soundModeIntensity)
    }

    private func setSoundModeEnabled(_ enabled: Bool) {
        effects.setOption(.bool(enabled), for: "sound-mode-enabled")
        if enabled {
            applySoundModeToEngine()
        } else {
            player.setEqualizer(nil)
            leaveSoundMode()
        }
    }

    private func selectSoundPreset(_ preset: SoundModePreset) {
        effects.setOption(.string(preset.id), for: "sound-mode-preset")
        effects.setOption(.bool(true), for: "sound-mode-enabled")
        applySoundModeToEngine()
    }

    private func setSoundModeIntensity(_ intensity: Double) {
        let clamped = min(max(intensity, 0), 1)
        effects.setOption(.double(clamped), for: "sound-mode-intensity")
        if soundModeEnabled {
            applySoundModeToEngine()
        }
    }

    /// Undoes what sound mode set besides the bands.
    private func leaveSoundMode() {
        for key in ["sound-mode-enabled", "compressor", "equalizer-vlcfreqs", "maclc-dialogue-amount"] {
            effects.setOption(EffectsDefaults.all[key] ?? .bool(false), for: key)
        }
    }

    private func applySoundModeToEngine() {
        let preset = activeSoundPreset
        let bands = effectiveSoundBands
        let preamp = SoundModePreset.calculatePreamp(for: bands)

        effects.setOption(.bool(false), for: "equalizer-vlcfreqs")
        effects.setOption(.double(preset.scaledDialogueAmount(intensity: soundModeIntensity)), for: "maclc-dialogue-amount")

        if preset.hasCompressor {
            effects.setOption(.bool(true), for: "compressor")
            effects.setOption(.double(preset.compressorRMSPeak), for: "compressor-rms-peak")
            effects.setOption(.double(preset.compressorAttack), for: "compressor-attack")
            effects.setOption(.double(preset.compressorRelease), for: "compressor-release")
            effects.setOption(.double(preset.compressorThreshold), for: "compressor-threshold")
            effects.setOption(.double(preset.scaledCompressorRatio(intensity: soundModeIntensity)), for: "compressor-ratio")
            effects.setOption(.double(preset.compressorKnee), for: "compressor-knee")
            effects.setOption(.double(preset.scaledCompressorMakeup(intensity: soundModeIntensity)), for: "compressor-makeup-gain")
        } else {
            effects.setOption(.bool(false), for: "compressor")
        }

        var eq = Equalizer()
        eq.bands = bands
        eq.preamp = preamp
        eq.preset = preset.id
        player.setEqualizer(eq)
    }

    private func syncSelectedEQPresetFromPlayer() {
        if let presetName = player.equalizer?.preset,
           allEQPresets.contains(where: { $0.id == presetName }) {
            selectedEQPresetID = presetName
        }
    }

    private func applyEQPreset(_ preset: EqualizerPreset) {
        if soundModeEnabled { leaveSoundMode() }
        var eq = Equalizer()
        eq.preamp = preset.preamp
        eq.bands = preset.bands
        eq.preset = preset.id
        player.setEqualizer(eq)
    }

    private func updateEQBand(index: Int, value: Double) {
        guard (0..<10).contains(index) else { return }
        if soundModeEnabled {
            var bands = effectiveSoundBands
            bands[index] = value
            let formatted = bands.map { String(format: "%.1f", $0) }.joined(separator: " ")
            effects.setOption(.string(formatted), for: "sound-mode-custom-bands")
            effects.setOption(.string("custom"), for: "sound-mode-preset")
            effects.setOption(.bool(true), for: "sound-mode-enabled")
            applySoundModeToEngine()
            return
        }

        var eq = player.equalizer ?? Equalizer()
        if eq.bands.count != 10 {
            eq.bands = Array(repeating: 0, count: 10)
        }
        eq.bands[index] = value
        player.setEqualizer(eq)
    }

    private func resetEqualizerToFlat() {
        if soundModeEnabled {
            effects.setOption(.string("0 0 0 0 0 0 0 0 0 0"), for: "sound-mode-custom-bands")
            effects.setOption(.string("custom"), for: "sound-mode-preset")
            effects.setOption(.bool(true), for: "sound-mode-enabled")
            applySoundModeToEngine()
            return
        }
        selectedEQPresetID = "flat"
        if let flat = EqualizerPreset.builtIn.first {
            applyEQPreset(flat)
        }
    }

    private func saveCustomEQPreset() {
        let trimmed = newEQPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = EqualizerPreset(
            id: "custom-\(UUID().uuidString)",
            title: trimmed,
            preamp: currentPreamp,
            bands: currentBands
        )
        effects.customEqualizerPresets.append(preset)
        selectedEQPresetID = preset.id
        var eq = player.equalizer ?? Equalizer()
        eq.preset = preset.id
        player.setEqualizer(eq)
        newEQPresetName = ""
    }

    private func removeCustomEQPreset(_ preset: EqualizerPreset) {
        effects.customEqualizerPresets.removeAll { $0.id == preset.id }
        if selectedEQPresetID == preset.id {
            selectedEQPresetID = "flat"
        }
    }

    private func saveAudioProfile() {
        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != "Default",
              !effects.audioProfiles.contains(where: { $0.name == trimmed }) else {
            duplicateNameError = true
            return
        }
        var snapshot: [String: SettingValue] = [:]
        for key in EffectsDefaults.audioOptionKeys {
            if let v = effects.option(key) {
                snapshot[key] = v
            }
        }
        let profile = EffectProfile(name: trimmed, options: snapshot, equalizer: player.equalizer)
        effects.audioProfiles.append(profile)
        effects.selectedAudioProfileID = profile.id
        newProfileName = ""
    }

    private func applyAudioProfile(id: String) {
        effects.selectedAudioProfileID = id
        if id == EffectProfile.defaultID {
            for key in EffectsDefaults.audioOptionKeys {
                effects.setOption(EffectsDefaults.all[key] ?? .bool(false), for: key)
            }
            player.setEqualizer(nil)
            selectedEQPresetID = "flat"
            return
        }
        guard let profile = effects.audioProfiles.first(where: { $0.id == id }) else { return }
        for key in EffectsDefaults.audioOptionKeys {
            let value = profile.options[key] ?? EffectsDefaults.all[key] ?? .bool(false)
            effects.setOption(value, for: key)
        }
        player.setEqualizer(profile.equalizer)
        syncSelectedEQPresetFromPlayer()
    }

    private func removeAudioProfile(_ profile: EffectProfile) {
        effects.audioProfiles.removeAll { $0.id == profile.id }
        if effects.selectedAudioProfileID == profile.id {
            applyAudioProfile(id: EffectProfile.defaultID)
        }
    }
}

// MARK: - Sound Mode tile & 10-band vertical equalizer

private struct SoundModeTileButton: View {
    var preset: SoundModePreset
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: preset.symbolName)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                Text(preset.title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .maclcHover()
        .accessibilityLabel(preset.title)
        .accessibilityHint(preset.description)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct MacLCEqualizerBandsRow: View {
    var bands: [Double]
    var useISOFrequencies: Bool
    var isEnabled: Bool
    var onBandChange: (Int, Double) -> Void

    private static let vlcLabels = ["60", "170", "310", "600", "1K", "3K", "6K", "12K", "14K", "16K"]
    private static let isoLabels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    private static let vlcA11y = [
        "60 hertz", "170 hertz", "310 hertz", "600 hertz", "1 kilohertz",
        "3 kilohertz", "6 kilohertz", "12 kilohertz", "14 kilohertz", "16 kilohertz",
    ]
    private static let isoA11y = [
        "32 hertz", "64 hertz", "125 hertz", "250 hertz", "500 hertz",
        "1 kilohertz", "2 kilohertz", "4 kilohertz", "8 kilohertz", "16 kilohertz",
    ]

    var body: some View {
        let freqLabels = useISOFrequencies ? Self.isoLabels : Self.vlcLabels
        let a11yLabels = useISOFrequencies ? Self.isoA11y : Self.vlcA11y
        let range: ClosedRange<Double> = useISOFrequencies ? -12...12 : -20...20

        HStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { index in
                let value = index < bands.count ? bands[index] : 0
                VerticalBandSlider(
                    value: value,
                    range: range,
                    frequencyLabel: freqLabels[index],
                    accessibilityTitle: a11yLabels[index],
                    isEnabled: isEnabled,
                    onChange: { onBandChange(index, $0) }
                )
            }
        }
        .opacity(isEnabled ? 1 : 0.45)
    }
}

private struct VerticalBandSlider: View {
    var value: Double
    var range: ClosedRange<Double>
    var frequencyLabel: String
    var accessibilityTitle: String
    var isEnabled: Bool
    var onChange: (Double) -> Void

    var body: some View {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        VStack(spacing: 4) {
            Text(formatDB(clamped))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            GeometryReader { geo in
                let h = max(geo.size.height, 1)
                let span = range.upperBound - range.lowerBound
                let normalized = CGFloat((clamped - range.lowerBound) / span)
                let zeroNormalized = CGFloat((0 - range.lowerBound) / span)
                let yThumb = h * (1 - normalized)
                let yZero = h * (1 - zeroNormalized)

                ZStack {
                    // 0 dB center reference line
                    Rectangle()
                        .fill(Color.secondary.opacity(0.25))
                        .frame(height: 1)
                        .position(x: geo.size.width / 2, y: yZero)

                    // Track
                    Capsule()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(width: 4)

                    // Center-zero fill so cuts read downward and boosts upward
                    let fillTop = min(yThumb, yZero)
                    let fillHeight = abs(yZero - yThumb)
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 4, height: max(fillHeight, 2))
                        .position(x: geo.size.width / 2, y: fillTop + fillHeight / 2)

                    // Thumb
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .frame(width: 14, height: 14)
                        .position(x: geo.size.width / 2, y: yThumb)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            let fraction = 1 - min(max(gesture.location.y / h, 0), 1)
                            let raw = range.lowerBound + Double(fraction) * span
                            let stepped = (raw * 10).rounded() / 10
                            onChange(abs(stepped) < 0.05 ? 0 : stepped)
                        }
                )
                .onTapGesture(count: 2) {
                    guard isEnabled else { return }
                    onChange(0)
                }
            }
            .frame(height: 124)

            Text(frequencyLabel)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(String(format: "%.1f decibels", clamped))
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                onChange(min(clamped + 1, range.upperBound))
            case .decrement:
                onChange(max(clamped - 1, range.lowerBound))
            @unknown default:
                break
            }
        }
        .accessibilityAction(named: "Reset band") {
            guard isEnabled else { return }
            onChange(0)
        }
    }
}

struct EffectSliderRow: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double? = nil
    var formattedValue: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                Text(formattedValue)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
                    .accessibilityLabel(title)
                    .accessibilityValue(formattedValue)
            } else {
                Slider(value: $value, in: range)
                    .accessibilityLabel(title)
                    .accessibilityValue(formattedValue)
            }
        }
    }
}

private func formatDB(_ db: Double) -> String {
    let rounded = (db * 10).rounded() / 10
    if abs(rounded) < 0.05 { return "0" }
    if abs(rounded - rounded.rounded()) < 0.05 {
        return String(format: "%+.0f", rounded)
    }
    return String(format: "%+.1f", rounded)
}

#Preview("Audio Effects") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCEqualizerView()
            .navigationTitle("Audio Effects")
    }
    .maclcEnvironment(app)
    .environment(EffectsStore(backend: MacLCDemoBackend()))
}
