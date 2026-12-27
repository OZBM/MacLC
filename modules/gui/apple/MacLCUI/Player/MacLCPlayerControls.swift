/*****************************************************************************
 * MacLCPlayerControls.swift: glass transport, scrubber and track menus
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

/* The player's chrome, in the place of VLCMainVideoViewController's
 * controls bar, VLCPlaybackProgressSlider, the audio/subtitle track menus
 * and the playback-rate popover: a top bar (close, title, menus), a centre
 * transport and a bottom glass bar with the scrubber. Also the mini player
 * of the shell (VLCLibraryWindow's Now Playing bar). */

import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension MediaItem {
    /// Human-readable subtitle shared by the full player, audio view, mini
    /// player, hero and queue: the item's subtitle when present (ignoring raw
    /// URLs or full paths), else for a file URL its containing folder name
    /// (when meaningful) or nil, and for a stream URL its host.
    nonisolated public var displaySubtitle: String? {
        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedSubtitle, !trimmedSubtitle.isEmpty,
           !Self.looksLikeRawURLOrPath(trimmedSubtitle),
           trimmedSubtitle != url?.absoluteString {
            return trimmedSubtitle
        }

        let sourceURL = url ?? trimmedSubtitle.flatMap(Self.parsedRawURL)
        guard let sourceURL else { return nil }

        if sourceURL.isFileURL {
            let folder = sourceURL.deletingLastPathComponent().lastPathComponent
            guard !folder.isEmpty,
                  folder != "/",
                  folder != ".",
                  folder != "..",
                  UUID(uuidString: folder) == nil else {
                return nil
            }
            return folder
        }

        if let host = sourceURL.host(), !host.isEmpty {
            return host
        }
        return nil
    }

    nonisolated private static func looksLikeRawURLOrPath(_ text: String) -> Bool {
        if text.lowercased().hasPrefix("file://") { return true }
        if parsedRawURL(text) != nil { return true }
        if text.hasPrefix("/"), text.dropFirst().contains("/") { return true }
        return false
    }

    nonisolated private static func parsedRawURL(_ text: String) -> URL? {
        if text.hasPrefix("/"), text.dropFirst().contains("/") {
            return URL(fileURLWithPath: text)
        }
        guard text.contains("://"),
              let parsed = URL(string: text),
              let scheme = parsed.scheme, !scheme.isEmpty else {
            return nil
        }
        return parsed
    }
}

struct MacLCPlayerControls: View {
    @Environment(PlayerStore.self) private var player
    @Environment(PlayQueueStore.self) private var queue
    var close: () -> Void
    @Binding var sheet: MacLCPlayerSheet?
    @Binding var showQueue: Bool

    var body: some View {
        VStack {
            topBar
            Spacer()
            MacLCTransport(large: true)
            Spacer()
            bottomBar
        }
        .padding()
        .background {
            // Keeps white controls readable over bright video.
            LinearGradient(colors: [.black.opacity(0.5), .clear, .clear, .black.opacity(0.6)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
    }

    private var topBar: some View {
        // On a phone the title would be squeezed to nothing: the buttons get their own row.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { closeButton; titles.frame(minWidth: 160, alignment: .leading); Spacer(); buttons }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) { closeButton; titles; Spacer(minLength: 0) }
                HStack { Spacer(minLength: 0); buttons }
            }
        }
    }

    private var closeButton: some View {
        Button(action: close) { Image(systemName: "chevron.down").maclcHitTarget() }
            .buttonBorderShape(.circle)
            .maclcGlassButton()
            .accessibilityLabel("Close player")
            .keyboardShortcut(.cancelAction)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(player.current?.title ?? "").font(.headline).lineLimit(1)
            if let subtitle = player.current?.displaySubtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
        }
    }

    private var buttons: some View {
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    MacLCTrackMenu(kind: .audio)
                    MacLCTrackMenu(kind: .subtitle)
                    if !player.chapters.isEmpty { MacLCChapterMenu() }
                    MacLCPlaybackMenu(sheet: $sheet)
                    Button { showQueue.toggle() } label: { Image(systemName: "list.number").maclcHitTarget() }
                        .buttonBorderShape(.circle)
                        .maclcGlassButton()
                        .accessibilityLabel("Play queue")
                }
            }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            MacLCScrubber()
            HStack {
                Text(player.time.clock).monospacedDigit()
                Spacer()
                if player.rate != 1 {
                    Text("\(player.rate, format: .number.precision(.fractionLength(0...2)))×").monospacedDigit()
                }
                Spacer()
                // Live streams have no length: no countdown.
                if player.length > .zero {
                    Text("-" + max(.zero, player.length - player.time).clock).monospacedDigit()
                } else {
                    Text("Live")
                }
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(16)
        .maclcGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: true)
    }
}

/// Previous, back 10 s, play/pause, forward 10 s, next.
struct MacLCTransport: View {
    @Environment(PlayerStore.self) private var player
    @Environment(PlayQueueStore.self) private var queue
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var narrow: Bool { sizeClass == .compact }
    #else
    private let narrow = false
    #endif
    var large = false

    var body: some View {
        if large {
            MacLCGlassGroup(spacing: 20) {
                // Five large buttons need 428 pt; an iPhone in portrait has 375 to 440.
                HStack(spacing: narrow ? 12 : 28) {
                    button("backward.end.fill", "Previous") { queue.previous() }
                    button("gobackward.10", "Back 10 seconds") { player.jump(by: -10) }
                    playPauseButton
                        .buttonBorderShape(.circle)
                        .maclcGlassButton(prominent: true)
                    button("goforward.10", "Forward 10 seconds") { player.jump(by: 10) }
                    button("forward.end.fill", "Next") { queue.next() }
                }
            }
        } else {
            // Inside the mini player (already a glass bar): plain buttons avoid
            // glass-on-glass while keeping 44 pt touch targets on iOS/visionOS.
            HStack(spacing: 4) {
                playPauseButton
                    .buttonStyle(.plain)
                    .maclcHover()
                button("forward.fill", "Next") { queue.next() }
            }
        }
    }

    private var playPauseSize: CGFloat {
        large ? (narrow ? 64 : 76) : max(36, MacLCMetrics.hitTarget)
    }

    private var secondarySize: CGFloat {
        large ? (narrow ? 44 : 52) : MacLCMetrics.hitTarget
    }

    private var playPauseButton: some View {
        Button { player.togglePlayPause() } label: {
            Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                .font(large ? .system(size: 34) : .title3)
                .frame(width: playPauseSize, height: playPauseSize)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(player.state == .playing ? "Pause" : "Play")
    }

    @ViewBuilder
    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        let base = Button(action: action) {
            Image(systemName: symbol).font(large ? .title2 : .body)
                .frame(width: secondarySize, height: secondarySize)
                .contentShape(Circle())
        }
        .accessibilityLabel(label)
        if large {
            base
                .buttonBorderShape(.circle)
                .maclcGlassButton()
        } else {
            base
                .buttonStyle(.plain)
                .maclcHover()
        }
    }
}

/// Seek slider; the store's position stays still while the user drags.
struct MacLCScrubber: View {
    @Environment(PlayerStore.self) private var player
    @State private var dragPosition: Double?

    var body: some View {
        Slider(value: Binding(get: { dragPosition ?? player.position }, set: { dragPosition = $0 }),
               in: 0...1) { editing in
            player.isScrubbing = editing
            if !editing, let dragPosition {
                player.seek(to: dragPosition)
                self.dragPosition = nil
            }
        }
        .disabled(!player.isSeekable)
        .tint(.white)
        .accessibilityLabel("Position")
        .accessibilityValue(player.time.clock)
    }
}

struct MacLCTrackMenu: View {
    @Environment(PlayerStore.self) private var player
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isCompact: Bool { sizeClass == .compact }
    #else
    private let isCompact = false
    #endif
    /// The importer and options sheet/popover hang off the menu, not its items:
    /// menu items are not in the view hierarchy once the menu closes, so they
    /// cannot present anything.
    @State private var importingSubtitle = false
    @State private var showingSubtitleOptions = false
    var kind: TrackKind

    var body: some View {
        let tracks = player.tracks(kind)
        let primarySubtitleID = kind == .subtitle
            ? tracks.first(where: { $0.isSelected && $0.id != player.secondarySubtitleID })?.id
            : nil
        Menu {
            if kind == .subtitle {
                Button { player.select(nil, kind: .subtitle) } label: {
                    if primarySubtitleID != nil { Text("Off") } else { Label("Off", systemImage: "checkmark") }
                }
                Divider()
            }
            ForEach(tracks) { track in
                Button { player.select(track, kind: kind) } label: {
                    let isPrimary = kind == .subtitle
                        ? (track.isSelected && track.id != player.secondarySubtitleID)
                        : track.isSelected
                    if isPrimary { Label(track.name, systemImage: "checkmark") } else { Text(track.name) }
                }
            }
            if kind == .subtitle {
                if tracks.count >= 2 {
                    Divider()
                    Menu("Second Subtitle") {
                        Button { player.selectSecondarySubtitle(nil) } label: {
                            if player.secondarySubtitleID == nil {
                                Label("Off", systemImage: "checkmark")
                            } else {
                                Text("Off")
                            }
                        }
                        Divider()
                        ForEach(tracks.filter { $0.id != primarySubtitleID }) { track in
                            Button { player.selectSecondarySubtitle(track) } label: {
                                if player.secondarySubtitleID == track.id {
                                    Label(track.name, systemImage: "checkmark")
                                } else {
                                    Text(track.name)
                                }
                            }
                        }
                    }
                }
                Divider()
                Button("Subtitle Options…") { showingSubtitleOptions = true }
                Button("Add Subtitle File…") { importingSubtitle = true }
            }
        } label: {
            Image(systemName: kind == .audio ? "waveform" : "captions.bubble").maclcHitTarget()
        }
        .menuIndicator(.hidden)
        .buttonBorderShape(.circle)
        .maclcGlassButton()
        .accessibilityLabel(kind == .audio ? "Audio track" : "Subtitles")
        .disabled(tracks.isEmpty && kind == .audio)
        .popover(isPresented: Binding(
            get: { showingSubtitleOptions && !isCompact },
            set: { if !$0 { showingSubtitleOptions = false } }
        )) {
            MacLCSubtitleOptionsView()
        }
        #if os(iOS)
        .sheet(isPresented: Binding(
            get: { showingSubtitleOptions && isCompact },
            set: { if !$0 { showingSubtitleOptions = false } }
        )) {
            NavigationStack {
                MacLCSubtitleOptionsView()
                    .navigationTitle("Subtitle Options")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSubtitleOptions = false }
                        }
                    }
            }
        }
        #endif
        .fileImporter(isPresented: $importingSubtitle, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            // Kept open: the engine reads the file after this returns.
            _ = url.startAccessingSecurityScopedResource()
            player.addSubtitleFile(url)
        }
    }
}

struct MacLCChapterMenu: View {
    @Environment(PlayerStore.self) private var player
    var body: some View {
        Menu {
            ForEach(Array(player.chapters.enumerated()), id: \.offset) { index, chapter in
                Button { player.selectChapter(index) } label: {
                    let title = "\(chapter.title)  \(chapter.start.clock)"
                    if player.chapterIndex == index { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            Image(systemName: "list.bullet.indent").maclcHitTarget()
        }
        .menuIndicator(.hidden)
        .buttonBorderShape(.circle)
        .maclcGlassButton()
        .accessibilityLabel("Chapters")
    }
}

/// Speed, aspect ratio, A-B loop, snapshot, effects.
struct MacLCPlaybackMenu: View {
    @Environment(PlayerStore.self) private var player
    @Binding var sheet: MacLCPlayerSheet?
    static let rates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2, 3]
    static let ratios: [String?] = [nil, "16:9", "4:3", "21:9", "1:1", "16:10", "2.35:1"]

    var body: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                ForEach(Self.rates, id: \.self) { Text("\($0, format: .number)×").tag($0) }
            }
            .pickerStyle(.menu)
            if player.isVideo {
                Picker("Aspect Ratio", selection: Binding(get: { player.aspectRatio }, set: { player.setAspectRatio($0) })) {
                    ForEach(Self.ratios, id: \.self) { Text($0 ?? String(localized: "Default")).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Divider()
            Button { player.toggleABLoop() } label: {
                Label(player.abLoop ? "Stop A-B Loop" : "A-B Loop", systemImage: "repeat")
            }
            if player.isVideo {
                Button { player.nextFrame() } label: { Label("Next Frame", systemImage: "forward.frame") }
                Button { player.takeSnapshot() } label: { Label("Snapshot", systemImage: "camera") }
            }
            Divider()
            Button { sheet = .effects } label: { Label("Effects and Sync…", systemImage: "slider.horizontal.3") }
            Button { sheet = .bookmarks } label: { Label("Bookmarks…", systemImage: "bookmark") }
            Button { sheet = .info } label: { Label("Media Information…", systemImage: "info.circle") }
        } label: {
            Image(systemName: "ellipsis").maclcHitTarget()
        }
        .menuIndicator(.hidden)
        .buttonBorderShape(.circle)
        .maclcGlassButton()
        .accessibilityLabel("Playback options")
    }
}

/// The shell's Now Playing bar: artwork, titles, play/pause, next; a tap
/// opens the full player.
public struct MacLCMiniPlayer: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(PlayerStore.self) private var player
    public init() {}

    public var body: some View {
        HStack(spacing: 12) {
            MacLCArtwork(url: player.current?.artworkURL, symbol: player.current?.kind.symbol ?? "music.note",
                         cornerRadius: 6)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                if let subtitle = player.current?.displaySubtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            MacLCTransport()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        #if os(macOS)
        .frame(maxWidth: 640)
        .maclcGlassCapsule(interactive: true)
        #endif
        .contentShape(Rectangle())
        .onTapGesture { app.openPlayer() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now playing")
        .accessibilityAction(named: "Open player") { app.openPlayer() }
    }
}
