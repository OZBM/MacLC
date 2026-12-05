/*****************************************************************************
 * MacLCApp.swift: MacLC for iPhone, iPad, Apple Vision Pro (and Mac)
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

/* One SwiftUI app target for iOS, iPadOS, visionOS and macOS around the
 * shared MacLCUI package. With libvlc linked (MACLC_LIBVLC) it plays through
 * MacLCLibVLCBackend; without, it runs the demo engine so the interface can
 * be built and tried before libvlc is built for the platform. The shipping
 * Mac app stays the plugin build (make package-macosx), which hosts the same
 * MacLCUI screens. */

import AVFoundation
import MacLCUI
import SwiftUI

@main
struct MacLCMultiplatformApp: App {
    @State private var app = Self.makeModel()

    var body: some Scene {
        WindowGroup {
            MacLCRootView(app: app)
                .onOpenURL { url in open(url) }
        }
        #if os(visionOS)
        .defaultSize(width: 1280, height: 820)
        #endif
        #if os(macOS)
        .commands { MacLCPlaybackCommands(app: app) }
        #endif
        #if os(macOS)
        Settings {
            MacLCSettingsView().maclcEnvironment(app).frame(minWidth: 640, minHeight: 480)
        }
        #endif
    }

    /// Files from Open In, AirDrop or the Files app; streams and add-ons from links.
    private func open(_ url: URL) {
        // Add-on sites link their install address as stremio://.../manifest.json.
        if url.scheme?.lowercased() == "stremio" { app.installAddon(from: url.absoluteString); return }
        if !url.isFileURL, app.openYouTubeLink(url) { return }
        let kind = MacLCFileLibraryBackend.kind(of: url) ?? (url.isFileURL ? .unknown : .stream)
        app.play([MediaItem(id: url.absoluteString, title: url.deletingPathExtension().lastPathComponent,
                            url: url, kind: kind)])
    }

    static func makeModel() -> MacLCAppModel {
        #if os(iOS) || os(visionOS)
        // Keep playing with the screen locked or the app in the background.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        #endif
        let files = MacLCFileLibraryBackend()
        let settings = MacLCDefaultsSettingsBackend(sections: MacLCSettingsCatalog.sections,
                                                    defaultValues: MacLCSettingsCatalog.defaultValues)
        #if MACLC_LIBVLC
        let engine = MacLCLibVLCBackend(arguments: settings.coreArguments())
        return MacLCAppModel(backend: MacLCBackend(player: engine, queue: engine, library: files, browse: files,
                                                   settings: settings))
        #else
        let demo = MacLCDemoBackend()
        return MacLCAppModel(backend: MacLCBackend(player: demo, queue: demo, library: files, browse: files,
                                                   settings: settings))
        #endif
    }
}

#if os(macOS)
/// The Playback menu of the standalone Mac build.
struct MacLCPlaybackCommands: Commands {
    var app: MacLCAppModel
    var body: some Commands {
        CommandMenu("Playback") {
            Button(app.player.state == .playing ? "Pause" : "Play") { app.player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Stop") { app.player.stop() }.keyboardShortcut(".", modifiers: .command)
            Divider()
            Button("Next") { app.queue.next() }.keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { app.queue.previous() }.keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Jump Forward") { app.player.jump(by: 10) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Jump Backward") { app.player.jump(by: -10) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
        }
    }
}
#endif
