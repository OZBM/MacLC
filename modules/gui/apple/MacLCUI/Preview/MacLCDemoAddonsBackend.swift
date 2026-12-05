/*****************************************************************************
 * MacLCDemoAddonsBackend.swift: engine-free add-ons backend for previews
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

import Foundation

public final class MacLCDemoAddonsBackend: AddonsBackend {
    private weak var store: AddonsStore?
    private var installedAddons: [AddonInfo]

    public init() {
        self.installedAddons = [Self.cinemeta, Self.torrentio]
    }

    public func attach(_ store: AddonsStore) {
        self.store = store
        store.installed = installedAddons
    }

    public func fetchAddon(at address: String) async throws -> AddonInfo {
        try await Task.sleep(for: .milliseconds(600))
        let lower = address.lowercased()
        guard lower.contains("manifest") || lower.contains("stremio") else {
            throw AddonError(
                title: "That address doesn't look right",
                detail: "Paste the add-on's install link: it usually ends in manifest.json or starts with stremio://."
            )
        }
        return Self.publicDomainMovies
    }

    public func install(_ addon: AddonInfo) {
        if let index = installedAddons.firstIndex(where: { $0.id == addon.id }) {
            installedAddons[index] = addon
        } else {
            installedAddons.append(addon)
        }
        store?.installed = installedAddons
    }

    public func remove(_ addon: AddonInfo) {
        guard addon.isRemovable else { return }
        installedAddons.removeAll { $0.id == addon.id }
        store?.installed = installedAddons
    }

    public func discover() async throws -> [AddonCatalogSection] {
        [
            AddonCatalogSection(
                id: "official",
                name: "Official",
                addons: [
                    Self.cinemeta,
                    Self.watchHub,
                    Self.publicDomainMovies,
                    Self.youtube,
                    Self.openSubtitles,
                ]
            ),
            AddonCatalogSection(
                id: "community",
                name: "Community",
                addons: [
                    Self.torrentio,
                    Self.animeKitsu,
                    Self.cyberflixCatalog,
                    Self.streamingCatalogs,
                    Self.usaTV,
                ]
            ),
        ]
    }

    // MARK: - Sample Add-ons

    public static let cinemeta = AddonInfo(
        id: "com.linvo.cinemeta",
        name: "Cinemeta",
        version: "3.0.14",
        summary: "The official addon for movie and series catalogs",
        transportURL: "https://v3-cinemeta.strem.io/manifest.json",
        types: ["movie", "series"],
        resources: ["catalog", "meta", "addon_catalog"],
        isRemovable: false
    )

    public static let torrentio = AddonInfo(
        id: "com.stremio.torrentio.addon",
        name: "Torrentio",
        version: "0.0.15",
        summary: "Provides torrent streams from scraped torrent providers.",
        logoURL: URL(string: "https://torrentio.strem.fun/images/logo_v1.png"),
        backgroundURL: URL(string: "https://torrentio.strem.fun/images/background_v1.jpg"),
        transportURL: "https://torrentio.strem.fun/manifest.json",
        types: ["movie", "series", "anime", "other"],
        resources: ["stream"],
        configureURL: URL(string: "https://torrentio.strem.fun/configure")
    )

    public static let publicDomainMovies = AddonInfo(
        id: "com.stremio.publicdomainmovies",
        name: "Public Domain Movies",
        version: "1.0.0",
        summary: "Classic public domain films and documentaries.",
        transportURL: "https://caching.stremio.net/publicdomainmovies.now.sh/manifest.json",
        types: ["movie"],
        resources: ["catalog", "meta", "stream"]
    )

    public static let watchHub = AddonInfo(
        id: "com.stremio.watchhub",
        name: "WatchHub",
        version: "1.2.0",
        summary: "Find where movies and shows are streaming across major services.",
        transportURL: "https://watchhub.strem.io/manifest.json",
        types: ["movie", "series"],
        resources: ["stream"]
    )

    public static let youtube = AddonInfo(
        id: "com.stremio.youtube",
        name: "YouTube",
        version: "1.0.4",
        summary: "Watch YouTube channels and playlists inside MacLC.",
        transportURL: "https://youtube.strem.io/manifest.json",
        types: ["channel"],
        resources: ["catalog", "meta", "stream"]
    )

    public static let openSubtitles = AddonInfo(
        id: "org.stremio.opensubtitlesv3",
        name: "OpenSubtitles",
        version: "1.0.0",
        summary: "Subtitles in dozens of languages for movies and TV shows.",
        transportURL: "https://opensubtitles-v3.strem.io/manifest.json",
        types: ["movie", "series"],
        resources: ["subtitles"]
    )

    public static let animeKitsu = AddonInfo(
        id: "com.kitsu.anime",
        name: "Anime Kitsu",
        version: "0.1.0",
        summary: "Browse anime catalogs, episode lists and metadata from Kitsu.",
        transportURL: "https://anime-kitsu.strem.fun/manifest.json",
        types: ["anime", "series", "movie"],
        resources: ["catalog", "meta"]
    )

    public static let cyberflixCatalog = AddonInfo(
        id: "com.cyberflix.catalog",
        name: "Cyberflix Catalog",
        version: "1.5.2",
        summary: "Curated catalogs from popular streaming platforms.",
        transportURL: "https://cyberflix.elfhosted.com/manifest.json",
        types: ["movie", "series"],
        resources: ["catalog"],
        configureURL: URL(string: "https://cyberflix.elfhosted.com/configure")
    )

    public static let streamingCatalogs = AddonInfo(
        id: "com.stremio.streamingcatalogs",
        name: "Streaming Catalogs",
        version: "1.3.1",
        summary: "Top 10 and trending catalogs organized by streaming service.",
        transportURL: "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club/manifest.json",
        types: ["movie", "series"],
        resources: ["catalog"],
        configureURL: URL(string: "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club/configure")
    )

    public static let usaTV = AddonInfo(
        id: "com.usatv.addon",
        name: "USA TV",
        version: "1.1.0",
        summary: "Live channels across news, sports and entertainment.",
        transportURL: "https://848b3516657c-usatv.baby-beamup.club/manifest.json",
        types: ["tv"],
        resources: ["catalog", "meta", "stream"]
    )
}
