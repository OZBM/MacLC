/*****************************************************************************
 * MacLCVideoEffectsView.swift: video adjust, crop, geometry, color & overlays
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

/* Replaces VLCVideoEffectsWindowController and UI/VideoEffects.xib.
 * Image Adjust (brightness, contrast, hue, saturation, gamma) writes to
 * PlayerStore.videoAdjust; sharpen, banding, grain, crop, geometry, color
 * effects and overlays use EffectsStore's option-name-keyed API. */

import SwiftUI
import UniformTypeIdentifiers

public struct MacLCVideoEffectsView: View {
    @Environment(\.self) private var environment
    @Environment(PlayerStore.self) private var player
    @Environment(EffectsStore.self) private var effects

    @State private var syncTopBottom = false
    @State private var syncLeftRight = false
    @State private var pickingLogoFile = false

    @State private var showSaveProfileAlert = false
    @State private var newProfileName = ""
    @State private var duplicateNameError = false
    @State private var showRemoveProfileDialog = false

    private static let transformOptions: [(id: String, title: String)] = [
        ("90", "Rotate by 90 degrees"),
        ("180", "Rotate by 180 degrees"),
        ("270", "Rotate by 270 degrees"),
        ("hflip", "Flip horizontally"),
        ("vflip", "Flip vertically"),
    ]

    private static let gradientModes: [(id: String, title: String)] = [
        ("gradient", "Gradient"),
        ("edge", "Edge"),
        ("hough", "Hough"),
    ]

    private static let overlayPositions: [(tag: Int, title: String)] = [
        (-1, "Auto"),
        (0, "Center"),
        (1, "Left"),
        (2, "Right"),
        (4, "Top"),
        (8, "Bottom"),
        (5, "Top-left"),
        (6, "Top-right"),
        (9, "Bottom-left"),
        (10, "Bottom-right"),
    ]

    public init() {}

    public var body: some View {
        Form {
            adjustSection
            detailSection
            cropSection
            geometrySection
            colorSection
            overlaysSection
            profilesSection
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $pickingLogoFile, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result {
                effects.setOption(.string(url.path(percentEncoded: false)), for: "logo-file")
            }
        }
        .alert("Duplicate Current Profile", isPresented: $showSaveProfileAlert) {
            TextField("Profile name", text: $newProfileName)
            Button("Save") { saveVideoProfile() }
            Button("Cancel", role: .cancel) { newProfileName = "" }
        } message: {
            Text("Enter a unique name for the new video effects profile.")
        }
        .alert("Profile Name Unavailable", isPresented: $duplicateNameError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please enter a unique name for the new profile.")
        }
        .confirmationDialog("Remove Profile", isPresented: $showRemoveProfileDialog) {
            ForEach(effects.videoProfiles) { profile in
                Button("Remove \"\(profile.name)\"", role: .destructive) {
                    removeVideoProfile(profile)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Select the profile you would like to remove.")
        }
    }

    // MARK: - Basic: Image Adjust

    private var adjustEnabled: Bool { player.videoAdjust != nil }
    private var currentAdjust: VideoAdjust { player.videoAdjust ?? VideoAdjust() }

    private var adjustSection: some View {
        Section {
            Toggle("Image adjust", isOn: Binding(
                get: { adjustEnabled },
                set: { enabled in
                    player.setVideoAdjust(enabled ? currentAdjust : nil)
                }
            ))

            EffectSliderRow(
                title: "Hue",
                value: adjustBinding(\.hue, range: -180...180),
                range: -180...180,
                step: 1,
                formattedValue: String(format: "%.0f°", currentAdjust.hue)
            )
            .disabled(!adjustEnabled)

            EffectSliderRow(
                title: "Contrast",
                value: adjustBinding(\.contrast, range: 0...2),
                range: 0...2,
                formattedValue: String(format: "%.2f", currentAdjust.contrast)
            )
            .disabled(!adjustEnabled)

            EffectSliderRow(
                title: "Brightness",
                value: adjustBinding(\.brightness, range: 0...2),
                range: 0...2,
                formattedValue: String(format: "%.2f", currentAdjust.brightness)
            )
            .disabled(!adjustEnabled)

            Toggle("Brightness threshold", isOn: effects.bindingBool("brightness-threshold"))
                .disabled(!adjustEnabled)

            EffectSliderRow(
                title: "Saturation",
                value: adjustBinding(\.saturation, range: 0...3),
                range: 0...3,
                formattedValue: String(format: "%.2f", currentAdjust.saturation)
            )
            .disabled(!adjustEnabled)

            EffectSliderRow(
                title: "Gamma",
                value: adjustBinding(\.gamma, range: 0.01...10),
                range: 0.01...10,
                formattedValue: String(format: "%.2f", currentAdjust.gamma)
            )
            .disabled(!adjustEnabled)

            Button("Reset Adjustments") {
                player.setVideoAdjust(VideoAdjust())
                effects.setOption(.bool(false), for: "brightness-threshold")
            }
            .disabled(!adjustEnabled)
        } header: {
            Text("Basic")
        }
    }

    private func adjustBinding(_ keyPath: WritableKeyPath<VideoAdjust, Double>, range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: {
                let raw = currentAdjust[keyPath: keyPath]
                return min(max(raw, range.lowerBound), range.upperBound)
            },
            set: { newValue in
                var adjust = currentAdjust
                adjust[keyPath: keyPath] = min(max(newValue, range.lowerBound), range.upperBound)
                player.setVideoAdjust(adjust)
            }
        )
    }

    // MARK: - Basic: Sharpen, Banding, Grain

    private var sharpenEnabled: Bool { effects.bool("sharpen") }
    private var bandingEnabled: Bool { effects.bool("gradfun") }
    private var grainEnabled: Bool { effects.bool("grain") }

    private var detailSection: some View {
        Section {
            Toggle("Sharpen", isOn: effects.bindingBool("sharpen"))
            EffectSliderRow(
                title: "Sigma",
                value: effects.bindingDouble("sharpen-sigma", default: 0.05, in: 0...2),
                range: 0...2,
                formattedValue: String(format: "%.2f", effects.double("sharpen-sigma", default: 0.05))
            )
            .disabled(!sharpenEnabled)

            Toggle("Banding removal", isOn: effects.bindingBool("gradfun"))
            EffectSliderRow(
                title: "Radius",
                value: Binding(
                    get: { Double(min(max(effects.int("gradfun-radius", default: 16), 4), 32)) },
                    set: { effects.setOption(.int(Int($0.rounded())), for: "gradfun-radius") }
                ),
                range: 4...32,
                step: 4,
                formattedValue: "\(effects.int("gradfun-radius", default: 16))"
            )
            .disabled(!bandingEnabled)

            Toggle("Film grain", isOn: effects.bindingBool("grain"))
            EffectSliderRow(
                title: "Variance",
                value: effects.bindingDouble("grain-variance", default: 2.0, in: 0...40),
                range: 0...40,
                formattedValue: String(format: "%.1f", effects.double("grain-variance", default: 2.0))
            )
            .disabled(!grainEnabled)
        } header: {
            Text("Detail and Grain")
        }
    }

    // MARK: - Crop

    private var cropSection: some View {
        Section {
            cropRow("Top", key: "crop-top", pairedKey: syncTopBottom ? "crop-bottom" : nil)
            cropRow("Bottom", key: "crop-bottom", pairedKey: syncTopBottom ? "crop-top" : nil)
            cropRow("Left", key: "crop-left", pairedKey: syncLeftRight ? "crop-right" : nil)
            cropRow("Right", key: "crop-right", pairedKey: syncLeftRight ? "crop-left" : nil)

            Toggle("Synchronize top and bottom", isOn: $syncTopBottom)
                .onChange(of: syncTopBottom) { _, on in
                    if on {
                        let top = effects.int("crop-top")
                        effects.setOption(.int(top), for: "crop-bottom")
                    }
                }

            Toggle("Synchronize left and right", isOn: $syncLeftRight)
                .onChange(of: syncLeftRight) { _, on in
                    if on {
                        let left = effects.int("crop-left")
                        effects.setOption(.int(left), for: "crop-right")
                    }
                }

            Button("Reset Crop") {
                effects.resetCrop()
            }
        } header: {
            Text("Crop")
        }
    }

    private func cropRow(_ title: String, key: String, pairedKey: String?) -> some View {
        let binding = Binding<Int>(
            get: { min(max(effects.int(key), 0), 1000) },
            set: { newValue in
                let clamped = min(max(newValue, 0), 1000)
                effects.setOption(.int(clamped), for: key)
                if let pairedKey {
                    effects.setOption(.int(clamped), for: pairedKey)
                }
            }
        )
        return Stepper(value: binding, in: 0...1000, step: 2) {
            LabeledContent(title) {
                Text("\(binding.wrappedValue) px")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Geometry

    private var transformEnabled: Bool { effects.bool("transform") }
    private var puzzleEnabled: Bool { effects.bool("puzzle") }
    private var cloneEnabled: Bool { effects.bool("clone") }
    private var wallEnabled: Bool { effects.bool("wall") }

    private var geometrySection: some View {
        Section {
            Toggle("Transform", isOn: effects.bindingBool("transform"))
            Picker("Operation", selection: effects.bindingString("transform-type", default: "90")) {
                ForEach(Self.transformOptions, id: \.id) { option in
                    Text(option.title).tag(option.id)
                }
            }
            .disabled(!transformEnabled)

            Toggle("Magnification / Zoom", isOn: effects.bindingBool("magnify"))

            Toggle("Puzzle game", isOn: effects.bindingBool("puzzle"))
            if puzzleEnabled {
                Stepper(value: effects.bindingInt("puzzle-rows", default: 4, in: 2...16), in: 2...16) {
                    LabeledContent("Rows") {
                        Text("\(effects.int("puzzle-rows", default: 4))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Stepper(value: effects.bindingInt("puzzle-cols", default: 4, in: 2...16), in: 2...16) {
                    LabeledContent("Columns") {
                        Text("\(effects.int("puzzle-cols", default: 4))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }

            // Clone and Wall splitters are mutually exclusive in VLCVideoEffectsWindowController.
            Toggle("Clone", isOn: Binding(
                get: { cloneEnabled },
                set: { on in
                    if on && wallEnabled {
                        effects.setOption(.bool(false), for: "wall")
                    }
                    effects.setOption(.bool(on), for: "clone")
                }
            ))
            if cloneEnabled {
                Stepper(value: effects.bindingInt("clone-count", default: 2, in: 2...20), in: 2...20) {
                    LabeledContent("Number of clones") {
                        Text("\(effects.int("clone-count", default: 2))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }

            Toggle("Wall", isOn: Binding(
                get: { wallEnabled },
                set: { on in
                    if on && cloneEnabled {
                        effects.setOption(.bool(false), for: "clone")
                    }
                    effects.setOption(.bool(on), for: "wall")
                }
            ))
            if wallEnabled {
                Stepper(value: effects.bindingInt("wall-rows", default: 3, in: 1...15), in: 1...15) {
                    LabeledContent("Rows") {
                        Text("\(effects.int("wall-rows", default: 3))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Stepper(value: effects.bindingInt("wall-cols", default: 3, in: 1...15), in: 1...15) {
                    LabeledContent("Columns") {
                        Text("\(effects.int("wall-cols", default: 3))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Geometry")
        }
    }

    // MARK: - Color

    private var thresholdEnabled: Bool { effects.bool("colorthres") }
    private var sepiaEnabled: Bool { effects.bool("sepia") }
    private var gradientEnabled: Bool { effects.bool("gradient") }
    private var extractEnabled: Bool { effects.bool("extract") }
    private var posterizeEnabled: Bool { effects.bool("posterize") }
    private var motionBlurEnabled: Bool { effects.bool("motionblur") }

    private var colorSection: some View {
        Section {
            Toggle("Color threshold", isOn: effects.bindingBool("colorthres"))
            if thresholdEnabled {
                ColorPicker("Color", selection: rgbColorBinding("colorthres-color", defaultRGB: 0xFF0000), supportsOpacity: false)
                EffectSliderRow(
                    title: "Saturation",
                    value: Binding(
                        get: { Double(min(max(effects.int("colorthres-saturationthres", default: 20), 0), 100)) },
                        set: { effects.setOption(.int(Int($0.rounded())), for: "colorthres-saturationthres") }
                    ),
                    range: 0...100,
                    step: 1,
                    formattedValue: "\(effects.int("colorthres-saturationthres", default: 20))"
                )
                EffectSliderRow(
                    title: "Similarity",
                    value: Binding(
                        get: { Double(min(max(effects.int("colorthres-similaritythres", default: 15), 0), 100)) },
                        set: { effects.setOption(.int(Int($0.rounded())), for: "colorthres-similaritythres") }
                    ),
                    range: 0...100,
                    step: 1,
                    formattedValue: "\(effects.int("colorthres-similaritythres", default: 15))"
                )
            }

            Toggle("Sepia", isOn: effects.bindingBool("sepia"))
            if sepiaEnabled {
                EffectSliderRow(
                    title: "Intensity",
                    value: Binding(
                        get: { Double(min(max(effects.int("sepia-intensity", default: 120), 0), 255)) },
                        set: { effects.setOption(.int(Int($0.rounded())), for: "sepia-intensity") }
                    ),
                    range: 0...255,
                    step: 1,
                    formattedValue: "\(effects.int("sepia-intensity", default: 120))"
                )
            }

            Toggle("Gradient", isOn: effects.bindingBool("gradient"))
            if gradientEnabled {
                Picker("Mode", selection: effects.bindingString("gradient-mode", default: "gradient")) {
                    ForEach(Self.gradientModes, id: \.id) { mode in
                        Text(mode.title).tag(mode.id)
                    }
                }
                Toggle("Color", isOn: effects.bindingBool("gradient-color", default: true))
                Toggle("Cartoon", isOn: effects.bindingBool("gradient-cartoon"))
            }

            Toggle("Color extraction", isOn: effects.bindingBool("extract"))
            if extractEnabled {
                ColorPicker("Color", selection: rgbColorBinding("extract-component", defaultRGB: 0xFF0000), supportsOpacity: false)
            }

            Toggle("Invert colors", isOn: effects.bindingBool("invert"))

            Toggle("Posterize", isOn: effects.bindingBool("posterize"))
            if posterizeEnabled {
                Stepper(value: effects.bindingInt("posterize-level", default: 6, in: 2...256), in: 2...256) {
                    LabeledContent("Posterize level") {
                        Text("\(effects.int("posterize-level", default: 6))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }

            Toggle("Motion blur", isOn: effects.bindingBool("motionblur"))
            if motionBlurEnabled {
                EffectSliderRow(
                    title: "Factor",
                    value: Binding(
                        get: { Double(min(max(effects.int("blur-factor", default: 80), 1), 127)) },
                        set: { effects.setOption(.int(Int($0.rounded())), for: "blur-factor") }
                    ),
                    range: 1...127,
                    step: 1,
                    formattedValue: "\(effects.int("blur-factor", default: 80))"
                )
            }

            Toggle("Motion detect", isOn: effects.bindingBool("motiondetect"))
            Toggle("Water effect", isOn: effects.bindingBool("ripple"))
            Toggle("Waves", isOn: effects.bindingBool("wave"))
            Toggle("Psychedelic", isOn: effects.bindingBool("psychedelic"))
        } header: {
            Text("Color")
        }
    }

    // MARK: - Overlays & Miscellaneous

    private var addTextEnabled: Bool { effects.bool("marq") }
    private var addLogoEnabled: Bool { effects.bool("logo") }

    private var overlaysSection: some View {
        Section {
            Toggle("Add text", isOn: effects.bindingBool("marq"))
            if addTextEnabled {
                TextField("Overlay text", text: effects.bindingString("marq-marquee", default: "MacLC"))
                Picker("Position", selection: effects.bindingInt("marq-position", default: 0)) {
                    ForEach(Self.overlayPositions, id: \.tag) { pos in
                        Text(pos.title).tag(pos.tag)
                    }
                }
            }

            Toggle("Add logo", isOn: effects.bindingBool("logo"))
            if addLogoEnabled {
                HStack {
                    TextField("Logo image path", text: effects.bindingString("logo-file"))
                    Button("Choose…") { pickingLogoFile = true }
                }
                Picker("Position", selection: effects.bindingInt("logo-position", default: 0)) {
                    ForEach(Self.overlayPositions, id: \.tag) { pos in
                        Text(pos.title).tag(pos.tag)
                    }
                }
                EffectSliderRow(
                    title: "Opacity",
                    value: Binding(
                        get: { Double(min(max(effects.int("logo-opacity", default: 255), 0), 255)) },
                        set: { effects.setOption(.int(Int($0.rounded())), for: "logo-opacity") }
                    ),
                    range: 0...255,
                    step: 1,
                    formattedValue: "\(Int((Double(effects.int("logo-opacity", default: 255)) / 255.0 * 100).rounded()))%"
                )
            }

            Toggle("Anaglyph 3D", isOn: effects.bindingBool("anaglyph"))
        } header: {
            Text("Overlays")
        }
    }

    // MARK: - Profiles

    private var profilesSection: some View {
        Section {
            Picker("Profile", selection: Binding(
                get: { effects.selectedVideoProfileID },
                set: { applyVideoProfile(id: $0) }
            )) {
                Text("Default").tag(EffectProfile.defaultID)
                ForEach(effects.videoProfiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }

            Button("Duplicate Current Profile…") {
                newProfileName = ""
                showSaveProfileAlert = true
            }

            if !effects.videoProfiles.isEmpty {
                Button("Remove Profile…") {
                    showRemoveProfileDialog = true
                }
            }

            Toggle("Apply profile at next launch",
                   isOn: effects.bindingBool("video-effect-apply-on-startup"))
        } header: {
            Text("Profiles")
        }
    }

    // MARK: - Helpers

    private func rgbColorBinding(_ key: String, defaultRGB: Int) -> Binding<Color> {
        Binding(
            get: {
                let rgb = effects.int(key, default: defaultRGB)
                let r = Double((rgb >> 16) & 0xFF) / 255.0
                let g = Double((rgb >> 8) & 0xFF) / 255.0
                let b = Double(rgb & 0xFF) / 255.0
                return Color(.sRGB, red: r, green: g, blue: b)
            },
            set: { newColor in
                let resolved = newColor.resolve(in: environment)
                let r = Int((min(max(resolved.red, 0), 1) * 255).rounded())
                let g = Int((min(max(resolved.green, 0), 1) * 255).rounded())
                let b = Int((min(max(resolved.blue, 0), 1) * 255).rounded())
                effects.setOption(.int((r << 16) | (g << 8) | b), for: key)
            }
        )
    }

    private func saveVideoProfile() {
        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != "Default",
              !effects.videoProfiles.contains(where: { $0.name == trimmed }) else {
            duplicateNameError = true
            return
        }
        var snapshot: [String: SettingValue] = [:]
        for key in EffectsDefaults.videoOptionKeys {
            if let v = effects.option(key) {
                snapshot[key] = v
            }
        }
        let profile = EffectProfile(name: trimmed, options: snapshot, videoAdjust: player.videoAdjust)
        effects.videoProfiles.append(profile)
        effects.selectedVideoProfileID = profile.id
        newProfileName = ""
    }

    private func applyVideoProfile(id: String) {
        effects.selectedVideoProfileID = id
        if id == EffectProfile.defaultID {
            for key in EffectsDefaults.videoOptionKeys {
                let fallback: SettingValue = key.contains("-") ? (EffectsDefaults.all[key] ?? .int(0)) : .bool(false)
                effects.setOption(EffectsDefaults.all[key] ?? fallback, for: key)
            }
            player.setVideoAdjust(nil)
            return
        }
        guard let profile = effects.videoProfiles.first(where: { $0.id == id }) else { return }
        for key in EffectsDefaults.videoOptionKeys {
            let fallback: SettingValue = EffectsDefaults.all[key] ?? .bool(false)
            effects.setOption(profile.options[key] ?? fallback, for: key)
        }
        player.setVideoAdjust(profile.videoAdjust)
    }

    private func removeVideoProfile(_ profile: EffectProfile) {
        effects.videoProfiles.removeAll { $0.id == profile.id }
        if effects.selectedVideoProfileID == profile.id {
            applyVideoProfile(id: EffectProfile.defaultID)
        }
    }
}

#Preview("Video Effects") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCVideoEffectsView()
            .navigationTitle("Video Effects")
    }
    .maclcEnvironment(app)
    .environment(EffectsStore(backend: MacLCDemoBackend()))
}
