/*****************************************************************************
 * MacLCWatchSubtitles.swift: subtitles from subtitle add-ons for Watch playback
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

/* Installed add-ons with the "subtitles" resource (OpenSubtitles v3 by
 * default) answer GET <base>/subtitles/<type>/<video id>.json with
 * {"subtitles":[{"id","url","lang"}]}, lang in ISO 639-2. When a Watch stream
 * starts, the ones in the chosen language and the device's languages are
 * downloaded to Caches as "<id>.<alpha-2>.srt" (libvlc names a subtitle track
 * by the language between the last two dots of its file name) and added to
 * the player once the title plays; the chosen language is selected. */

import Foundation

nonisolated public struct WatchSubtitle: Hashable, Sendable {
    public var id: String
    public var url: URL
    /// ISO 639-1 code ("en"), nil when the add-on's code is unknown.
    public var language: String?
}

@MainActor
public enum MacLCWatchSubtitles {
    /// "" for Off, else an ISO 639-1 code; shared with the stream picker.
    public static let languageKey = "MacLCWatchSubtitleLanguage"
    nonisolated static let perLanguage = 3

    private static var task: Task<Void, Never>?

    /// Languages offered in the picker: the device's first, then common ones.
    public static var offeredLanguages: [String] {
        var list = deviceLanguages
        for code in ["en", "fr", "es", "de", "it", "pt", "nl", "pl", "ru", "tr", "ar", "he", "hi", "ja", "ko", "zh"]
        where !list.contains(code) { list.append(code) }
        return list
    }

    public static func displayName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    static var deviceLanguages: [String] {
        var list: [String] = []
        for identifier in Locale.preferredLanguages {
            if let code = Locale(identifier: identifier).language.languageCode?.identifier, !list.contains(code) {
                list.append(code)
            }
        }
        return list
    }

    /// ISO 639-2 (terminology or bibliographic, as OpenSubtitles writes it) to 639-1.
    nonisolated static func alpha2(_ code: String) -> String? {
        let code = code.lowercased()
        if code.count == 2 { return code }
        let bibliographic = ["fre": "fr", "ger": "de", "chi": "zh", "cze": "cs", "dut": "nl", "rum": "ro",
                             "gre": "el", "per": "fa", "scc": "sr", "pob": "pt", "alb": "sq", "arm": "hy",
                             "baq": "eu", "bur": "my", "geo": "ka", "ice": "is", "mac": "mk", "may": "ms",
                             "slo": "sk", "wel": "cy", "tib": "bo", "ze": "zh"]
        return bibliographic[code] ?? Locale.LanguageCode(code).identifier(.alpha2)
    }

    /// The subtitles to add, in order: up to `perLanguage` in `chosen`, then
    /// in each device language. The first is selected when `chosen` is set.
    nonisolated static func pick(_ all: [WatchSubtitle], chosen: String, device: [String]) -> [WatchSubtitle] {
        var wanted = device.filter { $0 != chosen }
        if !chosen.isEmpty { wanted.insert(chosen, at: 0) }
        return wanted.flatMap { language in all.filter { $0.language == language }.prefix(perLanguage) }
    }

    nonisolated static func parse(_ data: Data) -> [WatchSubtitle] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["subtitles"] as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let address = entry["url"] as? String, let url = URL(string: address) else { return nil }
            let id = (entry["id"] as? String) ?? (entry["id"] as? Int).map(String.init) ?? address
            return WatchSubtitle(id: id, url: url, language: (entry["lang"] as? String).flatMap(alpha2))
        }
    }

    nonisolated static func requestURL(transportURL: String, type: WatchMediaType, videoID: String) -> URL? {
        var base = transportURL
        if base.hasPrefix("stremio://") { base = "https://" + base.dropFirst("stremio://".count) }
        if base.hasSuffix("/manifest.json") { base.removeLast("/manifest.json".count) }
        let id = videoID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["/"])) ?? videoID
        return URL(string: "\(base)/subtitles/\(type)/\(id).json")
    }

    /// Fetches, downloads and adds the subtitles of what `store.play` just
    /// started. A new call cancels the previous one.
    public static func attach(app: MacLCAppModel, title: WatchTitle, episode: WatchEpisode?) {
        task?.cancel()
        let addons = app.addons.installed.filter {
            $0.providesSubtitles && ($0.types.isEmpty || $0.types.contains(title.type))
        }
        guard !addons.isEmpty else { return }
        let chosen = UserDefaults.standard.string(forKey: languageKey) ?? ""
        let device = deviceLanguages
        let videoID = episode?.id ?? title.id
        task = Task {
            var all: [WatchSubtitle] = []
            for addon in addons {
                guard let url = requestURL(transportURL: addon.transportURL, type: title.type, videoID: videoID),
                      let (data, _) = try? await URLSession.shared.data(from: url) else { continue }
                all += parse(data)
            }
            let files = await download(pick(all, chosen: chosen, device: device), videoID: videoID)
            guard !files.isEmpty, await waitUntilPlaying(app: app, name: title.name) else { return }
            for (index, file) in files.enumerated() {
                app.player.addSubtitleFile(file, select: index == 0 && !chosen.isEmpty)
            }
        }
    }

    nonisolated private static func download(_ subtitles: [WatchSubtitle], videoID: String) async -> [URL] {
        let folder = URL.cachesDirectory.appending(path: "MacLC/Subtitles", directoryHint: .isDirectory)
            .appending(path: videoID.replacingOccurrences(of: "/", with: "_"), directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        for subtitle in subtitles {
            let safeID = subtitle.id.filter { $0.isLetter || $0.isNumber }
            let file = folder.appending(path: "\(safeID).\(subtitle.language ?? "und").srt")
            if !FileManager.default.fileExists(atPath: file.path) {
                guard let (data, response) = try? await URLSession.shared.data(from: subtitle.url),
                      (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                      // shortcut: a full-length subtitle is 30 KB and more; smaller ones are
                      // fragments (a trailer, forced lines). Rank by add-on data if this misfires.
                      data.count >= 10_000,
                      (try? data.write(to: file)) != nil else { continue }
            }
            files.append(file)
        }
        return files
    }

    /// Waits (up to 10 minutes: a torrent can take a while) until the player
    /// plays the title, so the subtitles join its media, not the previous one.
    private static func waitUntilPlaying(app: MacLCAppModel, name: String) async -> Bool {
        for _ in 0..<1200 {
            if Task.isCancelled { return false }
            if app.player.state == .playing, app.player.current?.title.localizedCaseInsensitiveContains(name) == true {
                return true
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return false
    }
}
