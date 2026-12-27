/*****************************************************************************
 * MacLCSubtitleOptionsView.swift: subtitle placement, alignment and look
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

import SwiftUI

public struct MacLCSubtitleOptionsView: View {
    @Environment(PlayerStore.self) private var player

    private static let colors: [(name: String, value: Int)] = [
        ("White", 0xFFFFFF),
        ("Yellow", 0xFFFF00),
        ("Cyan", 0x00FFFF),
        ("Green", 0x00FF00),
        ("Gray", 0xC0C0C0),
    ]

    private static let outlines: [(name: String, value: Int)] = [
        ("None", 0),
        ("Thin", 2),
        ("Normal", 4),
        ("Thick", 6),
    ]

    public init() {}

    public var body: some View {
        let style = player.subtitleStyle
        let backgroundPercent = Int((Double(style.backgroundOpacity) / 255.0 * 100.0).rounded())

        Form {
            Section("First Subtitle") {
                Picker("Position", selection: styleBinding(\.primaryAtTop)) {
                    Text("Bottom").tag(false)
                    Text("Top").tag(true)
                }
                EffectSliderRow(
                    title: style.primaryAtTop ? "Top Inset" : "Height",
                    value: intSliderBinding(\.primaryMargin, in: 0...300),
                    range: 0...300,
                    step: 10,
                    formattedValue: "\(style.primaryMargin) px"
                )
            }

            Section("Second Subtitle") {
                Picker("Position", selection: styleBinding(\.secondaryAlignment)) {
                    ForEach(SubtitleAlignment.allCases, id: \.self) { alignment in
                        Text(alignment.label).tag(alignment)
                    }
                }

                EffectSliderRow(
                    title: "Height",
                    value: intSliderBinding(\.secondaryMargin, in: 0...300),
                    range: 0...300,
                    formattedValue: "\(style.secondaryMargin) px"
                )
            }

            Section("Look") {
                EffectSliderRow(
                    title: "Size",
                    value: intSliderBinding(\.textScale, in: 50...300),
                    range: 50...300,
                    formattedValue: "\(style.textScale)%"
                )

                Picker("Color", selection: styleBinding(\.color)) {
                    ForEach(Self.colors, id: \.value) { option in
                        Text(option.name).tag(option.value)
                    }
                }

                Picker("Outline", selection: styleBinding(\.outline)) {
                    ForEach(Self.outlines, id: \.value) { option in
                        Text(option.name).tag(option.value)
                    }
                }

                EffectSliderRow(
                    title: "Background",
                    value: intSliderBinding(\.backgroundOpacity, in: 0...255),
                    range: 0...255,
                    formattedValue: "\(backgroundPercent)%"
                )
            }

            Section {
                Button("Reset") {
                    player.setSubtitleStyle(SubtitleStyle())
                }
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 340, height: 480)
        #endif
    }

    private func styleBinding<T>(_ keyPath: WritableKeyPath<SubtitleStyle, T>) -> Binding<T> {
        Binding(
            get: { player.subtitleStyle[keyPath: keyPath] },
            set: { newValue in
                var style = player.subtitleStyle
                style[keyPath: keyPath] = newValue
                player.setSubtitleStyle(style)
            }
        )
    }

    private func intSliderBinding(_ keyPath: WritableKeyPath<SubtitleStyle, Int>,
                                  in range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { min(max(Double(player.subtitleStyle[keyPath: keyPath]), range.lowerBound), range.upperBound) },
            set: { newValue in
                var style = player.subtitleStyle
                style[keyPath: keyPath] = Int(newValue.rounded())
                player.setSubtitleStyle(style)
            }
        )
    }
}

#Preview("Subtitle Options") {
    let app = MacLCDemoBackend.makeApp()
    MacLCSubtitleOptionsView()
        .maclcEnvironment(app)
}
