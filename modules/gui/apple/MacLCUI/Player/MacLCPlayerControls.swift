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

import SwiftUI
import UniformTypeIdentifiers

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
        HStack(spacing: 12) {
            Button(action: close) { Image(systemName: "chevron.down").maclcHitTarget() }
                .maclcGlassButton()
                .accessibilityLabel("Close player")
                .keyboardShortcut(.cancelAction)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.title ?? "").font(.headline).lineLimit(1)
                if let subtitle = player.current?.subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
            }
            Spacer()
            MacLCGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    MacLCTrackMenu(kind: .audio)
                    MacLCTrackMenu(kind: .subtitle)
                    if !player.chapters.isEmpty { MacLCChapterMenu() }
                    MacLCPlaybackMenu(sheet: $sheet)
                    Button { showQueue.toggle() } label: { Image(systemName: "list.number").maclcHitTarget() }
                        .maclcGlassButton()
                        .accessibilityLabel("Play queue")
                }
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
                Text("-" + (player.length - player.time).clock).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(16)
        .maclcGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Previous, back 10 s, play/pause, forward 10 s, next.
struct MacLCTransport: View {
    @Environment(PlayerStore.self) private var player
    @Environment(PlayQueueStore.self) private var queue
    var large = false

    var body: some View {
        MacLCGlassGroup(spacing: large ? 20 : 8) {
            HStack(spacing: large ? 28 : 8) {
                if large {
                    button("backward.end.fill", "Previous") { queue.previous() }
                    button("gobackward.10", "Back 10 seconds") { player.jump(by: -10) }
                }
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                        .font(large ? .system(size: 34) : .title3)
                        .frame(width: large ? 76 : 36, height: large ? 76 : 36)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonBorderShape(.circle)
                .maclcGlassButton(prominent: large)
                .accessibilityLabel(player.state == .playing ? "Pause" : "Play")
                if large {
                    button("goforward.10", "Forward 10 seconds") { player.jump(by: 10) }
                    button("forward.end.fill", "Next") { queue.next() }
                } else {
                    button("forward.fill", "Next") { queue.next() }
                }
            }
        }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(large ? .title2 : .body).frame(width: large ? 52 : 28, height: large ? 52 : 28)
        }
        .buttonBorderShape(.circle)
        .maclcGlassButton()
        .accessibilityLabel(label)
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
    var kind: TrackKind

    var body: some View {
        let tracks = player.tracks(kind)
        Menu {
            if kind == .subtitle {
                Button { player.select(nil, kind: .subtitle) } label: {
                    Label("Off", systemImage: tracks.contains(where: \.isSelected) ? "" : "checkmark")
                }
                Divider()
            }
            ForEach(tracks) { track in
                Button { player.select(track, kind: kind) } label: {
                    if track.isSelected { Label(track.name, systemImage: "checkmark") } else { Text(track.name) }
                }
            }
            if kind == .subtitle {
                Divider()
                MacLCSubtitleFileButton()
            }
        } label: {
            Image(systemName: kind == .audio ? "waveform" : "captions.bubble").maclcHitTarget()
        }
        .menuIndicator(.hidden)
        .maclcGlassButton()
        .accessibilityLabel(kind == .audio ? "Audio track" : "Subtitles")
        .disabled(tracks.isEmpty && kind == .audio)
    }
}

/// Opens a subtitle file with the system file importer.
struct MacLCSubtitleFileButton: View {
    @Environment(PlayerStore.self) private var player
    @State private var importing = false
    var body: some View {
        Button("Add Subtitle File…") { importing = true }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { player.addSubtitleFile(url) }
            }
    }
}

struct MacLCChapterMenu: View {
    @Environment(PlayerStore.self) private var player
    var body: some View {
        Menu {
            ForEach(Array(player.chapters.enumerated()), id: \.element.id) { index, chapter in
                Button { player.selectChapter(index) } label: {
                    let title = "\(chapter.title)  \(chapter.start.clock)"
                    if player.chapterIndex == index { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            Image(systemName: "list.bullet.indent").maclcHitTarget()
        }
        .menuIndicator(.hidden)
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
                    ForEach(Self.ratios, id: \.self) { Text($0 ?? "Default").tag($0) }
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
                if let subtitle = player.current?.subtitle {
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
        .maclcGlassCapsule()
        #endif
        .contentShape(Rectangle())
        .onTapGesture { app.isPlayerPresented = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now playing")
        .accessibilityAction(named: "Open player") { app.isPlayerPresented = true }
    }
}
