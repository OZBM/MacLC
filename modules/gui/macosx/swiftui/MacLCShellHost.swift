/*****************************************************************************
 * MacLCShellHost.swift: the shared SwiftUI interface in a Mac window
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

/* The MacLCUI interface (the one iPhone, iPad and Vision Pro use) in a window
 * of the Mac app, over the plugin's own engine: MacLCPluginPlayerBackend,
 * MacLCPluginLibraryBackend and MacLCPluginSettingsBackend. Video keeps
 * playing in the plugin's video window (hostsVideo = false). Opt-in while it
 * is tested: MACLC_SWIFTUI_SHELL=1, or the MacLCSwiftUIShell default. */

import AppKit
import SwiftUI

@objc(MacLCShellHost)
final class MacLCShellHost: NSObject {
    @objc static let shared = MacLCShellHost()

    @objc static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["MACLC_SWIFTUI_SHELL"] == "1"
            || UserDefaults.standard.bool(forKey: "MacLCSwiftUIShell")
    }

    private var window: NSWindow?

    private lazy var app: MacLCAppModel = {
        let engine = MacLCPluginPlayerBackend()
        let files = MacLCFileLibraryBackend()
        let model = MacLCAppModel(backend: MacLCBackend(
            player: engine, queue: engine, library: MacLCPluginLibraryBackend(), browse: files,
            settings: MacLCPluginSettingsBackend(sections: MacLCSettingsCatalog.sections),
            extras: MacLCPluginExtrasBackend(),
            addons: MacLCPluginAddonsBackend(), watch: MacLCPluginWatchBackend(),
            youtube: MacLCPluginYouTubeBackend()))
        model.hostsVideo = false
        model.showExternalPlayer = {
            // The plugin's video windows; the class is looked up by name because
            // its header needs the core's headers, which Swift cannot import.
            guard let videoWindow = NSClassFromString("VLCVideoWindowCommon") else { return }
            NSApp.windows.first { $0.isKind(of: videoWindow) && $0.isVisible }?.makeKeyAndOrderFront(nil)
        }
        return model
    }()

    @objc func showWindow() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MacLCRootView(app: app)))
            window.title = "MacLC"
            window.setContentSize(NSSize(width: 1100, height: 720))
            window.setFrameAutosaveName("MacLCSwiftUIShell")
            window.isReleasedWhenClosed = false
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
