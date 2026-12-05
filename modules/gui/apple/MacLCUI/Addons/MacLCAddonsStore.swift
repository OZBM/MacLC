/*****************************************************************************
 * MacLCAddonsStore.swift: installed and discoverable add-ons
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

/* MacLC ships no content source of its own: people install add-ons that speak
 * the Stremio add-on protocol (a manifest.json on an HTTP server). Cinemeta
 * (titles, the add-on catalogs) is always installed and cannot be removed;
 * Torrentio is installed by default and can be. Two backends: the Mac plugin
 * wraps its Objective-C MacLCAddonStore, every other platform uses
 * MacLCPortableAddonsBackend. Both keep the list in UserDefaults under
 * "MacLCAddons" = [{transportUrl, manifest (Data)}]. */

import Foundation
import Observation

/// One add-on, installed or offered by an add-on catalog.
public struct AddonInfo: Identifiable, Hashable, Sendable {
    /// The manifest's id ("com.stremio.torrentio.addon").
    public var id: String
    public var name: String
    public var version: String
    public var summary: String?
    public var logoURL: URL?
    public var backgroundURL: URL?
    /// ".../manifest.json"
    public var transportURL: String
    /// Content types: "movie", "series", "channel", "tv"...
    public var types: [String]
    /// Resource names: "catalog", "meta", "stream", "subtitles", "addon_catalog".
    public var resources: [String]
    /// The add-on's own settings page (behaviorHints.configurable), else nil.
    public var configureURL: URL?
    /// behaviorHints.configurationRequired: useless until configured.
    public var requiresConfiguration: Bool
    /// false for Cinemeta.
    public var isRemovable: Bool
    /// The manifest as served, for the backend to install it unchanged.
    public var manifest: Data

    public init(id: String, name: String, version: String, summary: String? = nil, logoURL: URL? = nil,
                backgroundURL: URL? = nil, transportURL: String, types: [String] = [], resources: [String] = [],
                configureURL: URL? = nil, requiresConfiguration: Bool = false, isRemovable: Bool = true,
                manifest: Data = Data()) {
        self.id = id; self.name = name; self.version = version; self.summary = summary
        self.logoURL = logoURL; self.backgroundURL = backgroundURL; self.transportURL = transportURL
        self.types = types; self.resources = resources; self.configureURL = configureURL
        self.requiresConfiguration = requiresConfiguration; self.isRemovable = isRemovable
        self.manifest = manifest
    }

    public var providesStreams: Bool { resources.contains("stream") }
    public var providesCatalogs: Bool { resources.contains("catalog") }
    public var providesSubtitles: Bool { resources.contains("subtitles") }
    /// The server it talks to, shown before installing ("torrentio.strem.fun").
    public var host: String { URL(string: transportURL)?.host() ?? transportURL }
}

/// One add-on catalog of Cinemeta: "Official", "Community".
public struct AddonCatalogSection: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var addons: [AddonInfo]
    public init(id: String, name: String, addons: [AddonInfo]) {
        self.id = id; self.name = name; self.addons = addons
    }
}

/// An error worded for people: what failed and what to try.
public struct AddonError: LocalizedError, Hashable, Sendable {
    public var title: String
    public var detail: String
    public init(title: String, detail: String) { self.title = title; self.detail = detail }
    public var errorDescription: String? { title }
    public var recoverySuggestion: String? { detail }
}

public protocol AddonsBackend: AnyObject {
    /// Writes `installed` now and whenever the list changes.
    func attach(_ store: AddonsStore)
    /// Reads the manifest behind an address: a manifest URL, a stremio://
    /// link, an add-on's /configure page or its base address. Throws an
    /// AddonError when it is not an add-on or cannot be reached.
    func fetchAddon(at address: String) async throws -> AddonInfo
    /// Adds it, or replaces the installed one with the same id (a newly
    /// configured address), keeping its place in the list.
    func install(_ addon: AddonInfo)
    func remove(_ addon: AddonInfo)
    /// Cinemeta's add-on catalogs, Torrentio first in Community; only add-ons
    /// MacLC can use (http(s), not local, providing catalog, meta or stream).
    func discover() async throws -> [AddonCatalogSection]
}

@Observable
public final class AddonsStore {
    /// Installed add-ons, in order (backend writes it).
    public var installed: [AddonInfo] = []
    public var catalogs: [AddonCatalogSection] = []
    public var isLoadingCatalogs = false
    public var catalogError: AddonError?
    /// An address handed in from outside (a stremio:// link opened in MacLC):
    /// the add-ons screen shows the install sheet for it.
    public var pendingAddress: String?

    @ObservationIgnored let backend: any AddonsBackend

    public init(backend: any AddonsBackend) {
        self.backend = backend
        backend.attach(self)
    }

    public func isInstalled(_ addon: AddonInfo) -> Bool { installed.contains { $0.id == addon.id } }
    public var hasStreamSource: Bool { installed.contains(where: \.providesStreams) }

    public func fetchAddon(at address: String) async throws -> AddonInfo {
        do { return try await backend.fetchAddon(at: address) }
        catch let error as AddonError { throw error }
        catch { throw AddonError(title: "Couldn't read this add-on", detail: error.localizedDescription) }
    }

    public func install(_ addon: AddonInfo) { backend.install(addon) }
    public func remove(_ addon: AddonInfo) { backend.remove(addon) }

    public func loadCatalogs(force: Bool = false) async {
        guard force || catalogs.isEmpty, !isLoadingCatalogs else { return }
        isLoadingCatalogs = true
        defer { isLoadingCatalogs = false }
        do {
            catalogs = try await backend.discover()
            catalogError = nil
        } catch let error as AddonError {
            catalogError = error
        } catch {
            catalogError = AddonError(title: "Couldn't load the add-on catalogs", detail: error.localizedDescription)
        }
    }
}

extension AddonInfo {
    /// Words for the content types an add-on serves, for chips.
    public static func label(forType type: String) -> String {
        switch type.lowercased() {
        case "movie": "Movies"
        case "series": "TV Shows"
        case "channel": "Channels"
        case "tv": "Live TV"
        case "anime": "Anime"
        case "podcasts": "Podcasts"
        case "other": "Other"
        default: type.capitalized
        }
    }

    /// What it adds to MacLC, in plain words ("Finds streams", "Adds catalogs").
    public var capabilities: [(symbol: String, label: String)] {
        var list: [(String, String)] = []
        if providesStreams { list.append(("play.circle", "Finds streams")) }
        if providesCatalogs { list.append(("square.grid.2x2", "Adds catalogs")) }
        if resources.contains("meta") { list.append(("info.circle", "Title details")) }
        if providesSubtitles { list.append(("captions.bubble", "Subtitles")) }
        return list
    }
}
