/*****************************************************************************
 * MacLCAboutView.swift: About MacLC panel with credits, authors and licence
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

/* Replaces windows/VLCAboutWindowController.h/.m and UI/About.xib. Shows the
 * MacLC app identity, version, developer links, open-source credits, authors
 * and GNU licence text in a sheet or utility window across all Apple
 * platforms. */

import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Model

/// Version, legal notices and links displayed by MacLCAboutView.
public struct MacLCAboutInfo: Hashable, Sendable {
    public var appName: String
    public var version: String
    public var build: String?
    public var developer: String
    public var copyright: String
    public var websiteURL: URL
    public var licenceURL: URL
    public var creditsText: String
    public var authorsText: String
    public var licenceText: String

    public init(
        appName: String = "MacLC",
        version: String,
        build: String? = nil,
        developer: String = "Hazen Studio",
        copyright: String = "Copyright © 2026 Hazen Studio",
        websiteURL: URL = URL(string: "https://www.hazenstudio.com")!,
        licenceURL: URL = URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html")!,
        creditsText: String = MacLCAboutInfo.defaultCredits,
        authorsText: String = MacLCAboutInfo.defaultAuthors,
        licenceText: String = MacLCAboutInfo.defaultLicence
    ) {
        self.appName = appName
        self.version = version
        self.build = build
        self.developer = developer
        self.copyright = copyright
        self.websiteURL = websiteURL
        self.licenceURL = licenceURL
        self.creditsText = creditsText
        self.authorsText = authorsText
        self.licenceText = licenceText
    }

    public static var current: MacLCAboutInfo {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String
        let copyright = info?["NSHumanReadableCopyright"] as? String ?? "Copyright © 2026 Hazen Studio"
        // The full notices, when the app bundles COPYING, AUTHORS and THANKS.
        func text(_ name: String) -> String? {
            Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        return MacLCAboutInfo(version: version, build: build, copyright: copyright,
                              creditsText: text("THANKS") ?? defaultCredits,
                              authorsText: text("AUTHORS") ?? defaultAuthors,
                              licenceText: text("COPYING") ?? defaultLicence)
    }

    public static let defaultCredits = """
        MacLC includes open source media codecs, demuxers, filters and libraries \
        contributed by communities around the world.

        Some MacLC plugins use external libraries including FFmpeg, libass, \
        libdav1d, libopus, FreeType, HarfBuzz, libplacebo, and Live555 under their \
        respective open source licences.
        """

    public static let defaultAuthors = """
        MacLC is developed by Hazen Studio and built on the work of hundreds of \
        open source contributors across media decoding, audio processing, subtitle \
        rendering and Apple platform engineering.
        """

    public static let defaultLicence = """
        Copyright © 2026 Hazen Studio
        Portions copyright © the open source contributors listed under Authors and Credits.

        This program is free software; you can redistribute it and/or modify it \
        under the terms of the GNU General Public License as published by \
        the Free Software Foundation; either version 2 of the License, or \
        (at your option) any later version.

        This program is distributed in the hope that it will be useful, \
        but WITHOUT ANY WARRANTY; without even the implied warranty of \
        MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU \
        General Public License for more details.

        You should have received a copy of the GNU General Public License \
        along with this program; if not, write to the Free Software Foundation, \
        Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
        """
}

// MARK: - View

public struct MacLCAboutView: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case credits = "Credits"
        case authors = "Authors"
        case licence = "Licence"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss

    var info: MacLCAboutInfo
    @State private var selectedTab: SectionTab = .overview
    @State private var copiedText = false

    public init(info: MacLCAboutInfo = .current) {
        self.info = info
    }

    private var versionLabel: String {
        if let build = info.build, !build.isEmpty, build != info.version {
            return String(localized: "Version \(info.version) (\(build))")
        }
        return String(localized: "Version \(info.version)")
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, MacLCMetrics.sideInset)
                .padding(.top, 20)
                .padding(.bottom, 12)

            MacLCGlassTabBar(
                items: SectionTab.allCases.map { .init(value: $0, title: $0.rawValue) },
                selection: $selectedTab
            )
            .padding(.horizontal, MacLCMetrics.sideInset)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                Group {
                    switch selectedTab {
                    case .overview:
                        overviewContent
                    case .credits:
                        documentContent(info.creditsText)
                    case .authors:
                        documentContent(info.authorsText)
                    case .licence:
                        documentContent(info.licenceText)
                    }
                }
                .padding(MacLCMetrics.sideInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(selectedTab)  // each tab opens at its top
            .maclcTabContent(id: selectedTab)
        }
        .navigationTitle("About \(info.appName)")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            if selectedTab != .overview {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyActiveDocument()
                    } label: {
                        Label(copiedText ? "Copied" : "Copy", systemImage: copiedText ? "checkmark" : "doc.on.doc")
                    }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                }
            }
        }
        .onChange(of: selectedTab) { _, _ in
            copiedText = false
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 480, minHeight: 380, idealHeight: 460)
        #endif
    }

    private var header: some View {
        VStack(spacing: 8) {
            appBadge
            Text(info.appName)
                .font(.title.bold())
            Text(versionLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var appBadge: some View {
        #if os(macOS)
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .scaledToFit()
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
        #else
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.accentColor.gradient)
            Image(systemName: "play.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 72, height: 72)
        .accessibilityHidden(true)
        #endif
    }

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(info.appName) is a free and open source media player developed by \(info.developer).")
                .font(.body)

            Text("\(info.appName) plays local files, network streams and HDR video cleanly across macOS, iPadOS, iOS and visionOS.")
                .font(.callout)
                .foregroundStyle(.secondary)

            MacLCGlassGroup(spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Link(destination: URL(string: "https://buymeacoffee.com/ozakbm")!) {
                        Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .maclcGlassButton(prominent: true)
                    .tint(.pink)

                    Link(destination: URL(string: "https://github.com/sponsors/OZBM")!) {
                        Label("Sponsor on GitHub", systemImage: "heart.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .maclcGlassButton()

                    Link(destination: info.websiteURL) {
                        Label("Visit hazenstudio.com", systemImage: "globe")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .maclcGlassButton()

                    Link(destination: info.licenceURL) {
                        Label("Read the GNU GPL licence", systemImage: "doc.text")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .maclcGlassButton()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Developed by \(info.developer)")
                    .font(.footnote.weight(.medium))
                Text(info.copyright)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func documentContent(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copyActiveDocument() {
        let text: String = switch selectedTab {
        case .overview: "\(info.appName) \(versionLabel)"
        case .credits: info.creditsText
        case .authors: info.authorsText
        case .licence: info.licenceText
        }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
        copiedText = true
    }
}

#Preview("About MacLC") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        MacLCAboutView()
    }
    .maclcEnvironment(app)
}
