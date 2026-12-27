/*****************************************************************************
 * MacLCWelcomeView.swift: first-run library folder setup sheet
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

/* First-run sheet asking where MacLC keeps movies and TV shows. Cannot be
 * dismissed until the user chooses a folder or accepts the default location. */

import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if !os(macOS)
import UIKit
#endif

public struct MacLCWelcomeView: View {
    @Environment(LibraryStore.self) private var library: LibraryStore?
    @Environment(\.dismiss) private var dismiss
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var isChoosingFolder = false
    @State private var errorMessage: String?

    public init() {}

    private var horizontalPadding: CGFloat {
        #if os(macOS)
        return 28
        #else
        return horizontalSizeClass == .compact ? 16 : 28
        #endif
    }

    private var defaultLocationTitle: String {
        #if os(macOS)
        return String(localized: "Use Movies › MacLC")
        #elseif os(visionOS)
        return "Use On My \(UIDevice.current.model)"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad
            ? "Use On My iPad"
            : "Use On My iPhone"
        #endif
    }

    private var defaultLocationURL: URL {
        #if os(macOS)
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL.homeDirectory.appending(path: "Movies", directoryHint: .isDirectory)
        return movies.appending(path: "MacLC", directoryHint: .isDirectory)
        #else
        return URL.documentsDirectory.appending(path: "Library", directoryHint: .isDirectory)
        #endif
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "play.tv")
                        .font(.system(size: 52, weight: .regular))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    Text("Welcome to MacLC")
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    Text("Choose a folder for your movies and shows. Everything you watch from your add-ons is saved there and sorted for you.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                treePreview

                MacLCGlassGroup(spacing: 12) {
                    VStack(spacing: 10) {
                        Button {
                            isChoosingFolder = true
                        } label: {
                            Text("Choose Folder…")
                                .frame(maxWidth: .infinity)
                        }
                        .maclcGlassButton(prominent: true)
                        .controlSize(.large)

                        Button {
                            selectFolder(defaultLocationURL)
                        } label: {
                            Text(defaultLocationTitle)
                                .frame(maxWidth: .infinity)
                        }
                        .maclcGlassButton()
                        .controlSize(.large)
                    }
                }
                .frame(maxWidth: 320)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 28)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 460, minHeight: 380)
        #endif
        .interactiveDismissDisabled()
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                selectFolder(url)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert(
            "Couldn’t Set Library Folder",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            if let errorMessage {
                Text(errorMessage)
            }
        }
    }

    private var treePreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            folderPathRow(["Movies", "Interstellar (2014)"])
            Divider()
            folderPathRow(["TV Shows", "Severance", "Season 01"])
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MacLCMetrics.corner, style: .continuous))
    }

    private func folderPathRow(_ components: [String]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(components.enumerated()), id: \.offset) { index, component in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    folderChip(component)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(components.enumerated()), id: \.offset) { index, component in
                    folderChip(component)
                        .padding(.leading, CGFloat(index) * 14)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(components.joined(separator: ", "))
    }

    private func folderChip(_ name: String) -> some View {
        Label(name, systemImage: "folder.fill")
            .font(.callout)
            .foregroundStyle(.primary)
            .lineLimit(1)
    }

    private func selectFolder(_ url: URL) {
        do {
            try MacLCLibraryLocation.shared.choose(url)
            library?.addFolder(url)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    /// Presents the first-run library location sheet while no root folder is chosen,
    /// unless `MACLC_SKIP_WELCOME=1` is set in the environment or launch arguments.
    public func maclcLibrarySetup() -> some View {
        modifier(MacLCLibrarySetupModifier())
    }
}

private struct MacLCLibrarySetupModifier: ViewModifier {
    private var location = MacLCLibraryLocation.shared

    private static var shouldSkipWelcome: Bool {
        let info = ProcessInfo.processInfo
        if info.environment["MACLC_SKIP_WELCOME"] == "1" {
            return true
        }
        return info.arguments.contains("MACLC_SKIP_WELCOME=1")
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { !Self.shouldSkipWelcome && location.needsSetup },
            set: { _ in }
        )
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented) {
            MacLCWelcomeView()
        }
    }
}

#Preview("Welcome") {
    let app = MacLCDemoBackend.makeApp()
    MacLCWelcomeView()
        .maclcEnvironment(app)
}
