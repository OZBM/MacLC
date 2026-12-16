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

/* The MacLCUI interface (the one iPhone, iPad and Vision Pro use) in the Mac
 * app's main window, over the plugin's own engine: MacLCPluginPlayerBackend,
 * MacLCPluginLibraryBackend and MacLCPluginSettingsBackend. Video plays in the
 * plugin's detached video window (hostsVideo = false). */

import AppKit
import SwiftUI

@objc(MacLCShellHost)
final class MacLCShellHost: NSObject {
    @objc static let shared = MacLCShellHost()

    @objc private(set) var window: NSWindow?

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
        model.supportPage = { AnyView(SupportCenter.page()) }
        model.askForSupport = { SupportCenter.shouldAskForTitle() }
        model.openSupport = { SupportCenter.presentSheet(in: MacLCShellHost.shared.window, completion: nil) }
        model.showExternalPlayer = {
            // The plugin's video windows; the class is looked up by name because
            // its header needs the core's headers, which Swift cannot import.
            guard let videoWindow = NSClassFromString("VLCVideoWindowCommon") else { return }
            NSApp.windows.first { $0.isKind(of: videoWindow) && $0.isVisible }?.makeKeyAndOrderFront(nil)
        }
        // A new movie or episode brings an already open video window back in
        // front of the shell; a new window comes forward on its own.
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("VLCPlayerCurrentMediaItemChanged"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { model.openPlayer() }
        }
        return model
    }()

    @objc func showWindow() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MacLCRootView(
                app: app, sections: MacLCRootView.portableSections + [.support])))
            window.title = "MacLC"
            window.setContentSize(NSSize(width: 1100, height: 720))
            window.setFrameAutosaveName("MacLCSwiftUIShell")
            window.isReleasedWhenClosed = false
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
    }

    @objc func showSection(_ rawValue: Int) {
        if let section = MacLCSection(rawValue: rawValue) {
            withAnimation(.snappy(duration: 0.20)) {
                app.section = section
            }
        }
        showWindow()
    }

    // The macOS plugin plays in a separate window without the portable
    // track popover. Present the same controls and share the same store.
    private var subtitlePanel: NSPanel?

    @objc func showSubtitleOptions() {
        if subtitlePanel == nil {
            let view = MacLCSubtitleOptionsView().environment(app.player)
            let panel = NSPanel(contentViewController: NSHostingController(rootView: view))
            panel.title = String(localized: "Subtitle Options")
            panel.isReleasedWhenClosed = false
            panel.isFloatingPanel = true
            panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
            panel.center()
            subtitlePanel = panel
        }
        subtitlePanel?.makeKeyAndOrderFront(nil)
    }

    /// Keep the native presets and the shared style in sync, including on relaunch.
    @objc func syncSubtitleStyle(textScale: Int, persist: Bool) {
        var style = app.player.subtitleStyle
        style.textScale = textScale
        style.primaryAtTop = MacLCConfigGetInt("primary-sub-alignment", -1) == SubtitleAlignment.top.rawValue
        style.primaryMargin = Int(MacLCConfigGetInt("sub-margin", 0))
        style.secondaryAlignment = SubtitleAlignment(
            rawValue: Int(MacLCConfigGetInt("secondary-sub-alignment", -1))) ?? .aboveFirst
        style.secondaryMargin = Int(MacLCConfigGetInt("secondary-sub-margin", 100))
        style.color = Int(MacLCConfigGetInt("freetype-color", 0xFFFFFF))
        style.outline = Int(MacLCConfigGetInt("freetype-outline-thickness", 4))
        style.backgroundOpacity = Int(MacLCConfigGetInt("freetype-background-opacity", 0))
        if persist {
            app.player.rememberSubtitleStyle(style)
        } else {
            app.player.subtitleStyle = style
        }
    }

    @objc func focusSearch() {
        showWindow()
        guard let window else { return }
        if let searchItem = window.toolbar?.items.compactMap({ $0 as? NSSearchToolbarItem }).first {
            searchItem.beginSearchInteraction()
            return
        }
        if let field = Self.firstSearchField(in: window.contentView) {
            window.makeFirstResponder(field)
        }
    }

    private static func firstSearchField(in view: NSView?) -> NSSearchField? {
        guard let view else { return nil }
        if let field = view as? NSSearchField { return field }
        for subview in view.subviews {
            if let found = firstSearchField(in: subview) { return found }
        }
        return nil
    }
}
