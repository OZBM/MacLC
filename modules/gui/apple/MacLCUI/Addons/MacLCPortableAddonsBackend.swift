/*****************************************************************************
 * MacLCPortableAddonsBackend.swift: UserDefaults + URLSession add-ons backend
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

public final class MacLCPortableAddonsBackend: AddonsBackend {
    public static let defaultsKey = "MacLCAddons"
    public static let torrentioDefaultedKey = "MacLCAddonsTorrentioDefaulted"
    public static let openSubtitlesDefaultedKey = "MacLCAddonsOpenSubtitlesDefaulted"
    public static let didChangeNotification = Notification.Name("MacLCAddonsDidChangeNotification")

    nonisolated static let cinemetaID = "com.linvo.cinemeta"
    nonisolated static let cinemetaTransportURL = "https://v3-cinemeta.strem.io/manifest.json"
    nonisolated static let torrentioID = "com.stremio.torrentio.addon"
    nonisolated static let torrentioTransportURL = "https://torrentio.strem.fun/manifest.json"
    nonisolated static let openSubtitlesID = "org.stremio.opensubtitlesv3"
    nonisolated static let openSubtitlesTransportURL = "https://opensubtitles-v3.strem.io/manifest.json"
    // OpenSubtitles v3 1.0.0 as served on 2026-12-05, mirrored in MacLCAddons.m.
    nonisolated static let openSubtitlesManifestJSON = #"{"id":"org.stremio.opensubtitlesv3","version":"1.0.0","name":"OpenSubtitles v3","description":"OpenSubtitles v3 Addon for Stremio","catalogs":[],"resources":["subtitles"],"types":["movie","series"],"idPrefixes":["tt"],"logo":"http://www.strem.io/images/addons/opensubtitles-logo.png"}"#

    // Cinemeta 3.0.14 as served on 2026-10-06, mirrored from MacLCAddons.m.
    nonisolated static let cinemetaManifestJSON = #"{"id":"com.linvo.cinemeta","version":"3.0.14","description":"The official addon for movie and series catalogs","name":"Cinemeta","resources":["catalog","meta","addon_catalog"],"types":["movie","series"],"idPrefixes":["tt"],"addonCatalogs":[{"type":"all","id":"official","name":"Official"},{"type":"movie","id":"official","name":"Official"},{"type":"series","id":"official","name":"Official"},{"type":"channel","id":"official","name":"Official"},{"type":"all","id":"community","name":"Community"},{"type":"movie","id":"community","name":"Community"},{"type":"series","id":"community","name":"Community"},{"type":"channel","id":"community","name":"Community"},{"type":"tv","id":"community","name":"Community"},{"type":"Podcasts","id":"community","name":"Community"},{"type":"other","id":"community","name":"Community"}],"catalogs":[{"type":"movie","id":"top","genres":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"],"extra":[{"name":"genre","options":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"]},{"name":"search"},{"name":"skip"}],"extraSupported":["search","genre","skip"],"name":"Popular"},{"type":"series","id":"top","genres":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western","Reality-TV","Talk-Show","Game-Show"],"extra":[{"name":"genre","options":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western","Reality-TV","Talk-Show","Game-Show"]},{"name":"search"},{"name":"skip"}],"extraSupported":["search","genre","skip"],"name":"Popular"},{"type":"movie","id":"year","genres":["2026","2025","2024","2023","2022","2021","2020","2019","2018","2017","2016","2015","2014","2013","2012","2011","2010","2009","2008","2007","2006","2005","2004","2003","2002","2001","2000","1999","1998","1997","1996","1995","1994","1993","1992","1991","1990","1989","1988","1987","1986","1985","1984","1983","1982","1981","1980","1979","1978","1977","1976","1975","1974","1973","1972","1971","1970","1969","1968","1967","1966","1965","1964","1963","1962","1961","1960","1959","1958","1957","1956","1955","1954","1953","1952","1951","1950","1949","1948","1947","1946","1945","1944","1943","1942","1941","1940","1939","1938","1937","1936","1935","1934","1933","1932","1931","1930","1929","1928","1927","1926","1925","1924","1923","1922","1921","1920"],"extra":[{"name":"genre","options":["2026","2025","2024","2023","2022","2021","2020","2019","2018","2017","2016","2015","2014","2013","2012","2011","2010","2009","2008","2007","2006","2005","2004","2003","2002","2001","2000","1999","1998","1997","1996","1995","1994","1993","1992","1991","1990","1989","1988","1987","1986","1985","1984","1983","1982","1981","1980","1979","1978","1977","1976","1975","1974","1973","1972","1971","1970","1969","1968","1967","1966","1965","1964","1963","1962","1961","1960","1959","1958","1957","1956","1955","1954","1953","1952","1951","1950","1949","1948","1947","1946","1945","1944","1943","1942","1941","1940","1939","1938","1937","1936","1935","1934","1933","1932","1931","1930","1929","1928","1927","1926","1925","1924","1923","1922","1921","1920"],"isRequired":true},{"name":"skip"}],"extraSupported":["genre","skip"],"extraRequired":["genre"],"name":"New"},{"type":"series","id":"year","genres":["2026","2025","2024","2023","2022","2021","2020","2019","2018","2017","2016","2015","2014","2013","2012","2011","2010","2009","2008","2007","2006","2005","2004","2003","2002","2001","2000","1999","1998","1997","1996","1995","1994","1993","1992","1991","1990","1989","1988","1987","1986","1985","1984","1983","1982","1981","1980","1979","1978","1977","1976","1975","1974","1973","1972","1971","1970","1969","1968","1967","1966","1965","1964","1963","1962","1961","1960"],"extra":[{"name":"genre","options":["2026","2025","2024","2023","2022","2021","2020","2019","2018","2017","2016","2015","2014","2013","2012","2011","2010","2009","2008","2007","2006","2005","2004","2003","2002","2001","2000","1999","1998","1997","1996","1995","1994","1993","1992","1991","1990","1989","1988","1987","1986","1985","1984","1983","1982","1981","1980","1979","1978","1977","1976","1975","1974","1973","1972","1971","1970","1969","1968","1967","1966","1965","1964","1963","1962","1961","1960"],"isRequired":true},{"name":"skip"}],"extraSupported":["genre","skip"],"extraRequired":["genre"],"name":"New"},{"type":"movie","id":"imdbRating","genres":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"],"extra":[{"name":"genre","options":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"]},{"name":"skip"}],"extraSupported":["genre","skip"],"name":"Featured"},{"type":"series","id":"imdbRating","genres":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western","Reality-TV","Talk-Show","Game-Show"],"extra":[{"name":"genre","options":["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western","Reality-TV","Talk-Show","Game-Show"]},{"name":"skip"}],"extraSupported":["genre","skip"],"name":"Featured"},{"type":"series","id":"last-videos","extra":[{"name":"lastVideosIds","isRequired":true,"optionsLimit":100}],"extraSupported":["lastVideosIds"],"extraRequired":["lastVideosIds"],"name":"Last videos"},{"type":"series","id":"calendar-videos","extra":[{"name":"calendarVideosIds","isRequired":true,"optionsLimit":100}],"extraSupported":["calendarVideosIds"],"extraRequired":["calendarVideosIds"],"name":"Calendar videos"}],"behaviorHints":{"newEpisodeNotifications":true}}"#

    // Torrentio 0.0.15 as served on 2026-10-07, mirrored from MacLCAddons.m.
    nonisolated static let torrentioManifestJSON = #"{"id":"com.stremio.torrentio.addon","version":"0.0.15","name":"Torrentio","description":"Provides torrent streams from scraped torrent providers. Currently supports YTS(+), EZTV(+), RARBG(+), 1337x(+), EXT(+), ThePirateBay(+), KickassTorrents(+), TorrentGalaxy(+), MagnetDL(+), HorribleSubs(+), NyaaSi(+), TokyoTosho(+), AniDex(+), nekoBT(+), Rutor(+), Rutracker(+), Comando(+), BluDV(+), MicoLeaoDublado(+), Torrent9(+), ilCorSaRoNeRo(+), MejorTorrent(+), Wolfmax4k(+), Cinecalidad(+), BestTorrents(+). To configure providers, RealDebrid/Premiumize/AllDebrid/DebridLink/EasyDebrid/Offcloud/TorBox/Put.io/HighWay support and other settings visit https://torrentio.strem.fun","catalogs":[],"resources":[{"name":"stream","types":["movie","series","anime"],"idPrefixes":["tt","kitsu"]}],"types":["movie","series","anime","other"],"background":"https://torrentio.strem.fun/images/background_v1.jpg","logo":"https://torrentio.strem.fun/images/logo_v1.png","behaviorHints":{"configurable":true,"configurationRequired":false}}"#

    private let defaults: UserDefaults
    private let session: URLSession
    private weak var store: AddonsStore?
    private var installedAddons: [AddonInfo] = []

    public init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
        loadInstalledAddons()
    }

    public func attach(_ store: AddonsStore) {
        self.store = store
        store.installed = installedAddons
    }

    public func fetchAddon(at address: String) async throws -> AddonInfo {
        guard let transport = Self.transportURL(for: address),
              let url = Self.urlWithPipeSupport(transport) else {
            throw AddonError(
                title: "That address doesn't look right",
                detail: "Paste the add-on's install link: it usually ends in manifest.json or starts with stremio://."
            )
        }
        let data = try await fetchData(from: url)
        return try Self.addon(transportURL: transport, manifest: data)
    }

    public func install(_ addon: AddonInfo) {
        if let index = installedAddons.firstIndex(where: { $0.id == addon.id }) {
            installedAddons[index] = addon
        } else {
            installedAddons.append(addon)
        }
        saveInstalledAddons()
    }

    public func remove(_ addon: AddonInfo) {
        guard addon.isRemovable, addon.id != Self.cinemetaID else { return }
        guard let index = installedAddons.firstIndex(where: { $0.id == addon.id }) else { return }
        installedAddons.remove(at: index)
        saveInstalledAddons()
    }

    public func discover() async throws -> [AddonCatalogSection] {
        let cinemetaTransport = installedAddons.first { $0.id == Self.cinemetaID }?.transportURL ?? Self.cinemetaTransportURL
        let base = Self.baseURLString(for: cinemetaTransport)
        guard let officialURL = Self.urlWithPipeSupport("\(base)/addon_catalog/all/official.json"),
              let communityURL = Self.urlWithPipeSupport("\(base)/addon_catalog/all/community.json") else {
            throw AddonError(
                title: "Couldn't load the add-on catalogs",
                detail: "The catalog address is invalid."
            )
        }

        async let officialResult = fetchCatalog(from: officialURL)
        async let communityResult = fetchCatalog(from: communityURL)
        let (officialRes, communityRes) = await (officialResult, communityResult)

        if case .failure(let officialError) = officialRes, case .failure = communityRes {
            throw officialError
        }

        let officialAddons = (try? officialRes.get()) ?? []
        let communityAddons: [AddonInfo] = switch communityRes {
        case .success(let addons): Self.communityAddons(addons)
        case .failure: []
        }

        return [
            AddonCatalogSection(id: "official", name: "Official", addons: officialAddons),
            AddonCatalogSection(id: "community", name: "Community", addons: communityAddons),
        ]
    }

    // MARK: - Persistence & Defaults

    private static var cinemetaAddon: AddonInfo? {
        try? addon(transportURL: cinemetaTransportURL, manifest: Data(cinemetaManifestJSON.utf8))
    }

    private static var torrentioAddon: AddonInfo? {
        try? addon(transportURL: torrentioTransportURL, manifest: Data(torrentioManifestJSON.utf8))
    }

    private static var openSubtitlesAddon: AddonInfo? {
        try? addon(transportURL: openSubtitlesTransportURL, manifest: Data(openSubtitlesManifestJSON.utf8))
    }

    static var defaultAddons: [AddonInfo] {
        [cinemetaAddon, torrentioAddon, openSubtitlesAddon].compactMap { $0 }
    }

    private func loadInstalledAddons() {
        guard let stored = defaults.array(forKey: Self.defaultsKey) else {
            installedAddons = Self.defaultAddons
            defaults.set(true, forKey: Self.torrentioDefaultedKey)
            defaults.set(true, forKey: Self.openSubtitlesDefaultedKey)
            return
        }

        var addons: [AddonInfo] = []
        for item in stored {
            guard let dict = item as? [String: Any],
                  let transport = dict["transportUrl"] as? String,
                  let manifest = dict["manifest"] as? Data,
                  let addon = try? Self.addon(transportURL: transport, manifest: manifest) else {
                continue
            }
            addons.append(addon)
        }

        // Cinemeta is not removable: an empty or unreadable list must not lose it.
        if !addons.contains(where: { !$0.isRemovable }), let cinemeta = Self.cinemetaAddon {
            addons.insert(cinemeta, at: 0)
        }

        var needsSave = false
        if !defaults.bool(forKey: Self.torrentioDefaultedKey) {
            if !addons.contains(where: { $0.id == Self.torrentioID }), let torrentio = Self.torrentioAddon {
                addons.append(torrentio)
            }
            defaults.set(true, forKey: Self.torrentioDefaultedKey)
            needsSave = true
        }
        // Added once for existing libraries too; removing it afterwards sticks.
        if !defaults.bool(forKey: Self.openSubtitlesDefaultedKey) {
            if !addons.contains(where: { $0.id == Self.openSubtitlesID }), let subtitles = Self.openSubtitlesAddon {
                addons.append(subtitles)
            }
            defaults.set(true, forKey: Self.openSubtitlesDefaultedKey)
            needsSave = true
        }

        installedAddons = addons
        if needsSave {
            persistInstalledAddons()
        }
    }

    private func persistInstalledAddons() {
        let serialized: [[String: Any]] = installedAddons.map { addon in
            [
                "transportUrl": addon.transportURL,
                "manifest": addon.manifest,
            ]
        }
        defaults.set(serialized, forKey: Self.defaultsKey)
    }

    private func saveInstalledAddons() {
        persistInstalledAddons()
        store?.installed = installedAddons
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    // MARK: - Pure Parsing & URL Helpers

    nonisolated public static func transportURL(for address: String) -> String? {
        var trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("stremio://") {
            trimmed = "https://" + trimmed.dropFirst("stremio://".count)
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix("/configure") {
            trimmed = String(trimmed.dropLast("/configure".count)) + "/manifest.json"
        } else if !trimmed.hasSuffix("manifest.json") {
            trimmed += "/manifest.json"
        }

        guard let url = urlWithPipeSupport(trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else {
            return nil
        }
        return trimmed
    }

    public static func addon(transportURL: String, manifest: Data) throws -> AddonInfo {
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: manifest, options: .fragmentsAllowed)
        } catch {
            throw AddonError(title: "Not a valid response", detail: "The server did not return valid JSON.")
        }

        guard let dict = json as? [String: Any],
              let id = dict["id"] as? String, !id.isEmpty,
              let name = dict["name"] as? String, !name.isEmpty,
              let version = dict["version"] as? String, !version.isEmpty,
              let rawResources = dict["resources"] as? [Any], !rawResources.isEmpty else {
            throw AddonError(title: "This isn't an add-on", detail: "The response is missing required add-on manifest fields.")
        }

        var resources: [String] = []
        var seenResources: Set<String> = []
        for entry in rawResources {
            let resourceName: String
            if let str = entry as? String {
                guard !str.isEmpty else {
                    throw AddonError(title: "This isn't an add-on", detail: "The manifest lists an empty resource.")
                }
                resourceName = str
            } else if let obj = entry as? [String: Any],
                      let nameVal = obj["name"] as? String, !nameVal.isEmpty {
                resourceName = nameVal
            } else {
                throw AddonError(title: "This isn't an add-on", detail: "The manifest has an invalid resource entry.")
            }
            if seenResources.insert(resourceName).inserted {
                resources.append(resourceName)
            }
        }

        guard !resources.isEmpty else {
            throw AddonError(title: "This isn't an add-on", detail: "The manifest does not list any resources.")
        }

        let summary: String? = if let desc = dict["description"] as? String, !desc.isEmpty { desc } else { nil }
        let logoURL = httpURL(from: dict["logo"])
        let backgroundURL = httpURL(from: dict["background"])
        let types = (dict["types"] as? [Any])?.compactMap { $0 as? String } ?? []

        var configureURL: URL?
        var requiresConfiguration = false
        if let hints = dict["behaviorHints"] as? [String: Any] {
            if let configurable = hints["configurable"] as? Bool, configurable {
                configureURL = urlWithPipeSupport(baseURLString(for: transportURL) + "/configure")
            }
            if let required = hints["configurationRequired"] as? Bool {
                requiresConfiguration = required
            }
        }

        return AddonInfo(
            id: id,
            name: name,
            version: version,
            summary: summary,
            logoURL: logoURL,
            backgroundURL: backgroundURL,
            transportURL: transportURL,
            types: types,
            resources: resources,
            configureURL: configureURL,
            requiresConfiguration: requiresConfiguration,
            isRemovable: id != cinemetaID,
            manifest: manifest
        )
    }

    static func addonsFromCatalogData(_ data: Data) throws -> [AddonInfo] {
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AddonError(title: "Not a valid response", detail: "The catalog did not return valid JSON.")
        }
        guard let dict = json as? [String: Any],
              let entries = dict["addons"] as? [Any] else {
            throw AddonError(title: "Not a valid response", detail: "The catalog response did not contain an add-ons list.")
        }

        var result: [AddonInfo] = []
        var seenIDs: Set<String> = []
        let usableResources: Set<String> = ["catalog", "meta", "stream"]

        for entry in entries {
            guard let item = entry as? [String: Any],
                  let transportUrl = item["transportUrl"] as? String,
                  transportUrl.hasSuffix("manifest.json"),
                  let url = urlWithPipeSupport(transportUrl),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host()?.lowercased(),
                  !host.isEmpty,
                  host != "localhost",
                  host != "127.0.0.1",
                  host != "::1",
                  host != "[::1]",
                  !host.hasSuffix(".local"),
                  let manifestObj = item["manifest"] as? [String: Any],
                  let manifestData = try? JSONSerialization.data(withJSONObject: manifestObj),
                  let addon = try? addon(transportURL: transportUrl, manifest: manifestData),
                  addon.resources.contains(where: { usableResources.contains($0) }),
                  seenIDs.insert(addon.id).inserted else {
                continue
            }
            result.append(addon)
        }
        return result
    }

    static func communityAddons(_ addons: [AddonInfo]) -> [AddonInfo] {
        guard let torrentio = torrentioAddon,
              !addons.contains(where: { $0.id == torrentio.id }) else {
            return addons
        }
        return [torrentio] + addons
    }

    // MARK: - Private Helpers

    nonisolated private static func urlWithPipeSupport(_ string: String) -> URL? {
        guard !string.isEmpty else { return nil }
        if let url = URL(string: string) { return url }
        if string.contains("|") {
            return URL(string: string.replacingOccurrences(of: "|", with: "%7C"))
        }
        return nil
    }

    nonisolated private static func httpURL(from value: Any?) -> URL? {
        guard let str = value as? String, !str.isEmpty,
              let url = urlWithPipeSupport(str),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    nonisolated private static func baseURLString(for transportURL: String) -> String {
        var base = transportURL
        if base.hasSuffix("/manifest.json") {
            base.removeLast("/manifest.json".count)
        } else if base.hasSuffix("manifest.json") {
            base.removeLast("manifest.json".count)
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        return base
    }

    private func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cannotFindHost, .dnsLookupFailed:
                let host = error.failingURL?.host() ?? url.host() ?? "the server"
                throw AddonError(
                    title: "Couldn't reach \(host)",
                    detail: "Check the address, or your internet connection."
                )
            case .notConnectedToInternet:
                throw AddonError(
                    title: "You're offline",
                    detail: "Check your internet connection and try again."
                )
            default:
                let host = error.failingURL?.host() ?? url.host() ?? "the server"
                throw AddonError(
                    title: "Couldn't reach \(host)",
                    detail: error.localizedDescription
                )
            }
        } catch {
            throw AddonError(
                title: "Couldn't reach \(url.host() ?? "the server")",
                detail: error.localizedDescription
            )
        }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw AddonError(
                title: "The add-on answered with error \(http.statusCode)",
                detail: "Try again in a moment."
            )
        }
        return data
    }

    private func fetchCatalog(from url: URL) async -> Result<[AddonInfo], AddonError> {
        do {
            let data = try await fetchData(from: url)
            let addons = try Self.addonsFromCatalogData(data)
            return .success(addons)
        } catch let error as AddonError {
            return .failure(error)
        } catch {
            return .failure(AddonError(title: "Couldn't load the add-on catalogs", detail: error.localizedDescription))
        }
    }
}
