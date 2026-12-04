/*****************************************************************************
 * MacLCSyncView.swift: audio and subtitle track synchronization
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

/* Replaces VLCTrackSynchronizationWindowController and UI/SyncTracks.xib.
 * Audio and subtitle delays go through PlayerStore.setAudioDelay and
 * setSubtitleDelay; subtitle speed (sub-fps) and duration factor
 * (subsdelay-factor / subsdelay) go through EffectsStore. */

import SwiftUI

public struct MacLCSyncView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(EffectsStore.self) private var effects

    public init() {}

    private var subtitleFPS: Double {
        min(max(effects.double("sub-fps", default: 1.0), 0), 100)
    }

    private var durationFactor: Double {
        min(max(effects.double("subsdelay-factor", default: 0.0), 0), 20)
    }

    public var body: some View {
        Form {
            Section {
                SyncControlRow(
                    title: "Audio track synchronization",
                    unit: "s",
                    value: Binding(
                        get: { min(max(player.audioDelay, -60), 60) },
                        set: { player.setAudioDelay(min(max($0, -60), 60)) }
                    ),
                    range: -60...60,
                    step: 0.5,
                    defaultValue: 0
                )
            } header: {
                Text("Audio and Video")
            } footer: {
                Text("A positive value means the audio is ahead of the video.")
            }

            Section {
                SyncControlRow(
                    title: "Subtitle track synchronization",
                    unit: "s",
                    value: Binding(
                        get: { min(max(player.subtitleDelay, -60), 60) },
                        set: { player.setSubtitleDelay(min(max($0, -60), 60)) }
                    ),
                    range: -60...60,
                    step: 0.5,
                    defaultValue: 0
                )

                SyncControlRow(
                    title: "Subtitle speed",
                    unit: "fps",
                    value: Binding(
                        get: { subtitleFPS },
                        set: { effects.setOption(.double(min(max($0, 0), 100)), for: "sub-fps") }
                    ),
                    range: 0...100,
                    step: 0.2,
                    defaultValue: 1.0
                )

                SyncControlRow(
                    title: "Subtitle duration factor",
                    unit: "",
                    value: Binding(
                        get: { durationFactor },
                        set: { newValue in
                            let clamped = min(max(newValue, 0), 20)
                            effects.setOption(.double(clamped), for: "subsdelay-factor")
                            effects.setOption(.bool(clamped > 0), for: "subsdelay")
                        }
                    ),
                    range: 0...20,
                    step: 0.2,
                    defaultValue: 0.0
                )
            } header: {
                Text("Subtitles and Video")
            } footer: {
                Text("A positive synchronization value means the subtitles are ahead of the video. Set duration factor to 0 to disable.")
            }

            Section {
                Button("Reset All Synchronization") {
                    resetAll()
                }
            }
        }
        .formStyle(.grouped)
    }

    private func resetAll() {
        player.setAudioDelay(0)
        player.setSubtitleDelay(0)
        effects.setOption(.double(1.0), for: "sub-fps")
        effects.setOption(.double(0.0), for: "subsdelay-factor")
        effects.setOption(.bool(false), for: "subsdelay")
    }
}

private struct SyncControlRow: View {
    var title: String
    var unit: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var defaultValue: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                TextField(title, value: $value, format: .number.precision(.fractionLength(0...3)))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 72)
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    .accessibilityLabel(title)
                if !unit.isEmpty {
                    Text(unit)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 8) {
                Stepper(
                    value: $value,
                    in: range,
                    step: step
                ) {
                    Text(formattedValue)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if abs(value - defaultValue) > 0.0005 {
                    Button {
                        value = defaultValue
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .maclcHitTarget()
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Reset \(title)")
                }
            }
        }
    }

    private var formattedValue: String {
        unit.isEmpty
            ? String(format: "%.3f", value)
            : String(format: "%.3f %@", value, unit)
    }
}

#Preview("Track Synchronization") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCSyncView()
            .navigationTitle("Track Synchronization")
    }
    .maclcEnvironment(app)
    .environment(EffectsStore(backend: MacLCDemoBackend()))
}
