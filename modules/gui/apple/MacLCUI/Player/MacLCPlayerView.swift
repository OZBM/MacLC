/*****************************************************************************
 * MacLCPlayerView.swift: the full player, video under glass controls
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

/* Video fills the screen; the controls float over it in glass and hide after
 * three seconds of playback without input. A tap (or the pointer moving)
 * brings them back. Audio-only media shows the artwork instead. On iOS a
 * downward drag closes the player. The video surface is a plain platform
 * view the backend draws into (libvlc's drawable). */

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public struct MacLCPlayerView: View {
    @Environment(MacLCAppModel.self) private var app
    @Environment(PlayerStore.self) private var player
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var sheet: MacLCPlayerSheet?
    @State private var showQueue = false
    @State private var dragOffset: CGFloat = 0
    /// Holds keyboard focus so Space and the arrows reach the player, not a
    /// search field behind it, even while the controls are hidden.
    @FocusState private var focused: Bool

    public init() {}

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if player.isVideo {
                MacLCVideoSurface().ignoresSafeArea()
            } else {
                MacLCNowPlayingArtwork()
            }
            if controlsVisible {
                MacLCPlayerControls(close: close, sheet: $sheet, showQueue: $showQueue)
                    .transition(.opacity)
            }
            if let message = player.osdMessage {
                Text(message)
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .maclcGlassCapsule()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 80)
                    .allowsHitTesting(false)
            }
        }
        .offset(y: dragOffset)
        .contentShape(Rectangle())
        .onTapGesture { toggleControls() }
        #if os(iOS)
        .gesture(DragGesture(minimumDistance: 24)
            .onChanged { dragOffset = max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 140 { close() }
                withAnimation(.snappy) { dragOffset = 0 }
            })
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        #endif
        #if os(macOS)
        .onContinuousHover { _ in showControls() }
        #endif
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .effects: MacLCEffectsView()
            case .info: NavigationStack { MacLCMediaInfoView(item: player.current) }
            case .bookmarks: NavigationStack { MacLCBookmarksView() }
            }
        }
        .maclcInspector(isPresented: $showQueue) { MacLCPlayQueueView() }
        .onChange(of: player.state) { scheduleHide() }
        .onChange(of: player.isVideo) { scheduleHide() }
        .onChange(of: player.isScrubbing) { scheduleHide() }
        .onChange(of: sheet) { scheduleHide() }
        .onChange(of: showQueue) { scheduleHide() }
        .onAppear { focused = true; scheduleHide() }
        .onDisappear { hideTask?.cancel() }
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        #if !os(iOS)
        .focusable()
        #endif
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.space) { player.togglePlayPause(); return .handled }
        .onKeyPress(.leftArrow) { player.jump(by: -10); return .handled }
        .onKeyPress(.rightArrow) { player.jump(by: 10); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
    }

    private func close() { app.isPlayerPresented = false }

    private func toggleControls() {
        controlsVisible.toggle()
        if controlsVisible { scheduleHide() }
    }

    private func showControls() {
        if !controlsVisible { controlsVisible = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard player.state == .playing, player.isVideo else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, sheet == nil, !showQueue, !player.isScrubbing { controlsVisible = false }
        }
    }
}

/// The player's sheets, from its playback menu.
enum MacLCPlayerSheet: String, Identifiable {
    case effects, info, bookmarks
    var id: String { rawValue }
}

/// Artwork and titles for audio.
struct MacLCNowPlayingArtwork: View {
    @Environment(PlayerStore.self) private var player
    var body: some View {
        VStack(spacing: 20) {
            MacLCArtwork(url: player.current?.artworkURL, symbol: "music.note", cornerRadius: 20)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 420)
                .shadow(radius: 30)
            VStack(spacing: 4) {
                Text(player.current?.title ?? "")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let subtitle = player.current?.displaySubtitle {
                    Text(subtitle)
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
        }
        .padding(40)
        // Always over the black player canvas, so the artwork placeholder
        // stays visible even when the system is in Light Mode.
        .environment(\.colorScheme, .dark)
    }
}

/// The view libvlc draws into, handed to the backend while it is on screen.
struct MacLCVideoSurface {
    @Environment(PlayerStore.self) private var player

    final class Coordinator {
        var backend: (any PlayerBackend)?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
}

#if os(macOS)
extension MacLCVideoSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        context.coordinator.backend = player.backend
        player.backend.attachVideo(to: view)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.backend?.detachVideo(from: view)
    }
}
#else
extension MacLCVideoSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        context.coordinator.backend = player.backend
        player.backend.attachVideo(to: view)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.backend?.detachVideo(from: view)
    }
}
#endif
