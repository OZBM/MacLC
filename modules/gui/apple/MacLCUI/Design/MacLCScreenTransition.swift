/*****************************************************************************
 * MacLCScreenTransition.swift: screen entrance animation and back button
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

/* Every screen fades and settles in each time it appears (a sidebar section,
 * a pushed page, the page shown again after Back); with Reduce Motion it only
 * fades. Pushed pages get a Back button on the Mac, where the shell window
 * (an NSHostingController, not a WindowGroup) shows no system one; iOS and
 * visionOS draw their own. */

import SwiftUI

private struct MacLCEntranceFrame {
    var opacity = 1.0
    var scale = 1.0
    var offsetX = 0.0
    var offsetY = 0.0
}

private struct MacLCScreenEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appearances = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: MacLCEntranceFrame(), trigger: appearances) { view, frame in
                view.opacity(frame.opacity).scaleEffect(frame.scale).offset(y: frame.offsetY)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(reduceMotion ? 0.45 : 0.55)
                    CubicKeyframe(1, duration: 0.13)
                }
                KeyframeTrack(\.scale) {
                    MoveKeyframe(reduceMotion ? 1 : 0.992)
                    SpringKeyframe(1, duration: 0.20, spring: .snappy(duration: 0.20, extraBounce: 0))
                }
                KeyframeTrack(\.offsetY) {
                    MoveKeyframe(reduceMotion ? 0 : 5)
                    SpringKeyframe(0, duration: 0.20, spring: .snappy(duration: 0.20, extraBounce: 0))
                }
            }
            .onAppear { appearances += 1 }
    }
}

private struct MacLCPushedEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appearances = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: MacLCEntranceFrame(), trigger: appearances) { view, frame in
                view.opacity(frame.opacity).scaleEffect(frame.scale).offset(x: frame.offsetX)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0.45)
                    CubicKeyframe(1, duration: 0.14)
                }
                KeyframeTrack(\.scale) {
                    MoveKeyframe(reduceMotion ? 1 : 0.992)
                    SpringKeyframe(1, duration: 0.22, spring: .snappy(duration: 0.22, extraBounce: 0))
                }
                KeyframeTrack(\.offsetX) {
                    MoveKeyframe(reduceMotion ? 0 : 8)
                    SpringKeyframe(0, duration: 0.22, spring: .snappy(duration: 0.22, extraBounce: 0))
                }
            }
            .onAppear { appearances += 1 }
    }
}

private struct MacLCTabContentTransition<ID: Equatable & Sendable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: ID

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: MacLCEntranceFrame(), trigger: trigger) { view, frame in
                view.opacity(frame.opacity).scaleEffect(frame.scale).offset(y: frame.offsetY)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0.6)
                    CubicKeyframe(1, duration: 0.11)
                }
                KeyframeTrack(\.scale) {
                    MoveKeyframe(reduceMotion ? 1 : 0.995)
                    SpringKeyframe(1, duration: 0.18, spring: .snappy(duration: 0.18, extraBounce: 0))
                }
                KeyframeTrack(\.offsetY) {
                    MoveKeyframe(reduceMotion ? 0 : 3)
                    SpringKeyframe(0, duration: 0.18, spring: .snappy(duration: 0.18, extraBounce: 0))
                }
            }
    }
}

private struct MacLCPushedScreen: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .modifier(MacLCPushedEntrance())
            #if os(macOS)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back")
                }
            }
            #endif
    }
}

extension View {
    /// Fades and settles the screen in each time it appears.
    public func maclcScreenEntrance() -> some View {
        modifier(MacLCScreenEntrance())
    }

    /// Crisp spring settle when switching between internal tabs or panes.
    public func maclcTabContent<ID: Equatable & Sendable>(id: ID) -> some View {
        modifier(MacLCTabContentTransition(trigger: id))
    }

    /// For a page pushed in a NavigationStack: the entrance, and Back (⌘[) on the Mac.
    public func maclcPushedScreen() -> some View {
        modifier(MacLCPushedScreen())
    }
}
