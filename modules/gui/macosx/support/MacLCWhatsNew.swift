/*****************************************************************************
 * MacLCWhatsNew.swift: what a new version brings, shown once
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
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

import AppKit
import SwiftUI

private nonisolated struct WhatsNewItem: Identifiable, Sendable {
    let symbol: String
    let tint: NSColor
    let title: String
    let detail: String
    var id: String { title }
}

/// MacLC 2.6. The tiles are the sidebar's, so the sheet speaks its language.
private let whatsNewItems: [WhatsNewItem] = [
    WhatsNewItem(symbol: "bolt.fill", tint: .systemIndigo,
                 title: String(localized: "Instant tab switching"),
                 detail: String(localized: "Switching between sidebar sections, Watch shelves, YouTube feeds and library tabs is faster, cached on frame one, and glides in with snappy springs.")),
    WhatsNewItem(symbol: "sparkles.rectangle.stack.fill", tint: .systemTeal,
                 title: String(localized: "Deeper Liquid Glass"),
                 detail: String(localized: "Morphing Liquid Glass tab bars, interactive mini player and floating controls across About, Effects, Media Information, Play Queue, Watch and YouTube.")),
    WhatsNewItem(symbol: "wrench.and.screwdriver.fill", tint: .systemGreen,
                 title: String(localized: "Stability and bug fixes"),
                 detail: String(localized: "Fixes fullscreen exit and quit crashes, saves your custom equalizer and effects profiles across launches, and improves Browse bookmarks, TV seasons and Convert.")),
    WhatsNewItem(symbol: "heart.fill", tint: .systemPink,
                 title: String(localized: "Support MacLC"),
                 detail: String(localized: "Support development through Buy Me a Coffee or GitHub Sponsors and follow what gifts unlock.")),
]

private struct WhatsNewSheet: View {
    let version: String
    let close: () -> Void
    let support: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .accessibilityHidden(true)
                Text("What’s New in MacLC \(version)")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(whatsNewItems.enumerated()), id: \.element.id) { index, item in
                    HStack(alignment: .top, spacing: 14) {
                        Image(nsImage: MacLCGlyphTile(item.symbol, item.tint, 34, nil))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.headline)
                            Text(item.detail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .opacity(index < shown ? 1 : 0)
                    .offset(y: index < shown || reduceMotion ? 0 : 8)
                }
            }
            MacLCGlassGroup(spacing: 12) {
                HStack {
                    Button("Support MacLC…", action: support)
                        .controlSize(.large)
                        .maclcGlassButton()
                    Spacer()
                    Button("Continue", action: close)
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                        .maclcGlassButton(prominent: true)
                }
            }
        }
        .padding(32)
        .frame(width: 520)
        .task {
            // The rows arrive one after the other, once.
            for index in whatsNewItems.indices {
                withAnimation(reduceMotion ? .easeOut(duration: 0.16)
                                           : .snappy(duration: 0.32)) {
                    shown = index + 1
                }
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(55)) }
            }
        }
    }
}

@objc(MacLCWhatsNew)
final class WhatsNewCenter: NSObject {
    private static let shownKey = "MacLCWhatsNewShownVersion"

    /// Shows the sheet on `window` once per version that has one (2.6), or
    /// whenever MACLC_WHATS_NEW=1. Answers whether it showed.
    @discardableResult
    @objc static func presentIfNeeded(in window: NSWindow?) -> Bool {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let forced = ProcessInfo.processInfo.environment["MACLC_WHATS_NEW"] == "1"
        guard let window, forced || (version.hasPrefix("2.6")
              && UserDefaults.standard.string(forKey: shownKey) != version) else { return false }
        UserDefaults.standard.set(version, forKey: shownKey)

        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView],
                            backing: .buffered, defer: true)
        var openSupportAfterDismiss = false
        let close: () -> Void = { [weak panel, weak window] in
            guard let panel else { return }
            window?.endSheet(panel)
        }
        panel.contentViewController = NSHostingController(rootView: WhatsNewSheet(
            version: version.isEmpty ? "2.6" : version,
            close: close,
            support: {
                openSupportAfterDismiss = true
                close()
            }))
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        window.beginSheet(panel) { [weak window] _ in
            if openSupportAfterDismiss {
                SupportCenter.presentSheet(in: window, completion: nil)
            }
        }
        return true
    }
}
