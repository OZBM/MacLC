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

/// MacLC 2.0. The tiles are the sidebar's, so the sheet speaks its language.
private let whatsNew2: [WhatsNewItem] = [
    WhatsNewItem(symbol: "square.grid.2x2.fill", tint: .systemIndigo,
                 title: "A sidebar in colour",
                 detail: "Every section has its own tile, and the same thing has the same colour everywhere: films in purple, TV in teal, YouTube in red."),
    WhatsNewItem(symbol: "play.rectangle.on.rectangle.fill", tint: .systemOrange,
                 title: "Timeline previews",
                 detail: "Hover the timeline to see the scene before you jump, for every video on your Mac."),
    WhatsNewItem(symbol: "play.tv.fill", tint: .systemTeal,
                 title: "Watch, rebuilt",
                 detail: "Home, Movies, TV Shows and title pages are rebuilt in SwiftUI, and scrolling keeps up with ProMotion displays."),
    WhatsNewItem(symbol: "bolt.fill", tint: .systemGreen,
                 title: "Steadier playback",
                 detail: "Films opened from the Finder start sooner, the controls no longer redo their layout every second, and pausing Music or Spotify never holds up the picture."),
    WhatsNewItem(symbol: "heart.fill", tint: .systemPink,
                 title: "Support MacLC",
                 detail: "Give with PayPal without leaving the app, see what gifts unlock, and add a wish for what comes next."),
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
                ForEach(Array(whatsNew2.enumerated()), id: \.element.id) { index, item in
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
            HStack {
                Button("Support MacLC…", action: support)
                    .controlSize(.large)
                Spacer()
                Button("Continue", action: close)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .frame(width: 520)
        .task {
            // The rows arrive one after the other, once.
            for index in whatsNew2.indices {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2)
                                           : .spring(response: 0.45, dampingFraction: 0.85)) {
                    shown = index + 1
                }
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(70)) }
            }
        }
    }
}

@objc(MacLCWhatsNew)
final class WhatsNewCenter: NSObject {
    private static let shownKey = "MacLCWhatsNewShownVersion"

    /// Shows the sheet on `window` once per version that has one (2.0), or
    /// whenever MACLC_WHATS_NEW=1. Answers whether it showed.
    @discardableResult
    @objc static func presentIfNeeded(in window: NSWindow?) -> Bool {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let forced = ProcessInfo.processInfo.environment["MACLC_WHATS_NEW"] == "1"
        guard let window, forced || (version.hasPrefix("2.0")
              && UserDefaults.standard.string(forKey: shownKey) != version) else { return false }
        UserDefaults.standard.set(version, forKey: shownKey)

        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView],
                            backing: .buffered, defer: true)
        let close: () -> Void = { [weak panel, weak window] in
            guard let panel else { return }
            window?.endSheet(panel)
        }
        panel.contentViewController = NSHostingController(rootView: WhatsNewSheet(
            version: version.isEmpty ? "2.0" : version,
            close: close,
            support: {
                close()
                SupportCenter.presentSheet(in: window, completion: nil)
            }))
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        window.beginSheet(panel)
        return true
    }
}
