/*****************************************************************************
 * MacLCHomeHero.swift: home hero banner and quick actions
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

/* In the place of VLCLibraryHeroView (UI/VLCLibraryHeroView.xib),
 * MacLCHeroView, VLCLibraryHomeViewActionsView
 * (UI/VLCLibraryHomeViewActionsView.xib) and VLCLibraryHomeViewActionButtonCell.
 * Glass is used only on floating action buttons; artwork stays solid. */

import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Featured video banner at the top of Home with Resume/Play and Start over.
public struct MacLCHomeHeroView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public var item: MediaItem
    public var eyebrow: String

    public init(item: MediaItem, eyebrow: String) {
        self.item = item
        self.eyebrow = eyebrow
    }

    private var isInProgress: Bool {
        guard let progress = item.progress else { return false }
        return progress > 0.02 && progress < 0.95
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var heroHeight: CGFloat {
        isCompact ? 250 : 340
    }

    private var minArtworkHeight: CGFloat {
        isCompact ? 80 : 120
    }

    private var detailText: String {
        var parts: [String] = []
        if isInProgress, let duration = item.duration, let progress = item.progress {
            let remainingSeconds = max(0, duration.seconds * (1.0 - progress))
            let minutes = Int(ceil(remainingSeconds / 60.0))
            parts.append(minutes <= 1 ? "Less than a minute left" : "\(minutes) min left")
        } else if let duration = item.duration {
            parts.append(duration.clock)
        }
        if let subtitle = item.displaySubtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if let year = item.year {
            parts.append(String(year))
        }
        return parts.joined(separator: " · ")
    }

    public var body: some View {
        MacLCAsyncImage(url: item.artworkURL) { phase in
            let hasArtwork = phase.image != nil
            // Sizing scaffold reserves dedicated artwork room above the text
            // so the placeholder symbol can never collide with the title at
            // any width or text size, while keeping a consistent hero height.
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: minArtworkHeight)
                heroContent
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: heroHeight, alignment: .bottomLeading)
            .background {
                ZStack {
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle()
                            .fill(.quaternary)
                    }
                    // Bottom scrim keeps white text legible over any artwork or placeholder.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.38), location: 0.44),
                            .init(color: .black.opacity(0.8), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .allowsHitTesting(false)
            }
            .overlay {
                VStack(alignment: .leading, spacing: 0) {
                    if !hasArtwork {
                        Image(systemName: item.kind.symbol)
                            .font(.system(size: isCompact ? 34 : 44, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    } else {
                        Spacer(minLength: 0)
                    }
                    heroContent
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, MacLCMetrics.sideInset)
        .contextMenu { MacLCMediaMenu(items: [item]) }
        .accessibilityElement(children: .contain)
    }

    private var heroContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.8))

            Text(item.title)
                .font(isCompact ? .title.bold() : .largeTitle.bold())
                .foregroundStyle(.white)
                .lineLimit(2)

            if !detailText.isEmpty {
                Text(detailText)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }

            MacLCGlassGroup(spacing: 12) {
                HStack(spacing: 12) {
                    Button(action: play) {
                        Label(isInProgress ? "Resume" : "Play", systemImage: "play.fill")
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .maclcHitTarget()
                    }
                    .maclcGlassButton(prominent: true)

                    if isInProgress {
                        Button(action: startOver) {
                            Label("Start over", systemImage: "arrow.counterclockwise")
                                .lineLimit(1)
                                .padding(.horizontal, 4)
                                .maclcHitTarget()
                        }
                        .maclcGlassButton()
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, isCompact ? 16 : 24)
        .padding(.bottom, isCompact ? 16 : 24)
        .padding(.top, 8)
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func play() {
        app.play([item])
    }

    private func startOver() {
        app.library.markWatched(item, false)
        app.startOver(item)
    }
}

/// Quick-action tiles at the top of Home: Open file, Open URL, Browse, and
/// macOS-only disc/capture hooks.
public struct MacLCHomeActionsView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Closure placeholders for macOS-only VLCOpenWindowController panels;
    /// the macOS plugin wires these to intfOpenDisc / intfOpenCapture.
    public var onOpenDisc: (() -> Void)?
    public var onOpenCaptureDevice: (() -> Void)?

    @State private var showingFileImporter = false
    @State private var showingURLAlert = false
    @State private var streamURLString = ""
    @State private var macPanelAlertTitle: String?

    public init(onOpenDisc: (() -> Void)? = nil, onOpenCaptureDevice: (() -> Void)? = nil) {
        self.onOpenDisc = onOpenDisc
        self.onOpenCaptureDevice = onOpenCaptureDevice
    }

    private var columns: [GridItem] {
        #if os(iOS)
        let minimum: CGFloat = horizontalSizeClass == .compact ? 100 : 124
        #else
        let minimum: CGFloat = 124
        #endif
        return [GridItem(.adaptive(minimum: minimum, maximum: 220), spacing: 12)]
    }

    public var body: some View {
        MacLCGlassGroup(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 12) {
                actionButton("Open file", symbol: "internaldrive.fill") {
                    showingFileImporter = true
                }
                .keyboardShortcut("o", modifiers: .command)

                actionButton("Open URL", symbol: "network") {
                    streamURLString = ""
                    showingURLAlert = true
                }
                .keyboardShortcut("n", modifiers: .command)

                #if os(macOS)
                actionButton("Open disc", symbol: "opticaldisc.fill") {
                    if let onOpenDisc {
                        onOpenDisc()
                    } else {
                        macPanelAlertTitle = "Open disc"
                    }
                }

                actionButton("Open capture device", symbol: "camera.fill") {
                    if let onOpenCaptureDevice {
                        onOpenCaptureDevice()
                    } else {
                        macPanelAlertTitle = "Open capture device"
                    }
                }
                #endif

                actionButton("Browse", symbol: "folder.fill") {
                    app.section = .browse
                }
            }
            .padding(.horizontal, MacLCMetrics.sideInset)
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.audiovisualContent, .movie, .audio, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                openFiles(urls)
            }
        }
        .alert("Open URL", isPresented: $showingURLAlert) {
            TextField("https://example.com/stream", text: $streamURLString)
                .autocorrectionDisabled()
                #if !os(macOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
            Button("Play") { openStreamURL() }
                .disabled(parsedStreamURL == nil)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a network stream or media URL.")
        }
        .alert(
            macPanelAlertTitle ?? "",
            isPresented: Binding(
                get: { macPanelAlertTitle != nil },
                set: { if !$0 { macPanelAlertTitle = nil } }
            )
        ) {
            Button("OK", role: .cancel) { macPanelAlertTitle = nil }
        } message: {
            Text("Use the File menu to open a disc or capture device.")
        }
    }

    private func actionButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .frame(height: 26)
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .maclcHitTarget()
        }
        .maclcGlassButton()
        .maclcHover()
        .accessibilityLabel(title)
    }

    private var parsedStreamURL: URL? {
        let trimmed = streamURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil else { return nil }
        return url
    }

    private func openStreamURL() {
        guard let url = parsedStreamURL else { return }
        let title = url.host()?.nilIfEmpty ?? url.lastPathComponent.nilIfEmpty ?? url.absoluteString
        let item = MediaItem(
            id: url.absoluteString,
            title: title,
            subtitle: nil,
            url: url,
            kind: .stream
        )
        app.play([item])
    }

    private func openFiles(_ urls: [URL]) {
        let items = urls.map { url in
            let kind: MediaKind = if let type = UTType(filenameExtension: url.pathExtension),
                                     type.conforms(to: .audio) {
                .audio
            } else {
                .video
            }
            let title = url.deletingPathExtension().lastPathComponent.nilIfEmpty ?? url.lastPathComponent
            return MediaItem(
                id: url.absoluteString,
                title: title,
                subtitle: nil,
                url: url,
                kind: kind
            )
        }
        guard !items.isEmpty else { return }
        app.play(items)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

#Preview("Home Hero & Actions") {
    let app = MacLCDemoBackend.makeApp()
    NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacLCHomeActionsView()
                if let featured = app.library.videos.first(where: { ($0.progress ?? 0) > 0 }) {
                    MacLCHomeHeroView(item: featured, eyebrow: "Continue watching")
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Home")
    }
    .maclcEnvironment(app)
}
