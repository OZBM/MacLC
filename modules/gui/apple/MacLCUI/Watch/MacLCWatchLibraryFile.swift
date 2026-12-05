/*****************************************************************************
 * MacLCWatchLibraryFile.swift: Watch history, resume points and favorites JSON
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

public final class MacLCWatchLibraryFile {
    public static let didChangeNotification = Notification.Name("MacLCWatchLibraryDidChange")
    public static let watchedFraction = 0.92
    public static let minimumPosition: TimeInterval = 15.0

    private static let fileVersion = 1
    private static let minimumRemaining: TimeInterval = 30.0
    private static let continueWatchingLimit = 30
    private static let pendingEpisodeListsLimit = 50
    private static let writeDelay: Duration = .milliseconds(1500)

    public static var defaultFileURL: URL {
        let fm = FileManager.default
        let directory: URL
        if let override = ProcessInfo.processInfo.environment["MACLC_WATCH_DATA_DIR"], !override.isEmpty {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            directory = support
                .appendingPathComponent("MacLC", isDirectory: true)
                .appendingPathComponent("Watch", isDirectory: true)
        }
        return directory.appendingPathComponent("library.json")
    }

    public let fileURL: URL
    public var now: () -> Date
    public var onChange: (() -> Void)?
    public private(set) var writeCount = 0

    private var titles: [String: [String: Any]] = [:]
    private var rootExtras: [String: Any] = [:]
    private var orphans: [Any] = []
    private var entryCache: [String: WatchEntry] = [:]
    private var pendingEpisodes: [String: [[String: Any]]] = [:]
    private var unwatchedKeys: Set<String> = []
    private var isReadOnly = false
    private var isDirty = false
    private var writeTask: Task<Void, Never>?

    public init(fileURL: URL = MacLCWatchLibraryFile.defaultFileURL, now: @escaping () -> Date = { .now }) {
        self.fileURL = fileURL
        self.now = now
        load()
    }

    deinit {
        writeTask?.cancel()
    }

    // MARK: - Loading & Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
            return
        }
        let parsed = try? JSONSerialization.jsonObject(with: data)
        guard let root = parsed as? [String: Any] else {
            moveBadFile()
            return
        }
        if let rawTitles = root["titles"], !(rawTitles is [Any]) {
            moveBadFile()
            return
        }

        if let version = root["version"] as? Int, version > Self.fileVersion {
            isReadOnly = true
        }

        for (key, value) in root where key != "titles" {
            rootExtras[key] = value
        }

        let rawTitles = (root["titles"] as? [Any]) ?? []
        for raw in rawTitles {
            guard var dict = raw as? [String: Any],
                  let id = dict["id"] as? String, !id.isEmpty,
                  titles[id] == nil else {
                orphans.append(raw)
                continue
            }
            for listKey in ["progress", "episodes"] {
                if let list = dict[listKey] {
                    if let array = list as? [Any] {
                        dict[listKey] = array.compactMap { $0 as? [String: Any] }
                    } else {
                        dict.removeValue(forKey: listKey)
                    }
                }
            }
            titles[id] = dict
        }
    }

    private func moveBadFile() {
        let fm = FileManager.default
        let badURL = fileURL.appendingPathExtension("bad")
        try? fm.removeItem(at: badURL)
        try? fm.moveItem(at: fileURL, to: badURL)
    }

    private func serializedData() -> Data? {
        var root = rootExtras
        root["version"] = Self.fileVersion
        var titleList: [Any] = titles.keys.sorted().compactMap { titles[$0] }
        titleList.append(contentsOf: orphans)
        root["titles"] = titleList
        guard JSONSerialization.isValidJSONObject(root) else { return nil }
        return try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    public func flush() {
        writeTask?.cancel()
        writeTask = nil
        guard isDirty, !isReadOnly else { return }
        guard let data = serializedData() else {
            isDirty = false
            return
        }
        isDirty = false
        let fm = FileManager.default
        try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try data.write(to: fileURL, options: .atomic)
            writeCount += 1
        } catch {
            isDirty = true
        }
    }

    private func scheduleWrite() {
        isDirty = true
        guard !isReadOnly, writeTask == nil else { return }
        writeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.writeDelay)
            guard !Task.isCancelled, let self else { return }
            self.writeTask = nil
            self.flush()
        }
    }

    private func noteChanged(titleIDs: [String]?) {
        if let titleIDs {
            for id in titleIDs {
                entryCache.removeValue(forKey: id)
            }
        } else {
            entryCache.removeAll()
        }
        scheduleWrite()
        onChange?()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    // MARK: - Lookup

    public func entry(for titleID: String) -> WatchEntry? {
        if let cached = entryCache[titleID] {
            return cached
        }
        guard let dict = titles[titleID],
              let meta = dict["meta"] as? [String: Any],
              let title = Self.title(fromRawMeta: meta, addonTransportURL: (dict["addon"] as? String) ?? "") else {
            return nil
        }
        let built = buildEntry(title: title, dict: dict, now: now())
        entryCache[titleID] = built
        return built
    }

    public func progress(for titleID: String, videoID: String? = nil) -> WatchProgress? {
        guard let entry = entry(for: titleID) else { return nil }
        guard let videoID else { return entry.progress.first }
        return entry.progress(for: videoID)
    }

    public func isFavorite(_ titleID: String) -> Bool {
        Self.number(titles[titleID]?["favorite"]) > 0
    }

    public func streamInfo(forTitle titleID: String, videoID: String) -> (mrl: String, label: String?)? {
        guard let list = titles[titleID]?["progress"] as? [[String: Any]],
              let p = list.first(where: { ($0["video"] as? String) == videoID }),
              let mrl = p["mrl"] as? String, !mrl.isEmpty else {
            return nil
        }
        let rawLabel = p["label"] as? String
        let label = (rawLabel?.isEmpty == false) ? rawLabel : nil
        return (mrl, label)
    }

    public func storedEpisodes(forTitle titleID: String) -> [WatchEpisode] {
        let rawList = (titles[titleID]?["episodes"] as? [[String: Any]]) ?? pendingEpisodes[titleID] ?? []
        return rawList.compactMap { ep in
            guard let id = ep["id"] as? String, !id.isEmpty else { return nil }
            let season = Int(Self.number(ep["s"]))
            let episode = Int(Self.number(ep["e"]))
            let name = (ep["n"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let releasedTS = Self.number(ep["released"])
            let released = releasedTS > 0 ? Date(timeIntervalSince1970: releasedTS) : nil
            return WatchEpisode(id: id, season: season, episode: episode, name: name, released: released)
        }
    }

    public func allEntries() -> [String: WatchEntry] {
        var result: [String: WatchEntry] = [:]
        for id in titles.keys {
            if let entry = entry(for: id) {
                result[id] = entry
            }
        }
        return result
    }

    public var historyEntries: [WatchEntry] {
        allSortedEntries(where: { !$0.progress.isEmpty }) { a, b in
            (a.lastPlayed ?? .distantPast) > (b.lastPlayed ?? .distantPast)
        }
    }

    public var continueWatchingEntries: [WatchEntry] {
        let list = allSortedEntries(where: { $0.resume != nil }) { a, b in
            (a.lastPlayed ?? .distantPast) > (b.lastPlayed ?? .distantPast)
        }
        return Array(list.prefix(Self.continueWatchingLimit))
    }

    public var favoriteEntries: [WatchEntry] {
        allSortedEntries(where: { $0.isFavorite }) { a, b in
            (a.favoriteDate ?? .distantPast) > (b.favoriteDate ?? .distantPast)
        }
    }

    private func allSortedEntries(
        where predicate: (WatchEntry) -> Bool,
        by areInOrder: (WatchEntry, WatchEntry) -> Bool
    ) -> [WatchEntry] {
        var list: [WatchEntry] = []
        for id in titles.keys.sorted() {
            if let entry = entry(for: id), predicate(entry) {
                list.append(entry)
            }
        }
        list.sort(by: areInOrder)
        return list
    }

    public func canResume(_ progress: WatchProgress) -> Bool {
        guard !progress.isWatched, progress.position >= Self.minimumPosition else {
            return false
        }
        return progress.duration <= 0 || (progress.duration - progress.position) >= Self.minimumRemaining
    }

    // MARK: - Recording & Mutations

    public func recordPosition(
        _ position: TimeInterval,
        duration: TimeInterval,
        for title: WatchTitle,
        videoID: String? = nil,
        season: Int = 0,
        episode: Int = 0,
        episodeName: String? = nil,
        streamMRL: String? = nil,
        streamLabel: String? = nil,
        rawMeta: [String: Any]? = nil
    ) {
        let cleanPos = Self.cleanSeconds(position)
        let cleanDur = Self.cleanSeconds(duration)
        let resolvedVideoID = (videoID?.isEmpty == false) ? videoID! : title.id
        let key = Self.progressKey(titleID: title.id, videoID: resolvedVideoID)

        if unwatchedKeys.contains(key) {
            if cleanPos >= Self.minimumPosition {
                return
            }
            unwatchedKeys.remove(key)
        }

        let existingTitle = titles[title.id]
        let existingProgressList = (existingTitle?["progress"] as? [[String: Any]]) ?? []
        let existingIndex = existingProgressList.firstIndex { ($0["video"] as? String) == resolvedVideoID }

        if existingIndex == nil && cleanPos < Self.minimumPosition {
            return
        }

        var titleDict = ensureTitleDict(for: title, rawMeta: rawMeta)
        var progressList = (titleDict["progress"] as? [[String: Any]]) ?? []
        let idx: Int
        if let existingIndex {
            idx = existingIndex
        } else {
            progressList.append(["video": resolvedVideoID])
            idx = progressList.count - 1
        }

        var entryDict = progressList[idx]
        entryDict["s"] = season
        entryDict["e"] = episode
        if let episodeName, !episodeName.isEmpty {
            entryDict["n"] = episodeName
        }
        if cleanDur > 0 {
            entryDict["dur"] = cleanDur
        }
        entryDict["last"] = now().timeIntervalSince1970
        if let streamMRL, !streamMRL.isEmpty {
            entryDict["mrl"] = streamMRL
        }
        if let streamLabel, !streamLabel.isEmpty {
            entryDict["label"] = streamLabel
        }

        if (entryDict["watched"] as? Bool) == true && cleanPos < Self.minimumPosition {
            entryDict.removeValue(forKey: "watched")
        }
        if (entryDict["watched"] as? Bool) != true {
            entryDict["pos"] = cleanPos
            let knownDuration = Self.number(entryDict["dur"])
            if knownDuration > 0 && cleanPos >= Self.watchedFraction * knownDuration {
                entryDict["watched"] = true
            }
        }

        progressList[idx] = entryDict
        titleDict["progress"] = progressList
        titles[title.id] = titleDict
        noteChanged(titleIDs: [title.id])
    }

    public func recordPosition(
        _ position: TimeInterval,
        duration: TimeInterval,
        for title: WatchTitle,
        episode: WatchEpisode?,
        streamMRL: String? = nil,
        streamLabel: String? = nil,
        rawMeta: [String: Any]? = nil
    ) {
        recordPosition(
            position,
            duration: duration,
            for: title,
            videoID: episode?.id,
            season: episode?.season ?? 0,
            episode: episode?.episode ?? 0,
            episodeName: episode?.name,
            streamMRL: streamMRL,
            streamLabel: streamLabel,
            rawMeta: rawMeta
        )
    }

    public func markWatched(
        _ watched: Bool,
        for title: WatchTitle,
        episodes: [WatchEpisode] = [],
        rawMeta: [String: Any]? = nil
    ) {
        let targets: [WatchEpisode?]
        if !episodes.isEmpty {
            targets = episodes.map { Optional($0) }
        } else if title.isSeries {
            let stored = storedEpisodes(forTitle: title.id)
            if !stored.isEmpty {
                targets = stored.map { Optional($0) }
            } else if !watched {
                removeFromHistory(title.id)
                return
            } else {
                targets = [nil]
            }
        } else {
            targets = [nil]
        }

        var changed = false
        for ep in targets {
            let videoID = (ep?.id.isEmpty == false) ? ep!.id : title.id
            let key = Self.progressKey(titleID: title.id, videoID: videoID)
            if watched {
                unwatchedKeys.remove(key)
                var titleDict = ensureTitleDict(for: title, rawMeta: rawMeta)
                var progressList = (titleDict["progress"] as? [[String: Any]]) ?? []
                let idx: Int
                if let existingIdx = progressList.firstIndex(where: { ($0["video"] as? String) == videoID }) {
                    idx = existingIdx
                } else {
                    progressList.append(["video": videoID])
                    idx = progressList.count - 1
                }
                var p = progressList[idx]
                p["s"] = ep?.season ?? 0
                p["e"] = ep?.episode ?? 0
                if let epName = ep?.name, !epName.isEmpty {
                    p["n"] = epName
                }
                let duration = Self.number(p["dur"])
                p["pos"] = duration > 0 ? duration : Self.number(p["pos"])
                p["watched"] = true
                p["last"] = now().timeIntervalSince1970
                progressList[idx] = p
                titleDict["progress"] = progressList
                titles[title.id] = titleDict
                changed = true
            } else {
                if var titleDict = titles[title.id],
                   var progressList = titleDict["progress"] as? [[String: Any]],
                   let existingIdx = progressList.firstIndex(where: { ($0["video"] as? String) == videoID }) {
                    progressList.remove(at: existingIdx)
                    titleDict["progress"] = progressList
                    titles[title.id] = titleDict
                    unwatchedKeys.insert(key)
                    changed = true
                }
            }
        }

        if changed {
            prune(title.id)
            noteChanged(titleIDs: [title.id])
        }
    }

    public func updateEpisodes(_ episodes: [WatchEpisode], for title: WatchTitle) {
        guard !episodes.isEmpty, title.type != "movie" else { return }
        let serialized: [[String: Any]] = episodes.map { ep in
            var dict: [String: Any] = [
                "id": ep.id,
                "s": ep.season,
                "e": ep.episode,
            ]
            if let name = ep.name, !name.isEmpty {
                dict["n"] = name
            }
            if let released = ep.released {
                dict["released"] = released.timeIntervalSince1970
            }
            return dict
        }

        if var titleDict = titles[title.id] {
            let current = titleDict["episodes"] as? [[String: Any]]
            let same = current.map { NSDictionary(dictionary: ["e": $0]).isEqual(to: ["e": serialized]) } ?? false
            if !same {
                titleDict["episodes"] = serialized
                titles[title.id] = titleDict
                noteChanged(titleIDs: [title.id])
            }
        } else {
            if pendingEpisodes.count >= Self.pendingEpisodeListsLimit {
                pendingEpisodes.removeAll()
            }
            pendingEpisodes[title.id] = serialized
        }
    }

    public func setFavorite(_ favorite: Bool, for title: WatchTitle, rawMeta: [String: Any]? = nil) {
        let already = isFavorite(title.id)
        if favorite && !already {
            var titleDict = ensureTitleDict(for: title, rawMeta: rawMeta)
            titleDict["favorite"] = now().timeIntervalSince1970
            titles[title.id] = titleDict
            noteChanged(titleIDs: [title.id])
        } else if !favorite && already {
            if var titleDict = titles[title.id] {
                titleDict.removeValue(forKey: "favorite")
                titles[title.id] = titleDict
                prune(title.id)
                noteChanged(titleIDs: [title.id])
            }
        }
    }

    public func removeFromHistory(_ titleID: String) {
        guard var titleDict = titles[titleID],
              let progressList = titleDict["progress"] as? [[String: Any]],
              !progressList.isEmpty else {
            return
        }
        for p in progressList {
            let vid = (p["video"] as? String) ?? titleID
            unwatchedKeys.insert(Self.progressKey(titleID: titleID, videoID: vid))
        }
        titleDict.removeValue(forKey: "progress")
        titles[titleID] = titleDict
        prune(titleID)
        noteChanged(titleIDs: [titleID])
    }

    public func clearHistory() {
        var changed = false
        for id in Array(titles.keys) {
            guard var titleDict = titles[id],
                  let progressList = titleDict["progress"] as? [[String: Any]],
                  !progressList.isEmpty else {
                continue
            }
            for p in progressList {
                let vid = (p["video"] as? String) ?? id
                unwatchedKeys.insert(Self.progressKey(titleID: id, videoID: vid))
            }
            titleDict.removeValue(forKey: "progress")
            titles[id] = titleDict
            prune(id)
            changed = true
        }
        if changed {
            noteChanged(titleIDs: nil)
        }
    }

    // MARK: - Private Builders

    private func ensureTitleDict(for title: WatchTitle, rawMeta: [String: Any]?) -> [String: Any] {
        var dict: [String: Any]
        if let existing = titles[title.id] {
            dict = existing
            if let rawMeta {
                dict["meta"] = Self.metaDictionary(for: title, rawMeta: rawMeta)
            }
        } else {
            dict = ["id": title.id]
            if let pending = pendingEpisodes.removeValue(forKey: title.id) {
                dict["episodes"] = pending
            }
            dict["meta"] = Self.metaDictionary(for: title, rawMeta: rawMeta)
        }
        dict["type"] = title.type
        dict["addon"] = title.addonTransportURL
        return dict
    }

    private func prune(_ titleID: String) {
        guard let dict = titles[titleID] else { return }
        let progressCount = (dict["progress"] as? [Any])?.count ?? 0
        let fav = Self.number(dict["favorite"])
        if progressCount == 0 && fav <= 0 {
            titles.removeValue(forKey: titleID)
        }
    }

    private static func metaDictionary(for title: WatchTitle, rawMeta: [String: Any]?) -> [String: Any] {
        var meta = rawMeta ?? [:]
        if rawMeta == nil {
            meta["id"] = title.id
            meta["name"] = title.name
            if let releaseInfo = title.releaseInfo { meta["releaseInfo"] = releaseInfo }
            if let poster = title.posterURL?.absoluteString { meta["poster"] = poster }
            if let summary = title.summary { meta["description"] = summary }
            if let background = title.backgroundURL?.absoluteString { meta["background"] = background }
            if let logo = title.logoURL?.absoluteString { meta["logo"] = logo }
            if !title.genres.isEmpty { meta["genres"] = title.genres }
            if let imdbRating = title.imdbRating { meta["imdbRating"] = imdbRating }
            if let runtime = title.runtime { meta["runtime"] = runtime }
        }
        if (meta["type"] as? String)?.isEmpty != false {
            meta["type"] = title.type
        }
        return meta
    }

    static func title(fromRawMeta meta: [String: Any], addonTransportURL: String) -> WatchTitle? {
        guard let id = meta["id"] as? String, !id.isEmpty,
              let name = meta["name"] as? String, !name.isEmpty else {
            return nil
        }
        let type = (meta["type"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ""
        let releaseInfo: String? = if let rel = meta["releaseInfo"] as? String, !rel.isEmpty {
            rel
        } else if let yr = meta["year"] as? String, !yr.isEmpty {
            yr
        } else if let yr = meta["year"] as? NSNumber {
            yr.stringValue
        } else {
            nil
        }

        let posterURL = parseURL(meta["poster"])
        let backgroundURL = parseURL(meta["background"])
        let logoURL = parseURL(meta["logo"])
        let summary = (meta["description"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let genres = parseGenres(meta)
        let imdbRating: String? = if let r = meta["imdbRating"] as? String, !r.isEmpty {
            r
        } else if let r = meta["imdbRating"] as? NSNumber {
            r.stringValue
        } else {
            nil
        }
        let runtime: String? = if let rt = meta["runtime"] as? String, !rt.isEmpty {
            rt
        } else if let rt = meta["runtime"] as? NSNumber {
            rt.stringValue
        } else {
            nil
        }

        return WatchTitle(
            id: id,
            type: type,
            name: name,
            releaseInfo: releaseInfo,
            posterURL: posterURL,
            backgroundURL: backgroundURL,
            logoURL: logoURL,
            summary: summary,
            genres: genres,
            imdbRating: imdbRating,
            runtime: runtime,
            addonTransportURL: addonTransportURL
        )
    }

    private func buildEntry(title: WatchTitle, dict: [String: Any], now: Date) -> WatchEntry {
        let fav = Self.number(dict["favorite"])
        let isFav = fav > 0
        let favDate = isFav ? Date(timeIntervalSince1970: fav) : nil

        let rawProgress = (dict["progress"] as? [[String: Any]]) ?? []
        var progressItems: [WatchProgress] = rawProgress.map { raw in
            let videoID = (raw["video"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? title.id
            let season = Int(Self.number(raw["s"]))
            let episode = Int(Self.number(raw["e"]))
            let epName = (raw["n"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let pos = Self.cleanSeconds(Self.number(raw["pos"]))
            let dur = Self.cleanSeconds(Self.number(raw["dur"]))
            let watched = (raw["watched"] as? Bool) ?? false
            let lastPlayed = Date(timeIntervalSince1970: Self.number(raw["last"]))
            return WatchProgress(
                videoID: videoID,
                season: season,
                episode: episode,
                episodeName: epName,
                position: pos,
                duration: dur,
                isWatched: watched,
                lastPlayed: lastPlayed
            )
        }
        progressItems.sort { $0.lastPlayed > $1.lastPlayed }

        let latest = progressItems.first
        let lastPlayed = latest?.lastPlayed

        let nowSeconds = now.timeIntervalSince1970
        let rawEpisodes = (dict["episodes"] as? [[String: Any]]) ?? []
        struct StoredEpisode {
            let id: String
            let season: Int
            let episode: Int
            let name: String?
        }
        var releasedEpisodes: [StoredEpisode] = rawEpisodes.compactMap { raw in
            guard let id = raw["id"] as? String, !id.isEmpty else { return nil }
            let season = Int(Self.number(raw["s"]))
            guard season >= 1 else { return nil }
            let released = Self.number(raw["released"])
            if released > nowSeconds { return nil }
            let episode = Int(Self.number(raw["e"]))
            let name = (raw["n"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return StoredEpisode(id: id, season: season, episode: episode, name: name)
        }
        releasedEpisodes.sort {
            if $0.season != $1.season { return $0.season < $1.season }
            return $0.episode < $1.episode
        }

        let isSeries = title.type == "series" || dict["episodes"] is [Any]
        let watchedEpisodesCount = progressItems.filter { $0.isWatched && $0.season >= 1 }.count

        let progressByID = Dictionary(progressItems.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })

        let isWatched: Bool
        let entryFraction: Double
        if isSeries {
            isWatched = !releasedEpisodes.isEmpty && releasedEpisodes.allSatisfy { progressByID[$0.id]?.isWatched == true }
            entryFraction = 0
        } else {
            let movie = progressByID[title.id] ?? latest
            isWatched = movie?.isWatched == true
            if let movie, !movie.isWatched {
                entryFraction = movie.fraction
            } else {
                entryFraction = 0
            }
        }

        func makeResume(_ p: WatchProgress) -> WatchResume {
            let left = p.duration > 0 ? Self.timeLeftText(p.remaining) : "Resume"
            let detail = (isSeries && (p.season > 0 || p.episode > 0))
                ? "S\(p.season), E\(p.episode) · \(left)"
                : left
            return WatchResume(
                kind: .resume,
                videoID: p.videoID,
                season: p.season,
                episode: p.episode,
                episodeName: p.episodeName,
                progress: p,
                detailText: detail
            )
        }

        func makeNextUp(_ ep: StoredEpisode) -> WatchResume {
            let code = "S\(ep.season), E\(ep.episode)"
            let detail = ep.name.map { "Next: \(code) · \($0)" } ?? "Next: \(code)"
            return WatchResume(
                kind: .nextUp,
                videoID: ep.id,
                season: ep.season,
                episode: ep.episode,
                episodeName: ep.name,
                progress: nil,
                detailText: detail
            )
        }

        var resumeTarget: WatchResume?
        if let latest {
            if !isSeries {
                let movie = progressByID[title.id] ?? latest
                if canResume(movie) {
                    resumeTarget = makeResume(movie)
                }
            } else if canResume(latest) {
                resumeTarget = makeResume(latest)
            } else if let idx = releasedEpisodes.firstIndex(where: { $0.id == latest.videoID }) {
                if !latest.isWatched && latest.position < Self.minimumPosition {
                    resumeTarget = makeNextUp(releasedEpisodes[idx])
                } else {
                    for ep in releasedEpisodes.dropFirst(idx + 1) {
                        if let p = progressByID[ep.id] {
                            if p.isWatched { continue }
                            if canResume(p) {
                                resumeTarget = makeResume(p)
                                break
                            }
                        }
                        resumeTarget = makeNextUp(ep)
                        break
                    }
                }
            }
        }

        return WatchEntry(
            title: title,
            isFavorite: isFav,
            favoriteDate: favDate,
            lastPlayed: lastPlayed,
            progress: progressItems,
            isWatched: isWatched,
            fraction: entryFraction,
            watchedEpisodeCount: watchedEpisodesCount,
            resume: resumeTarget
        )
    }

    // MARK: - Helpers

    private static func progressKey(titleID: String, videoID: String) -> String {
        "\(titleID)\n\(videoID)"
    }

    private static func number(_ value: Any?) -> Double {
        if let d = value as? Double { return d.isFinite ? d : 0 }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : 0
        }
        return 0
    }

    private static func cleanSeconds(_ value: TimeInterval) -> TimeInterval {
        (value.isFinite && value > 0) ? value : 0
    }

    private static func timeLeftText(_ remaining: TimeInterval) -> String {
        var minutes = Int(ceil(remaining / 60.0))
        if minutes < 1 { minutes = 1 }
        if minutes < 60 { return "\(minutes) min left" }
        if minutes % 60 == 0 { return "\(minutes / 60) h left" }
        return "\(minutes / 60) h \(minutes % 60) min left"
    }

    private static func parseURL(_ value: Any?) -> URL? {
        guard let str = value as? String, !str.isEmpty else { return nil }
        if let url = URL(string: str) { return url }
        if str.contains("|") {
            return URL(string: str.replacingOccurrences(of: "|", with: "%7C"))
        }
        return nil
    }

    private static func parseGenres(_ dict: [String: Any]) -> [String] {
        if let arr = dict["genres"] as? [Any] {
            let list = arr.compactMap { $0 as? String }.filter { !$0.isEmpty }
            if !list.isEmpty { return list }
        }
        if let arr = dict["genre"] as? [Any] {
            let list = arr.compactMap { $0 as? String }.filter { !$0.isEmpty }
            if !list.isEmpty { return list }
        } else if let str = dict["genre"] as? String, !str.isEmpty {
            return [str]
        }
        return []
    }
}
