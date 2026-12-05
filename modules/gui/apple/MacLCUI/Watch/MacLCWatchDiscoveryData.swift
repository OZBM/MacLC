/*****************************************************************************
 * MacLCWatchDiscoveryData.swift: The Edit pool, streaming services, genres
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

public struct MacLCWatchCollectionEntry: Hashable, Sendable {
    public var title: String
    public var year: Int
    public var type: WatchMediaType

    public init(title: String, year: Int, type: WatchMediaType) {
        self.title = title
        self.year = year
        self.type = type
    }
}

public struct MacLCWatchPoolCollection: Hashable, Sendable {
    public var collection: WatchCollection
    public var entries: [MacLCWatchCollectionEntry]

    public init(collection: WatchCollection, entries: [MacLCWatchCollectionEntry]) {
        self.collection = collection
        self.entries = entries
    }
}

public enum MacLCWatchDiscoveryData {
    public static let servicesAddonID = "pw.ers.netflix-catalog"

    // MARK: - The Edit Pool

    public static let pool: [MacLCWatchPoolCollection] = {
        collections(from: Data(editPoolJSON.utf8)) ?? []
    }()

    public static func collections(from data: Data) -> [MacLCWatchPoolCollection]? {
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawCollections = root["collections"] as? [Any] else {
            return nil
        }

        var result: [MacLCWatchPoolCollection] = []
        for item in rawCollections {
            guard let dict = item as? [String: Any],
                  let id = (dict["id"] as? String) ?? (dict["identifier"] as? String), !id.isEmpty,
                  let title = dict["title"] as? String, !title.isEmpty else {
                continue
            }

            let subtitle = (dict["subtitle"] as? String) ?? ""
            let kind = (dict["kind"] as? String) ?? ""
            let rawSymbol = (dict["symbolName"] as? String) ?? (dict["symbol"] as? String)
            let symbolName = (rawSymbol?.isEmpty == false) ? rawSymbol! : "film.fill"
            let rawTint = (dict["tintName"] as? String) ?? (dict["tint"] as? String)
            let tintName = (rawTint?.isEmpty == false) ? rawTint! : "blue"
            let sourceStr = (dict["sourceURL"] as? String) ?? (dict["source"] as? String)
            let sourceURL = (sourceStr?.isEmpty == false) ? URL(string: sourceStr!) : nil

            let rawEntries = (dict["entries"] as? [Any]) ?? (dict["items"] as? [Any]) ?? []
            var entries: [MacLCWatchCollectionEntry] = []
            for rawEntry in rawEntries {
                guard let entryDict = rawEntry as? [String: Any],
                      let entryTitle = (entryDict["title"] as? String) ?? (entryDict["name"] as? String),
                      !entryTitle.isEmpty else {
                    continue
                }
                let year: Int
                if let y = entryDict["year"] as? Int {
                    year = y
                } else if let y = entryDict["year"] as? NSNumber {
                    year = y.intValue
                } else if let yStr = entryDict["year"] as? String, let y = Int(yStr) {
                    year = y
                } else {
                    year = 0
                }
                guard year > 0,
                      let rawType = entryDict["type"] as? String else {
                    continue
                }
                let type = rawType.lowercased()
                guard type == "movie" || type == "series" else { continue }
                entries.append(MacLCWatchCollectionEntry(title: entryTitle, year: year, type: type))
            }

            let mediaType: WatchMediaType?
            if entries.isEmpty {
                mediaType = nil
            } else if entries.allSatisfy({ $0.type == "movie" }) {
                mediaType = "movie"
            } else if entries.allSatisfy({ $0.type == "series" }) {
                mediaType = "series"
            } else {
                mediaType = nil
            }

            let collection = WatchCollection(
                id: id,
                title: title,
                subtitle: subtitle,
                kind: kind,
                symbolName: symbolName,
                tintName: tintName,
                sourceURL: sourceURL,
                mediaType: mediaType,
                entryCount: entries.count
            )
            result.append(MacLCWatchPoolCollection(collection: collection, entries: entries))
        }
        return result
    }

    public static func entries(forCollectionID id: String) -> [MacLCWatchCollectionEntry] {
        pool.first { $0.collection.id == id }?.entries ?? []
    }

    // MARK: - Edit Rotation

    /// New collections every week, six at a time (MacLCWatchDiscovery.m matches).
    public static let editPeriodDays = 7
    public static let editCount = 6

    public static func edit(
        for type: WatchMediaType?,
        date: Date,
        count: Int = editCount,
        in sourcePool: [WatchCollection]? = nil
    ) -> [WatchCollection] {
        guard count > 0 else { return [] }
        var candidates = sourcePool ?? pool.map(\.collection)
        if let type, !type.isEmpty {
            candidates = candidates.filter { $0.mediaType == type }
        }
        guard !candidates.isEmpty else { return [] }
        if candidates.count <= count { return candidates }

        let periodIndex = periodIndex(for: date)
        return picks(from: candidates, count: count, targetPeriod: periodIndex)
    }

    public static func nextEditDate(after date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let anchor = anchorDate(in: calendar)
        let period = periodIndex(for: date, calendar: calendar, anchor: anchor)
        return calendar.date(byAdding: .day, value: (period + 1) * editPeriodDays, to: anchor) ?? date
    }

    private static func anchorDate(in calendar: Calendar) -> Date {
        let components = DateComponents(year: 2026, month: 1, day: 5, hour: 0, minute: 0, second: 0)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 1_767_571_200)
    }

    private static func periodIndex(
        for date: Date,
        calendar: Calendar = Calendar(identifier: .gregorian),
        anchor: Date? = nil
    ) -> Int {
        let anchorDate = anchor ?? self.anchorDate(in: calendar)
        let startOfDay = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: anchorDate, to: startOfDay).day ?? 0
        return Int(floor(Double(days) / Double(editPeriodDays)))
    }

    private static func splitMix64(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }

    private static func shuffle(_ candidates: [WatchCollection], seed: Int) -> [WatchCollection] {
        guard candidates.count > 1 else { return candidates }
        var shuffled = candidates
        var state = UInt64(bitPattern: Int64(seed)) ^ 0x517cc1b727220a95
        for i in stride(from: shuffled.count - 1, through: 1, by: -1) {
            let r = splitMix64(&state)
            let j = Int(r % UInt64(i + 1))
            shuffled.swapAt(i, j)
        }
        return shuffled
    }

    private static func pick(
        from candidates: [WatchCollection],
        avoiding previousPicks: [WatchCollection],
        seed: Int,
        count: Int
    ) -> [WatchCollection] {
        if candidates.count <= count { return candidates }
        let prevIDs = Set(previousPicks.map(\.id))
        let available = candidates.filter { !prevIDs.contains($0.id) }
        if available.count >= count {
            return Array(shuffle(available, seed: seed).prefix(count))
        }
        var result = available
        let needed = count - available.count
        let shuffledPrev = shuffle(previousPicks, seed: seed)
        result.append(contentsOf: shuffledPrev.prefix(needed))
        return result
    }

    private static func picks(
        from candidates: [WatchCollection],
        count: Int,
        targetPeriod: Int
    ) -> [WatchCollection] {
        if candidates.count <= count { return candidates }
        var picks = pick(from: candidates, avoiding: [], seed: 0, count: count)
        if targetPeriod >= 1 {
            for p in 1...targetPeriod {
                picks = pick(from: candidates, avoiding: picks, seed: p, count: count)
            }
        } else if targetPeriod <= -1 {
            for p in stride(from: -1, through: targetPeriod, by: -1) {
                picks = pick(from: candidates, avoiding: picks, seed: p, count: count)
            }
        }
        return picks
    }

    // MARK: - Title Matching

    public static func normalizeTitle(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        let folded = string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let punct = CharacterSet.punctuationCharacters
        let noPunctScalars = folded.unicodeScalars.filter { !punct.contains($0) }
        var trimmed = String(String.UnicodeScalarView(noPunctScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("the ") {
            trimmed = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public static func matchEntry(
        _ entry: MacLCWatchCollectionEntry,
        in titles: [WatchTitle]
    ) -> WatchTitle? {
        guard !titles.isEmpty else { return nil }
        let entryNorm = normalizeTitle(entry.title)
        let exactYear = "\(entry.year)"
        let prevYear = "\(entry.year - 1)"
        let nextYear = "\(entry.year + 1)"

        var bestItem: WatchTitle?
        var bestRank = Int.max

        for title in titles {
            guard title.type == entry.type else { continue }

            let itemNorm = normalizeTitle(title.name)
            let titleEqual = itemNorm == entryNorm
            let titleContains = !titleEqual && !entryNorm.isEmpty && itemNorm.contains(entryNorm)
            guard titleEqual || titleContains else { continue }

            let rel = title.releaseInfo ?? ""
            let isExactYear = rel.hasPrefix(exactYear)
            let isOffByOne = !isExactYear && (rel.hasPrefix(prevYear) || rel.hasPrefix(nextYear))
            guard isExactYear || isOffByOne else { continue }

            let rank: Int
            switch (titleEqual, isExactYear) {
            case (true, true): rank = 0
            case (true, false): rank = 1
            case (false, true): rank = 2
            case (false, false): rank = 3
            }

            if rank < bestRank {
                bestRank = rank
                bestItem = title
                if bestRank == 0 { break }
            }
        }
        return bestItem
    }

    // MARK: - Known Streaming Services

    public static let knownServices: [WatchService] = [
        WatchService(code: "nfx", name: "Netflix", types: ["movie", "series"]),
        WatchService(code: "atp", name: "Apple TV+", types: ["movie", "series"]),
        WatchService(code: "dnp", name: "Disney+", types: ["movie", "series"]),
        WatchService(code: "amp", name: "Prime Video", types: ["movie", "series"]),
        WatchService(code: "hbm", name: "HBO Max", types: ["movie", "series"]),
        WatchService(code: "hlu", name: "Hulu", types: ["movie", "series"]),
        WatchService(code: "pmp", name: "Paramount+", types: ["movie", "series"]),
        WatchService(code: "pcp", name: "Peacock", types: ["movie", "series"]),
        WatchService(code: "cru", name: "Crunchyroll", types: ["movie", "series"]),
        WatchService(code: "mbi", name: "MUBI", types: ["movie"]),
        WatchService(code: "crc", name: "Criterion Channel", types: ["movie"]),
        WatchService(code: "cpd", name: "Canal+", types: ["movie", "series"]),
        WatchService(code: "sst", name: "SkyShowtime", types: ["movie", "series"]),
        WatchService(code: "bbc", name: "BBC iPlayer", types: ["movie", "series"]),
        WatchService(code: "stz", name: "Starz", types: ["movie", "series"]),
        WatchService(code: "shd", name: "Shudder", types: ["movie", "series"]),
        WatchService(code: "nfk", name: "Netflix Kids", types: ["movie", "series"]),
    ]

    public static func service(forCode code: String) -> WatchService? {
        knownServices.first { $0.code == code }
    }

    public static func servicesAddonAddress(forCodes codes: [String], country: String) -> String {
        let joinedCodes = codes.joined(separator: ",")
        let rawString = "\(joinedCodes)::\(country)"
        let b64 = Data(rawString.utf8).base64EncodedString()
        let escaped = b64.replacingOccurrences(of: "/", with: "%2F")
        return "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club/\(escaped)/manifest.json"
    }

    public static func decodedServicesConfiguration(fromTransportURL urlString: String) -> (codes: [String], country: String?)? {
        guard let manifestRange = urlString.range(of: "/manifest.json", options: .backwards) else {
            return nil
        }
        let prefix = urlString[..<manifestRange.lowerBound]
        guard let lastSlash = prefix.lastIndex(of: "/") else { return nil }
        let rawSegment = String(prefix[prefix.index(after: lastSlash)...])
        guard !rawSegment.isEmpty else { return nil }
        let segment = rawSegment.removingPercentEncoding ?? rawSegment
        guard let data = Data(base64Encoded: segment, options: .ignoreUnknownCharacters),
              let decoded = String(data: data, encoding: .utf8) else {
            return nil
        }
        let parts = decoded.components(separatedBy: ":")
        guard !parts.isEmpty else { return nil }
        let providers = parts[0]
        let codes: [String] = providers.isEmpty
            ? []
            : providers.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let country = (parts.count >= 3 && !parts[2].isEmpty) ? parts[2] : nil
        return (codes, country)
    }

    // MARK: - Genres

    public static func genres(for type: WatchMediaType?, in catalogs: [WatchCatalog]) -> [String] {
        let targetType = type ?? "movie"
        return catalogs.first { !$0.isServiceCatalog && $0.type == targetType && $0.isTop }?.genres ?? []
    }

    public static func symbolName(forGenre genre: String) -> String {
        genreSymbols[genre.lowercased()] ?? "film.fill"
    }

    public static func tintName(forGenre genre: String) -> String {
        genreTints[genre.lowercased()] ?? "blue"
    }

    private static let genreSymbols: [String: String] = [
        "action": "bolt.fill",
        "adventure": "map.fill",
        "animation": "paintpalette.fill",
        "biography": "person.text.rectangle.fill",
        "comedy": "face.smiling.inverse",
        "crime": "magnifyingglass",
        "documentary": "video.fill",
        "drama": "theatermasks.fill",
        "family": "figure.2.and.child.holdinghands",
        "fantasy": "wand.and.stars",
        "history": "building.columns.fill",
        "horror": "moon.haze.fill",
        "music": "music.note",
        "mystery": "questionmark.circle.fill",
        "romance": "heart.fill",
        "sci-fi": "sparkles",
        "sport": "sportscourt.fill",
        "thriller": "eye.fill",
        "war": "shield.fill",
        "western": "sun.dust.fill",
        "reality-tv": "camera.fill",
        "talk show": "mic.fill",
        "game-show": "gamecontroller.fill",
        "news": "newspaper.fill",
    ]

    private static let genreTints: [String: String] = [
        "action": "orange",
        "comedy": "yellow",
        "horror": "indigo",
        "romance": "pink",
        "sci-fi": "cyan",
        "drama": "purple",
        "documentary": "green",
        "thriller": "red",
        "animation": "mint",
        "family": "teal",
        "fantasy": "purple",
        "crime": "brown",
        "war": "brown",
        "western": "orange",
        "history": "brown",
        "mystery": "indigo",
        "adventure": "green",
        "biography": "blue",
        "sport": "blue",
        "music": "pink",
    ]

    // MARK: - Pool JSON (mirrored from MacLCWatchCollectionsPool.m)

    private static let editPoolJSON = #"""
    {"version":1,"collections":[{"id":"best-picture-winners","title":"Best Picture Winners","subtitle":"Sixteen winners of the Academy Award for Best Picture since 2000.","kind":"award","symbol":"trophy.fill","tint":"yellow","source":"https://en.wikipedia.org/wiki/Academy_Award_for_Best_Picture","items":[{"title":"Gladiator","year":2000,"type":"movie"},{"title":"A Beautiful Mind","year":2001,"type":"movie"},{"title":"Chicago","year":2002,"type":"movie"},{"title":"The Lord of the Rings: The Return of the King","year":2003,"type":"movie"},{"title":"Million Dollar Baby","year":2004,"type":"movie"},{"title":"The Departed","year":2006,"type":"movie"},{"title":"No Country for Old Men","year":2007,"type":"movie"},{"title":"Slumdog Millionaire","year":2008,"type":"movie"},{"title":"The King's Speech","year":2010,"type":"movie"},{"title":"The Artist","year":2011,"type":"movie"},{"title":"Argo","year":2012,"type":"movie"},{"title":"12 Years a Slave","year":2013,"type":"movie"},{"title":"Spotlight","year":2015,"type":"movie"},{"title":"Moonlight","year":2016,"type":"movie"},{"title":"Parasite","year":2019,"type":"movie"},{"title":"Oppenheimer","year":2023,"type":"movie"}]},{"id":"palme-dor-winners","title":"Palme d'Or Winners","subtitle":"Fifteen winners of the Cannes Film Festival’s top prize since 2000.","kind":"award","symbol":"sparkles","tint":"orange","source":"https://en.wikipedia.org/wiki/Palme_d%27Or","items":[{"title":"Dancer in the Dark","year":2000,"type":"movie"},{"title":"The Pianist","year":2002,"type":"movie"},{"title":"The Wind That Shakes the Barley","year":2006,"type":"movie"},{"title":"4 Months, 3 Weeks and 2 Days","year":2007,"type":"movie"},{"title":"The Class","year":2008,"type":"movie"},{"title":"The White Ribbon","year":2009,"type":"movie"},{"title":"Uncle Boonmee Who Can Recall His Past Lives","year":2010,"type":"movie"},{"title":"The Tree of Life","year":2011,"type":"movie"},{"title":"Amour","year":2012,"type":"movie"},{"title":"Blue Is the Warmest Colour","year":2013,"type":"movie"},{"title":"Winter Sleep","year":2014,"type":"movie"},{"title":"I, Daniel Blake","year":2016,"type":"movie"},{"title":"The Square","year":2017,"type":"movie"},{"title":"Shoplifters","year":2018,"type":"movie"},{"title":"Anatomy of a Fall","year":2023,"type":"movie"}]},{"id":"best-international-feature","title":"Best International Feature","subtitle":"Winners of the Academy Award for Best International Feature Film.","kind":"award","symbol":"globe.europe.africa.fill","tint":"teal","source":"https://en.wikipedia.org/wiki/Academy_Award_for_Best_International_Feature_Film","items":[{"title":"Crouching Tiger, Hidden Dragon","year":2000,"type":"movie"},{"title":"No Man's Land","year":2001,"type":"movie"},{"title":"The Sea Inside","year":2004,"type":"movie"},{"title":"The Lives of Others","year":2006,"type":"movie"},{"title":"The Counterfeiters","year":2007,"type":"movie"},{"title":"Departures","year":2008,"type":"movie"},{"title":"The Secret in Their Eyes","year":2009,"type":"movie"},{"title":"A Separation","year":2011,"type":"movie"},{"title":"The Great Beauty","year":2013,"type":"movie"},{"title":"Ida","year":2013,"type":"movie"},{"title":"Son of Saul","year":2015,"type":"movie"},{"title":"A Fantastic Woman","year":2017,"type":"movie"},{"title":"Roma","year":2018,"type":"movie"},{"title":"Another Round","year":2020,"type":"movie"},{"title":"Drive My Car","year":2021,"type":"movie"}]},{"id":"bafta-best-film","title":"BAFTA Best Film Winners","subtitle":"British Academy Film Award recipients for Best Film across the decades.","kind":"award","symbol":"theatermasks.fill","tint":"purple","source":"https://en.wikipedia.org/wiki/BAFTA_Award_for_Best_Film","items":[{"title":"Goodfellas","year":1990,"type":"movie"},{"title":"Schindler's List","year":1993,"type":"movie"},{"title":"The Lord of the Rings: The Fellowship of the Ring","year":2001,"type":"movie"},{"title":"The Aviator","year":2004,"type":"movie"},{"title":"Brokeback Mountain","year":2005,"type":"movie"},{"title":"The Queen","year":2006,"type":"movie"},{"title":"Atonement","year":2007,"type":"movie"},{"title":"Boyhood","year":2014,"type":"movie"},{"title":"The Revenant","year":2015,"type":"movie"},{"title":"La La Land","year":2016,"type":"movie"},{"title":"Three Billboards Outside Ebbing, Missouri","year":2017,"type":"movie"},{"title":"1917","year":2019,"type":"movie"},{"title":"Nomadland","year":2020,"type":"movie"},{"title":"The Power of the Dog","year":2021,"type":"movie"},{"title":"All Quiet on the Western Front","year":2022,"type":"movie"}]},{"id":"golden-lion-winners","title":"Golden Lion Winners","subtitle":"Fifteen winners of the Venice Film Festival’s Golden Lion since 2001.","kind":"award","symbol":"crown.fill","tint":"orange","source":"https://en.wikipedia.org/wiki/Golden_Lion","items":[{"title":"Monsoon Wedding","year":2001,"type":"movie"},{"title":"The Magdalene Sisters","year":2002,"type":"movie"},{"title":"The Return","year":2003,"type":"movie"},{"title":"Vera Drake","year":2004,"type":"movie"},{"title":"Still Life","year":2006,"type":"movie"},{"title":"Lust, Caution","year":2007,"type":"movie"},{"title":"The Wrestler","year":2008,"type":"movie"},{"title":"Lebanon","year":2009,"type":"movie"},{"title":"Somewhere","year":2010,"type":"movie"},{"title":"Pietà","year":2012,"type":"movie"},{"title":"Roma","year":2018,"type":"movie"},{"title":"Joker","year":2019,"type":"movie"},{"title":"Happening","year":2021,"type":"movie"},{"title":"All the Beauty and the Bloodshed","year":2022,"type":"movie"},{"title":"Poor Things","year":2023,"type":"movie"}]},{"id":"emmy-outstanding-drama","title":"Emmy Drama Series Winners","subtitle":"Recipients of the Primetime Emmy Award for Outstanding Drama Series.","kind":"award","symbol":"sparkles.tv.fill","tint":"blue","source":"https://en.wikipedia.org/wiki/Primetime_Emmy_Award_for_Outstanding_Drama_Series","items":[{"title":"Hill Street Blues","year":1981,"type":"series"},{"title":"L.A. Law","year":1986,"type":"series"},{"title":"Law & Order","year":1990,"type":"series"},{"title":"NYPD Blue","year":1993,"type":"series"},{"title":"ER","year":1994,"type":"series"},{"title":"The Sopranos","year":1999,"type":"series"},{"title":"The West Wing","year":1999,"type":"series"},{"title":"24","year":2001,"type":"series"},{"title":"Lost","year":2004,"type":"series"},{"title":"Mad Men","year":2007,"type":"series"},{"title":"Breaking Bad","year":2008,"type":"series"},{"title":"Game of Thrones","year":2011,"type":"series"},{"title":"Homeland","year":2011,"type":"series"},{"title":"The Crown","year":2016,"type":"series"},{"title":"Succession","year":2018,"type":"series"}]},{"id":"emmy-outstanding-comedy","title":"Emmy Comedy Series Winners","subtitle":"Recipients of the Primetime Emmy Award for Outstanding Comedy Series.","kind":"award","symbol":"face.smiling.fill","tint":"pink","source":"https://en.wikipedia.org/wiki/Primetime_Emmy_Award_for_Outstanding_Comedy_Series","items":[{"title":"Cheers","year":1982,"type":"series"},{"title":"The Golden Girls","year":1985,"type":"series"},{"title":"Seinfeld","year":1989,"type":"series"},{"title":"Frasier","year":1993,"type":"series"},{"title":"Friends","year":1994,"type":"series"},{"title":"Everybody Loves Raymond","year":1996,"type":"series"},{"title":"Will & Grace","year":1998,"type":"series"},{"title":"Sex and the City","year":1998,"type":"series"},{"title":"Arrested Development","year":2003,"type":"series"},{"title":"30 Rock","year":2006,"type":"series"},{"title":"Modern Family","year":2009,"type":"series"},{"title":"Veep","year":2012,"type":"series"},{"title":"Fleabag","year":2016,"type":"series"},{"title":"Ted Lasso","year":2020,"type":"series"},{"title":"The Bear","year":2022,"type":"series"}]},{"id":"christopher-nolan-films","title":"Christopher Nolan Films","subtitle":"Feature films directed by British-American filmmaker Christopher Nolan.","kind":"director","symbol":"film.fill","tint":"indigo","source":"https://en.wikipedia.org/wiki/Christopher_Nolan_filmography","items":[{"title":"Following","year":1998,"type":"movie"},{"title":"Memento","year":2000,"type":"movie"},{"title":"Insomnia","year":2002,"type":"movie"},{"title":"Batman Begins","year":2005,"type":"movie"},{"title":"The Prestige","year":2006,"type":"movie"},{"title":"The Dark Knight","year":2008,"type":"movie"},{"title":"Inception","year":2010,"type":"movie"},{"title":"The Dark Knight Rises","year":2012,"type":"movie"},{"title":"Interstellar","year":2014,"type":"movie"},{"title":"Dunkirk","year":2017,"type":"movie"},{"title":"Tenet","year":2020,"type":"movie"},{"title":"Oppenheimer","year":2023,"type":"movie"}]},{"id":"hayao-miyazaki-films","title":"Hayao Miyazaki Films","subtitle":"Enchanting animated feature films directed by anime master Hayao Miyazaki.","kind":"director","symbol":"wind","tint":"mint","source":"https://en.wikipedia.org/wiki/Hayao_Miyazaki_filmography","items":[{"title":"The Castle of Cagliostro","year":1979,"type":"movie"},{"title":"Nausicaä of the Valley of the Wind","year":1984,"type":"movie"},{"title":"Castle in the Sky","year":1986,"type":"movie"},{"title":"My Neighbor Totoro","year":1988,"type":"movie"},{"title":"Kiki's Delivery Service","year":1989,"type":"movie"},{"title":"Porco Rosso","year":1992,"type":"movie"},{"title":"Princess Mononoke","year":1997,"type":"movie"},{"title":"Spirited Away","year":2001,"type":"movie"},{"title":"Howl's Moving Castle","year":2004,"type":"movie"},{"title":"Ponyo","year":2008,"type":"movie"},{"title":"The Wind Rises","year":2013,"type":"movie"},{"title":"The Boy and the Heron","year":2023,"type":"movie"}]},{"id":"martin-scorsese-films","title":"Martin Scorsese Films","subtitle":"Signature feature films directed by cinema icon Martin Scorsese.","kind":"director","symbol":"person.crop.rectangle.fill","tint":"red","source":"https://en.wikipedia.org/wiki/Martin_Scorsese_filmography","items":[{"title":"Mean Streets","year":1973,"type":"movie"},{"title":"Taxi Driver","year":1976,"type":"movie"},{"title":"Raging Bull","year":1980,"type":"movie"},{"title":"The King of Comedy","year":1982,"type":"movie"},{"title":"After Hours","year":1985,"type":"movie"},{"title":"Goodfellas","year":1990,"type":"movie"},{"title":"The Age of Innocence","year":1993,"type":"movie"},{"title":"Casino","year":1995,"type":"movie"},{"title":"Gangs of New York","year":2002,"type":"movie"},{"title":"The Aviator","year":2004,"type":"movie"},{"title":"The Departed","year":2006,"type":"movie"},{"title":"Shutter Island","year":2010,"type":"movie"},{"title":"Hugo","year":2011,"type":"movie"},{"title":"The Wolf of Wall Street","year":2013,"type":"movie"},{"title":"Killers of the Flower Moon","year":2023,"type":"movie"}]},{"id":"stanley-kubrick-films","title":"Stanley Kubrick Films","subtitle":"Groundbreaking and visionary feature films directed by Stanley Kubrick.","kind":"director","symbol":"eye.fill","tint":"brown","source":"https://en.wikipedia.org/wiki/Stanley_Kubrick_filmography","items":[{"title":"Fear and Desire","year":1953,"type":"movie"},{"title":"Killer's Kiss","year":1955,"type":"movie"},{"title":"The Killing","year":1956,"type":"movie"},{"title":"Paths of Glory","year":1957,"type":"movie"},{"title":"Spartacus","year":1960,"type":"movie"},{"title":"Lolita","year":1962,"type":"movie"},{"title":"Dr. Strangelove","year":1964,"type":"movie"},{"title":"2001: A Space Odyssey","year":1968,"type":"movie"},{"title":"A Clockwork Orange","year":1971,"type":"movie"},{"title":"Barry Lyndon","year":1975,"type":"movie"},{"title":"The Shining","year":1980,"type":"movie"},{"title":"Full Metal Jacket","year":1987,"type":"movie"},{"title":"Eyes Wide Shut","year":1999,"type":"movie"}]},{"id":"pixar-animation","title":"Pixar Animation Studios","subtitle":"Beloved CGI-animated feature films produced by Pixar Animation Studios.","kind":"studio","symbol":"lamp.desk.fill","tint":"cyan","source":"https://en.wikipedia.org/wiki/List_of_Pixar_films","items":[{"title":"Toy Story","year":1995,"type":"movie"},{"title":"A Bug's Life","year":1998,"type":"movie"},{"title":"Toy Story 2","year":1999,"type":"movie"},{"title":"Monsters, Inc.","year":2001,"type":"movie"},{"title":"Finding Nemo","year":2003,"type":"movie"},{"title":"The Incredibles","year":2004,"type":"movie"},{"title":"Cars","year":2006,"type":"movie"},{"title":"Ratatouille","year":2007,"type":"movie"},{"title":"WALL-E","year":2008,"type":"movie"},{"title":"Up","year":2009,"type":"movie"},{"title":"Toy Story 3","year":2010,"type":"movie"},{"title":"Inside Out","year":2015,"type":"movie"},{"title":"Coco","year":2017,"type":"movie"},{"title":"Soul","year":2020,"type":"movie"},{"title":"Luca","year":2021,"type":"movie"},{"title":"Turning Red","year":2022,"type":"movie"}]},{"id":"studio-ghibli-films","title":"Studio Ghibli Films","subtitle":"Hand-drawn animated masterpieces created by Japan's famed Studio Ghibli.","kind":"studio","symbol":"leaf.fill","tint":"green","source":"https://en.wikipedia.org/wiki/List_of_Studio_Ghibli_works","items":[{"title":"Castle in the Sky","year":1986,"type":"movie"},{"title":"Grave of the Fireflies","year":1988,"type":"movie"},{"title":"My Neighbor Totoro","year":1988,"type":"movie"},{"title":"Kiki's Delivery Service","year":1989,"type":"movie"},{"title":"Only Yesterday","year":1991,"type":"movie"},{"title":"Porco Rosso","year":1992,"type":"movie"},{"title":"Pom Poko","year":1994,"type":"movie"},{"title":"Whisper of the Heart","year":1995,"type":"movie"},{"title":"Princess Mononoke","year":1997,"type":"movie"},{"title":"Spirited Away","year":2001,"type":"movie"},{"title":"Howl's Moving Castle","year":2004,"type":"movie"},{"title":"Ponyo","year":2008,"type":"movie"},{"title":"The Secret World of Arrietty","year":2010,"type":"movie"},{"title":"The Tale of the Princess Kaguya","year":2013,"type":"movie"},{"title":"The Boy and the Heron","year":2023,"type":"movie"}]},{"id":"public-domain-classics","title":"Public Domain Classics","subtitle":"Enduring cinema landmarks now freely available in the US public domain.","kind":"theme","symbol":"books.vertical.fill","tint":"brown","source":"https://en.wikipedia.org/wiki/List_of_films_in_the_public_domain_in_the_United_States","items":[{"title":"The Cabinet of Dr. Caligari","year":1920,"type":"movie"},{"title":"The Kid","year":1921,"type":"movie"},{"title":"Nosferatu","year":1922,"type":"movie"},{"title":"Safety Last!","year":1923,"type":"movie"},{"title":"Sherlock Jr.","year":1924,"type":"movie"},{"title":"The Gold Rush","year":1925,"type":"movie"},{"title":"The Phantom of the Opera","year":1925,"type":"movie"},{"title":"Battleship Potemkin","year":1925,"type":"movie"},{"title":"The General","year":1926,"type":"movie"},{"title":"Metropolis","year":1927,"type":"movie"},{"title":"Steamboat Bill, Jr.","year":1928,"type":"movie"},{"title":"A Star Is Born","year":1937,"type":"movie"},{"title":"His Girl Friday","year":1940,"type":"movie"},{"title":"Charade","year":1963,"type":"movie"},{"title":"Night of the Living Dead","year":1968,"type":"movie"}]},{"id":"mind-bending-sci-fi","title":"Mind-Bending Sci-Fi","subtitle":"Thought-provoking science fiction that challenges reality and perception.","kind":"theme","symbol":"brain.head.profile","tint":"purple","source":null,"items":[{"title":"2001: A Space Odyssey","year":1968,"type":"movie"},{"title":"Solaris","year":1972,"type":"movie"},{"title":"Blade Runner","year":1982,"type":"movie"},{"title":"12 Monkeys","year":1995,"type":"movie"},{"title":"The Matrix","year":1999,"type":"movie"},{"title":"Donnie Darko","year":2001,"type":"movie"},{"title":"Minority Report","year":2002,"type":"movie"},{"title":"Eternal Sunshine of the Spotless Mind","year":2004,"type":"movie"},{"title":"Children of Men","year":2006,"type":"movie"},{"title":"Inception","year":2010,"type":"movie"},{"title":"Interstellar","year":2014,"type":"movie"},{"title":"Ex Machina","year":2014,"type":"movie"},{"title":"Arrival","year":2016,"type":"movie"},{"title":"Blade Runner 2049","year":2017,"type":"movie"},{"title":"Annihilation","year":2018,"type":"movie"}]},{"id":"heist-films","title":"Heist Films","subtitle":"High-stakes robberies, intricate plans, and daring criminal capers.","kind":"theme","symbol":"lock.open.fill","tint":"orange","source":null,"items":[{"title":"The Asphalt Jungle","year":1950,"type":"movie"},{"title":"Rififi","year":1955,"type":"movie"},{"title":"The Killing","year":1956,"type":"movie"},{"title":"The Italian Job","year":1969,"type":"movie"},{"title":"The Sting","year":1973,"type":"movie"},{"title":"Dog Day Afternoon","year":1975,"type":"movie"},{"title":"Reservoir Dogs","year":1992,"type":"movie"},{"title":"Heat","year":1995,"type":"movie"},{"title":"The Usual Suspects","year":1995,"type":"movie"},{"title":"Lock, Stock and Two Smoking Barrels","year":1998,"type":"movie"},{"title":"Snatch","year":2000,"type":"movie"},{"title":"Ocean's Eleven","year":2001,"type":"movie"},{"title":"Inside Man","year":2006,"type":"movie"},{"title":"The Town","year":2010,"type":"movie"},{"title":"Baby Driver","year":2017,"type":"movie"}]},{"id":"feel-good-comfort-movies","title":"Feel-Good Comfort Movies","subtitle":"Heartwarming and uplifting stories that always bring a smile.","kind":"theme","symbol":"sun.max.fill","tint":"yellow","source":null,"items":[{"title":"Singin' in the Rain","year":1952,"type":"movie"},{"title":"The Sound of Music","year":1965,"type":"movie"},{"title":"Ferris Bueller's Day Off","year":1986,"type":"movie"},{"title":"The Princess Bride","year":1987,"type":"movie"},{"title":"Groundhog Day","year":1993,"type":"movie"},{"title":"Mrs. Doubtfire","year":1993,"type":"movie"},{"title":"Amélie","year":2001,"type":"movie"},{"title":"School of Rock","year":2003,"type":"movie"},{"title":"Little Miss Sunshine","year":2006,"type":"movie"},{"title":"Fantastic Mr. Fox","year":2009,"type":"movie"},{"title":"The Intouchables","year":2011,"type":"movie"},{"title":"Chef","year":2014,"type":"movie"},{"title":"Hunt for the Wilderpeople","year":2016,"type":"movie"},{"title":"Paddington 2","year":2017,"type":"movie"},{"title":"CODA","year":2021,"type":"movie"}]},{"id":"edge-of-your-seat-thrillers","title":"Edge-of-Your-Seat Thrillers","subtitle":"Gripping suspense and relentless tension from beginning to end.","kind":"theme","symbol":"bolt.heart.fill","tint":"red","source":null,"items":[{"title":"Rear Window","year":1954,"type":"movie"},{"title":"Vertigo","year":1958,"type":"movie"},{"title":"Psycho","year":1960,"type":"movie"},{"title":"Jaws","year":1975,"type":"movie"},{"title":"The Silence of the Lambs","year":1991,"type":"movie"},{"title":"The Fugitive","year":1993,"type":"movie"},{"title":"Seven","year":1995,"type":"movie"},{"title":"Fargo","year":1996,"type":"movie"},{"title":"Memento","year":2000,"type":"movie"},{"title":"Zodiac","year":2007,"type":"movie"},{"title":"No Country for Old Men","year":2007,"type":"movie"},{"title":"Prisoners","year":2013,"type":"movie"},{"title":"Gone Girl","year":2014,"type":"movie"},{"title":"Sicario","year":2015,"type":"movie"},{"title":"Uncut Gems","year":2019,"type":"movie"}]},{"id":"animated-films-for-adults","title":"Animated Films for Adults","subtitle":"Mature themes, bold artistry, and complex storytelling in animation.","kind":"theme","symbol":"paintpalette.fill","tint":"indigo","source":null,"items":[{"title":"Fantastic Planet","year":1973,"type":"movie"},{"title":"Watership Down","year":1978,"type":"movie"},{"title":"Akira","year":1988,"type":"movie"},{"title":"Grave of the Fireflies","year":1988,"type":"movie"},{"title":"Ghost in the Shell","year":1995,"type":"movie"},{"title":"Perfect Blue","year":1997,"type":"movie"},{"title":"Princess Mononoke","year":1997,"type":"movie"},{"title":"Waking Life","year":2001,"type":"movie"},{"title":"The Triplets of Belleville","year":2003,"type":"movie"},{"title":"Persepolis","year":2007,"type":"movie"},{"title":"Waltz with Bashir","year":2008,"type":"movie"},{"title":"Mary and Max","year":2009,"type":"movie"},{"title":"Anomalisa","year":2015,"type":"movie"},{"title":"I Lost My Body","year":2019,"type":"movie"},{"title":"Flee","year":2021,"type":"movie"}]},{"id":"great-documentaries","title":"Great Documentaries","subtitle":"Compelling non-fiction cinema exploring real lives, art, and history.","kind":"theme","symbol":"camera.macro","tint":"teal","source":null,"items":[{"title":"Shoah","year":1985,"type":"movie"},{"title":"The Thin Blue Line","year":1988,"type":"movie"},{"title":"Hoop Dreams","year":1994,"type":"movie"},{"title":"March of the Penguins","year":2005,"type":"movie"},{"title":"Grizzly Man","year":2005,"type":"movie"},{"title":"Man on Wire","year":2008,"type":"movie"},{"title":"Jiro Dreams of Sushi","year":2011,"type":"movie"},{"title":"The Act of Killing","year":2012,"type":"movie"},{"title":"Amy","year":2015,"type":"movie"},{"title":"Won't You Be My Neighbor?","year":2018,"type":"movie"},{"title":"Free Solo","year":2018,"type":"movie"},{"title":"Honeyland","year":2019,"type":"movie"},{"title":"Summer of Soul","year":2021,"type":"movie"},{"title":"Fire of Love","year":2022,"type":"movie"},{"title":"20 Days in Mariupol","year":2023,"type":"movie"}]},{"id":"space-and-beyond","title":"Space and Beyond","subtitle":"Cosmic journeys, interstellar exploration, and the vast unknown.","kind":"theme","symbol":"moon.stars.fill","tint":"blue","source":null,"items":[{"title":"2001: A Space Odyssey","year":1968,"type":"movie"},{"title":"Solaris","year":1972,"type":"movie"},{"title":"Alien","year":1979,"type":"movie"},{"title":"The Right Stuff","year":1983,"type":"movie"},{"title":"Apollo 13","year":1995,"type":"movie"},{"title":"Contact","year":1997,"type":"movie"},{"title":"Sunshine","year":2007,"type":"movie"},{"title":"Moon","year":2009,"type":"movie"},{"title":"Gravity","year":2013,"type":"movie"},{"title":"Interstellar","year":2014,"type":"movie"},{"title":"The Martian","year":2015,"type":"movie"},{"title":"Arrival","year":2016,"type":"movie"},{"title":"Hidden Figures","year":2016,"type":"movie"},{"title":"First Man","year":2018,"type":"movie"},{"title":"Ad Astra","year":2019,"type":"movie"}]},{"id":"time-loop-stories","title":"Time-Loop Stories","subtitle":"Endless cycles, repeating days, and desperate struggles to break free.","kind":"theme","symbol":"arrow.triangle.2.circlepath","tint":"cyan","source":null,"items":[{"title":"Groundhog Day","year":1993,"type":"movie"},{"title":"12:01","year":1993,"type":"movie"},{"title":"Retroactive","year":1997,"type":"movie"},{"title":"Run Lola Run","year":1998,"type":"movie"},{"title":"Primer","year":2004,"type":"movie"},{"title":"The Butterfly Effect","year":2004,"type":"movie"},{"title":"Triangle","year":2009,"type":"movie"},{"title":"Source Code","year":2011,"type":"movie"},{"title":"Looper","year":2012,"type":"movie"},{"title":"Edge of Tomorrow","year":2014,"type":"movie"},{"title":"ARQ","year":2016,"type":"movie"},{"title":"Before I Fall","year":2017,"type":"movie"},{"title":"Happy Death Day","year":2017,"type":"movie"},{"title":"Russian Doll","year":2019,"type":"series"},{"title":"Palm Springs","year":2020,"type":"movie"}]},{"id":"coming-of-age","title":"Coming of Age","subtitle":"Stories of growing up, identity, heartbreak, and the road to adulthood.","kind":"theme","symbol":"figure.walk","tint":"green","source":null,"items":[{"title":"The 400 Blows","year":1959,"type":"movie"},{"title":"The Graduate","year":1967,"type":"movie"},{"title":"Stand by Me","year":1986,"type":"movie"},{"title":"Dead Poets Society","year":1989,"type":"movie"},{"title":"Dazed and Confused","year":1993,"type":"movie"},{"title":"Almost Famous","year":2000,"type":"movie"},{"title":"Juno","year":2007,"type":"movie"},{"title":"The Perks of Being a Wallflower","year":2012,"type":"movie"},{"title":"Boyhood","year":2014,"type":"movie"},{"title":"Moonlight","year":2016,"type":"movie"},{"title":"Lady Bird","year":2017,"type":"movie"},{"title":"Call Me by Your Name","year":2017,"type":"movie"},{"title":"Eighth Grade","year":2018,"type":"movie"},{"title":"Booksmart","year":2019,"type":"movie"},{"title":"Aftersun","year":2022,"type":"movie"}]},{"id":"modern-horror","title":"Modern Horror Essentials","subtitle":"Chilling, visionary, and psychological horror defining contemporary cinema.","kind":"theme","symbol":"flame.fill","tint":"red","source":null,"items":[{"title":"The Babadook","year":2014,"type":"movie"},{"title":"It Follows","year":2014,"type":"movie"},{"title":"The Witch","year":2015,"type":"movie"},{"title":"Train to Busan","year":2016,"type":"movie"},{"title":"Get Out","year":2017,"type":"movie"},{"title":"Hereditary","year":2018,"type":"movie"},{"title":"A Quiet Place","year":2018,"type":"movie"},{"title":"Midsommar","year":2019,"type":"movie"},{"title":"Us","year":2019,"type":"movie"},{"title":"The Invisible Man","year":2020,"type":"movie"},{"title":"Talk to Me","year":2022,"type":"movie"},{"title":"Nope","year":2022,"type":"movie"},{"title":"Pearl","year":2022,"type":"movie"},{"title":"Barbarian","year":2022,"type":"movie"},{"title":"Late Night with the Devil","year":2023,"type":"movie"}]},{"id":"epic-historical-dramas","title":"Epic Historical Dramas","subtitle":"Grand scale, sweeping narratives, and dramatic turning points of history.","kind":"theme","symbol":"building.columns.fill","tint":"brown","source":null,"items":[{"title":"Lawrence of Arabia","year":1962,"type":"movie"},{"title":"Barry Lyndon","year":1975,"type":"movie"},{"title":"The Last Emperor","year":1987,"type":"movie"},{"title":"Schindler's List","year":1993,"type":"movie"},{"title":"Braveheart","year":1995,"type":"movie"},{"title":"Saving Private Ryan","year":1998,"type":"movie"},{"title":"Gladiator","year":2000,"type":"movie"},{"title":"Master and Commander: The Far Side of the World","year":2003,"type":"movie"},{"title":"There Will Be Blood","year":2007,"type":"movie"},{"title":"Lincoln","year":2012,"type":"movie"},{"title":"12 Years a Slave","year":2013,"type":"movie"},{"title":"Dunkirk","year":2017,"type":"movie"},{"title":"1917","year":2019,"type":"movie"},{"title":"Killers of the Flower Moon","year":2023,"type":"movie"},{"title":"Oppenheimer","year":2023,"type":"movie"}]},{"id":"courtroom-dramas","title":"Courtroom Dramas","subtitle":"Tense cross-examinations, legal battles, and the search for justice.","kind":"theme","symbol":"scalemass.fill","tint":"mint","source":null,"items":[{"title":"12 Angry Men","year":1957,"type":"movie"},{"title":"Witness for the Prosecution","year":1957,"type":"movie"},{"title":"Anatomy of a Murder","year":1959,"type":"movie"},{"title":"Inherit the Wind","year":1960,"type":"movie"},{"title":"Judgment at Nuremberg","year":1961,"type":"movie"},{"title":"To Kill a Mockingbird","year":1962,"type":"movie"},{"title":"The Verdict","year":1982,"type":"movie"},{"title":"A Few Good Men","year":1992,"type":"movie"},{"title":"Philadelphia","year":1993,"type":"movie"},{"title":"Primal Fear","year":1996,"type":"movie"},{"title":"Erin Brockovich","year":2000,"type":"movie"},{"title":"Michael Clayton","year":2007,"type":"movie"},{"title":"Bridge of Spies","year":2015,"type":"movie"},{"title":"The Trial of the Chicago 7","year":2020,"type":"movie"},{"title":"Anatomy of a Fall","year":2023,"type":"movie"}]},{"id":"food-on-film","title":"Food on Film","subtitle":"Culinary passion, exquisite flavors, and the communal warmth of dining.","kind":"theme","symbol":"fork.knife","tint":"orange","source":null,"items":[{"title":"Tampopo","year":1985,"type":"movie"},{"title":"Babette's Feast","year":1987,"type":"movie"},{"title":"Like Water for Chocolate","year":1992,"type":"movie"},{"title":"Eat Drink Man Woman","year":1994,"type":"movie"},{"title":"Big Night","year":1996,"type":"movie"},{"title":"Chocolat","year":2000,"type":"movie"},{"title":"Ratatouille","year":2007,"type":"movie"},{"title":"Julie & Julia","year":2009,"type":"movie"},{"title":"Jiro Dreams of Sushi","year":2011,"type":"movie"},{"title":"Chef","year":2014,"type":"movie"},{"title":"The Hundred-Foot Journey","year":2014,"type":"movie"},{"title":"Boiling Point","year":2021,"type":"movie"},{"title":"The Bear","year":2022,"type":"series"},{"title":"The Menu","year":2022,"type":"movie"},{"title":"The Taste of Things","year":2023,"type":"movie"}]},{"id":"prestige-tv-miniseries","title":"Prestige TV Miniseries","subtitle":"Limited television series that deliver ambitious, cinematic stories.","kind":"theme","symbol":"tv.fill","tint":"purple","source":null,"items":[{"title":"Roots","year":1977,"type":"series"},{"title":"Lonesome Dove","year":1989,"type":"series"},{"title":"Band of Brothers","year":2001,"type":"series"},{"title":"Angels in America","year":2003,"type":"series"},{"title":"John Adams","year":2008,"type":"series"},{"title":"The Pacific","year":2010,"type":"series"},{"title":"The Night Of","year":2016,"type":"series"},{"title":"Chernobyl","year":2019,"type":"series"},{"title":"When They See Us","year":2019,"type":"series"},{"title":"Watchmen","year":2019,"type":"series"},{"title":"The Queen's Gambit","year":2020,"type":"series"},{"title":"Mare of Easttown","year":2021,"type":"series"},{"title":"Station Eleven","year":2021,"type":"series"},{"title":"Dopesick","year":2021,"type":"series"},{"title":"Beef","year":2023,"type":"series"}]},{"id":"comfort-sitcoms","title":"Comfort Sitcoms","subtitle":"Warm ensembles, familiar living rooms, and endlessly rewatchable laughs.","kind":"theme","symbol":"sofa.fill","tint":"pink","source":null,"items":[{"title":"The Golden Girls","year":1985,"type":"series"},{"title":"Seinfeld","year":1989,"type":"series"},{"title":"The Fresh Prince of Bel-Air","year":1990,"type":"series"},{"title":"Frasier","year":1993,"type":"series"},{"title":"Friends","year":1994,"type":"series"},{"title":"That '70s Show","year":1998,"type":"series"},{"title":"Malcolm in the Middle","year":2000,"type":"series"},{"title":"Scrubs","year":2001,"type":"series"},{"title":"The Office","year":2005,"type":"series"},{"title":"How I Met Your Mother","year":2005,"type":"series"},{"title":"Parks and Recreation","year":2009,"type":"series"},{"title":"Community","year":2009,"type":"series"},{"title":"Modern Family","year":2009,"type":"series"},{"title":"New Girl","year":2011,"type":"series"},{"title":"Brooklyn Nine-Nine","year":2013,"type":"series"}]},{"id":"french-cinema-essentials","title":"French Cinema Essentials","subtitle":"Landmark classics and contemporary gems of French filmmaking.","kind":"theme","symbol":"film.stack","tint":"blue","source":null,"items":[{"title":"The Rules of the Game","year":1939,"type":"movie"},{"title":"Children of Paradise","year":1945,"type":"movie"},{"title":"The 400 Blows","year":1959,"type":"movie"},{"title":"Breathless","year":1960,"type":"movie"},{"title":"Cléo from 5 to 7","year":1962,"type":"movie"},{"title":"Playtime","year":1967,"type":"movie"},{"title":"Belle de Jour","year":1967,"type":"movie"},{"title":"La Haine","year":1995,"type":"movie"},{"title":"Beau Travail","year":1999,"type":"movie"},{"title":"Amélie","year":2001,"type":"movie"},{"title":"A Prophet","year":2009,"type":"movie"},{"title":"The Intouchables","year":2011,"type":"movie"},{"title":"Portrait of a Lady on Fire","year":2019,"type":"movie"},{"title":"Petite Maman","year":2021,"type":"movie"},{"title":"Anatomy of a Fall","year":2023,"type":"movie"}]},{"id":"date-night-movies","title":"Date Night Favorites","subtitle":"Romantic comedies, dramas, and crowd-pleasers made for sharing on the couch.","kind":"theme","symbol":"heart.fill","tint":"pink","source":null,"items":[{"title":"When Harry Met Sally...","year":1989,"type":"movie"},{"title":"The Princess Bride","year":1987,"type":"movie"},{"title":"Crazy, Stupid, Love.","year":2011,"type":"movie"},{"title":"La La Land","year":2016,"type":"movie"},{"title":"Eternal Sunshine of the Spotless Mind","year":2004,"type":"movie"},{"title":"Before Sunrise","year":1995,"type":"movie"},{"title":"Notting Hill","year":1999,"type":"movie"},{"title":"About Time","year":2013,"type":"movie"},{"title":"The Big Sick","year":2017,"type":"movie"},{"title":"Palm Springs","year":2020,"type":"movie"},{"title":"Roman Holiday","year":1953,"type":"movie"},{"title":"Moonstruck","year":1987,"type":"movie"},{"title":"Silver Linings Playbook","year":2012,"type":"movie"},{"title":"Four Weddings and a Funeral","year":1994,"type":"movie"}]},{"id":"rainy-sunday-watches","title":"Rainy Sunday Watches","subtitle":"Gentle, atmospheric films and character studies suited to a quiet afternoon indoors.","kind":"theme","symbol":"cloud.rain.fill","tint":"teal","source":null,"items":[{"title":"Lost in Translation","year":2003,"type":"movie"},{"title":"In the Mood for Love","year":2000,"type":"movie"},{"title":"Pride & Prejudice","year":2005,"type":"movie"},{"title":"Little Women","year":2019,"type":"movie"},{"title":"Paterson","year":2016,"type":"movie"},{"title":"Knives Out","year":2019,"type":"movie"},{"title":"Past Lives","year":2023,"type":"movie"},{"title":"Aftersun","year":2022,"type":"movie"},{"title":"Brooklyn","year":2015,"type":"movie"},{"title":"Midnight in Paris","year":2011,"type":"movie"},{"title":"The Holdovers","year":2023,"type":"movie"},{"title":"Moonrise Kingdom","year":2012,"type":"movie"},{"title":"Her","year":2013,"type":"movie"},{"title":"The Banshees of Inisherin","year":2022,"type":"movie"}]},{"id":"short-on-time","title":"Short on Time","subtitle":"Feature films with tight pacing that wrap up in under 100 minutes.","kind":"theme","symbol":"hourglass","tint":"orange","source":null,"items":[{"title":"Before Sunset","year":2004,"type":"movie"},{"title":"Run Lola Run","year":1998,"type":"movie"},{"title":"Frances Ha","year":2012,"type":"movie"},{"title":"Stand by Me","year":1986,"type":"movie"},{"title":"Rashomon","year":1950,"type":"movie"},{"title":"Fargo","year":1996,"type":"movie"},{"title":"Office Space","year":1999,"type":"movie"},{"title":"Airplane!","year":1980,"type":"movie"},{"title":"Shiva Baby","year":2020,"type":"movie"},{"title":"Zombieland","year":2009,"type":"movie"},{"title":"Persona","year":1966,"type":"movie"},{"title":"Brief Encounter","year":1945,"type":"movie"},{"title":"Rope","year":1948,"type":"movie"},{"title":"Gravity","year":2013,"type":"movie"}]},{"id":"family-movie-night","title":"Family Movie Night","subtitle":"Animated adventures and live-action classics the whole household can enjoy together.","kind":"theme","symbol":"popcorn.fill","tint":"yellow","source":null,"items":[{"title":"Paddington","year":2014,"type":"movie"},{"title":"Paddington 2","year":2017,"type":"movie"},{"title":"Spider-Man: Into the Spider-Verse","year":2018,"type":"movie"},{"title":"E.T. the Extra-Terrestrial","year":1982,"type":"movie"},{"title":"The Mitchells vs. the Machines","year":2021,"type":"movie"},{"title":"Home Alone","year":1990,"type":"movie"},{"title":"Matilda","year":1996,"type":"movie"},{"title":"The Wizard of Oz","year":1939,"type":"movie"},{"title":"School of Rock","year":2003,"type":"movie"},{"title":"Fantastic Mr. Fox","year":2009,"type":"movie"},{"title":"Klaus","year":2019,"type":"movie"},{"title":"How to Train Your Dragon","year":2010,"type":"movie"},{"title":"The Iron Giant","year":1999,"type":"movie"},{"title":"Wallace & Gromit: The Curse of the Were-Rabbit","year":2005,"type":"movie"}]},{"id":"laugh-out-loud-comedies","title":"Laugh-Out-Loud Comedies","subtitle":"Sharp satires, mockumentaries, and raucous comedies built for big laughs.","kind":"theme","symbol":"theatermasks.fill","tint":"yellow","source":null,"items":[{"title":"Superbad","year":2007,"type":"movie"},{"title":"Monty Python and the Holy Grail","year":1975,"type":"movie"},{"title":"Hot Fuzz","year":2007,"type":"movie"},{"title":"The Big Lebowski","year":1998,"type":"movie"},{"title":"Step Brothers","year":2008,"type":"movie"},{"title":"Tropic Thunder","year":2008,"type":"movie"},{"title":"Shaun of the Dead","year":2004,"type":"movie"},{"title":"Game Night","year":2018,"type":"movie"},{"title":"Bridesmaids","year":2011,"type":"movie"},{"title":"Booksmart","year":2019,"type":"movie"},{"title":"What We Do in the Shadows","year":2014,"type":"movie"},{"title":"This Is Spinal Tap","year":1984,"type":"movie"},{"title":"Mean Girls","year":2004,"type":"movie"},{"title":"Dumb and Dumber","year":1994,"type":"movie"}]},{"id":"neo-noir-essentials","title":"Neo-Noir Essentials","subtitle":"Shadowy crime mysteries, moral ambiguity, and modern twists on classic film noir.","kind":"theme","symbol":"moon.stars.fill","tint":"indigo","source":null,"items":[{"title":"Chinatown","year":1974,"type":"movie"},{"title":"Blade Runner","year":1982,"type":"movie"},{"title":"L.A. Confidential","year":1997,"type":"movie"},{"title":"Memento","year":2000,"type":"movie"},{"title":"Drive","year":2011,"type":"movie"},{"title":"Se7en","year":1995,"type":"movie"},{"title":"Blood Simple","year":1984,"type":"movie"},{"title":"Mulholland Drive","year":2001,"type":"movie"},{"title":"Brick","year":2005,"type":"movie"},{"title":"Nightcrawler","year":2014,"type":"movie"},{"title":"Body Heat","year":1981,"type":"movie"},{"title":"The Long Goodbye","year":1973,"type":"movie"},{"title":"Collateral","year":2004,"type":"movie"},{"title":"Gone Girl","year":2014,"type":"movie"}]},{"id":"spy-thrillers","title":"Spy & Espionage Thrillers","subtitle":"Covert operations, Cold War tradecraft, and high-stakes intelligence missions.","kind":"theme","symbol":"eye.fill","tint":"blue","source":null,"items":[{"title":"Tinker Tailor Soldier Spy","year":2011,"type":"movie"},{"title":"Casino Royale","year":2006,"type":"movie"},{"title":"The Bourne Identity","year":2002,"type":"movie"},{"title":"Mission: Impossible - Fallout","year":2018,"type":"movie"},{"title":"Skyfall","year":2012,"type":"movie"},{"title":"The Lives of Others","year":2006,"type":"movie"},{"title":"Bridge of Spies","year":2015,"type":"movie"},{"title":"Three Days of the Condor","year":1975,"type":"movie"},{"title":"Zero Dark Thirty","year":2012,"type":"movie"},{"title":"Atomic Blonde","year":2017,"type":"movie"},{"title":"North by Northwest","year":1959,"type":"movie"},{"title":"Munich","year":2005,"type":"movie"},{"title":"Argo","year":2012,"type":"movie"},{"title":"The Spy Who Came in from the Cold","year":1965,"type":"movie"}]},{"id":"westerns","title":"Westerns","subtitle":"Frontier justice, dusty showdowns, and revisionist tales of the American West.","kind":"theme","symbol":"sun.max.fill","tint":"brown","source":null,"items":[{"title":"The Good, the Bad and the Ugly","year":1966,"type":"movie"},{"title":"Unforgiven","year":1992,"type":"movie"},{"title":"No Country for Old Men","year":2007,"type":"movie"},{"title":"Once Upon a Time in the West","year":1968,"type":"movie"},{"title":"True Grit","year":2010,"type":"movie"},{"title":"Tombstone","year":1993,"type":"movie"},{"title":"3:10 to Yuma","year":2007,"type":"movie"},{"title":"Hell or High Water","year":2016,"type":"movie"},{"title":"Butch Cassidy and the Sundance Kid","year":1969,"type":"movie"},{"title":"The Searchers","year":1956,"type":"movie"},{"title":"High Noon","year":1952,"type":"movie"},{"title":"Django Unchained","year":2012,"type":"movie"},{"title":"Stagecoach","year":1939,"type":"movie"},{"title":"The Assassination of Jesse James by the Coward Robert Ford","year":2007,"type":"movie"}]},{"id":"movie-musicals","title":"Movie Musicals","subtitle":"Classic Hollywood song-and-dance spectacles and modern stage-to-screen musicals.","kind":"theme","symbol":"music.note","tint":"pink","source":null,"items":[{"title":"Singin' in the Rain","year":1952,"type":"movie"},{"title":"The Sound of Music","year":1965,"type":"movie"},{"title":"West Side Story","year":1961,"type":"movie"},{"title":"Cabaret","year":1972,"type":"movie"},{"title":"Chicago","year":2002,"type":"movie"},{"title":"Moulin Rouge!","year":2001,"type":"movie"},{"title":"The Umbrellas of Cherbourg","year":1964,"type":"movie"},{"title":"Little Shop of Horrors","year":1986,"type":"movie"},{"title":"tick, tick... BOOM!","year":2021,"type":"movie"},{"title":"Wicked","year":2024,"type":"movie"},{"title":"Hairspray","year":2007,"type":"movie"},{"title":"Mary Poppins","year":1964,"type":"movie"},{"title":"The Blues Brothers","year":1980,"type":"movie"},{"title":"Once","year":2007,"type":"movie"}]},{"id":"road-movies","title":"On the Open Road","subtitle":"Cross-country odysseys, unlikely travel companions, and journeys of self-discovery.","kind":"theme","symbol":"car.fill","tint":"orange","source":null,"items":[{"title":"Little Miss Sunshine","year":2006,"type":"movie"},{"title":"Mad Max: Fury Road","year":2015,"type":"movie"},{"title":"Thelma & Louise","year":1991,"type":"movie"},{"title":"Y Tu Mamá También","year":2001,"type":"movie"},{"title":"Paris, Texas","year":1984,"type":"movie"},{"title":"Almost Famous","year":2000,"type":"movie"},{"title":"Rain Man","year":1988,"type":"movie"},{"title":"Sideways","year":2004,"type":"movie"},{"title":"Planes, Trains and Automobiles","year":1987,"type":"movie"},{"title":"O Brother, Where Art Thou?","year":2000,"type":"movie"},{"title":"Easy Rider","year":1969,"type":"movie"},{"title":"Nomadland","year":2020,"type":"movie"},{"title":"Into the Wild","year":2007,"type":"movie"},{"title":"The Straight Story","year":1999,"type":"movie"}]},{"id":"cult-classics","title":"Cult Classics","subtitle":"Offbeat midnight favorites and fiercely loved films that grew into phenomena.","kind":"theme","symbol":"sparkles","tint":"purple","source":null,"items":[{"title":"Donnie Darko","year":2001,"type":"movie"},{"title":"The Rocky Horror Picture Show","year":1975,"type":"movie"},{"title":"Scott Pilgrim vs. the World","year":2010,"type":"movie"},{"title":"Eraserhead","year":1977,"type":"movie"},{"title":"Dazed and Confused","year":1993,"type":"movie"},{"title":"Withnail & I","year":1987,"type":"movie"},{"title":"Trainspotting","year":1996,"type":"movie"},{"title":"Clerks","year":1994,"type":"movie"},{"title":"Napoleon Dynamite","year":2004,"type":"movie"},{"title":"A Clockwork Orange","year":1971,"type":"movie"},{"title":"Fear and Loathing in Las Vegas","year":1998,"type":"movie"},{"title":"Heathers","year":1988,"type":"movie"},{"title":"Harold and Maude","year":1971,"type":"movie"},{"title":"Big Trouble in Little China","year":1986,"type":"movie"}]},{"id":"survival-stories","title":"Against All Odds: Survival","subtitle":"Gripping stories of endurance at sea, in space, and across unforgiving terrain.","kind":"theme","symbol":"mountain.2.fill","tint":"cyan","source":null,"items":[{"title":"Cast Away","year":2000,"type":"movie"},{"title":"The Revenant","year":2015,"type":"movie"},{"title":"127 Hours","year":2010,"type":"movie"},{"title":"Apollo 13","year":1995,"type":"movie"},{"title":"The Martian","year":2015,"type":"movie"},{"title":"Life of Pi","year":2012,"type":"movie"},{"title":"Touching the Void","year":2003,"type":"movie"},{"title":"Society of the Snow","year":2023,"type":"movie"},{"title":"Alive","year":1993,"type":"movie"},{"title":"Captain Phillips","year":2013,"type":"movie"},{"title":"All Is Lost","year":2013,"type":"movie"},{"title":"Arctic","year":2018,"type":"movie"},{"title":"Room","year":2015,"type":"movie"},{"title":"The Impossible","year":2012,"type":"movie"}]},{"id":"korean-cinema","title":"Korean Cinema","subtitle":"Genre-bending thrillers, dark comedies, and acclaimed dramas from South Korea.","kind":"theme","symbol":"globe.americas.fill","tint":"red","source":null,"items":[{"title":"Parasite","year":2019,"type":"movie"},{"title":"Oldboy","year":2003,"type":"movie"},{"title":"Memories of Murder","year":2003,"type":"movie"},{"title":"The Handmaiden","year":2016,"type":"movie"},{"title":"Train to Busan","year":2016,"type":"movie"},{"title":"Decision to Leave","year":2022,"type":"movie"},{"title":"Burning","year":2018,"type":"movie"},{"title":"Mother","year":2009,"type":"movie"},{"title":"I Saw the Devil","year":2010,"type":"movie"},{"title":"The Wailing","year":2016,"type":"movie"},{"title":"Joint Security Area","year":2000,"type":"movie"},{"title":"A Taxi Driver","year":2017,"type":"movie"},{"title":"The Host","year":2006,"type":"movie"},{"title":"Secret Sunshine","year":2007,"type":"movie"}]},{"id":"japanese-cinema","title":"Japanese Cinema","subtitle":"Masterworks of Japanese filmmaking spanning samurai epics, family dramas, and modern classics.","kind":"theme","symbol":"camera.fill","tint":"red","source":null,"items":[{"title":"Seven Samurai","year":1954,"type":"movie"},{"title":"Tokyo Story","year":1953,"type":"movie"},{"title":"High and Low","year":1963,"type":"movie"},{"title":"Ikiru","year":1952,"type":"movie"},{"title":"Drive My Car","year":2021,"type":"movie"},{"title":"Shoplifters","year":2018,"type":"movie"},{"title":"Harakiri","year":1962,"type":"movie"},{"title":"Ran","year":1985,"type":"movie"},{"title":"Late Spring","year":1949,"type":"movie"},{"title":"Still Walking","year":2008,"type":"movie"},{"title":"Cure","year":1997,"type":"movie"},{"title":"Tampopo","year":1985,"type":"movie"},{"title":"Battle Royale","year":2000,"type":"movie"},{"title":"Perfect Days","year":2023,"type":"movie"}]},{"id":"spanish-language-cinema","title":"Spanish-Language Cinema","subtitle":"Essential films from Spain, Mexico, and Argentina across drama, fantasy, and thriller.","kind":"theme","symbol":"flame.fill","tint":"orange","source":null,"items":[{"title":"Pan's Labyrinth","year":2006,"type":"movie"},{"title":"Roma","year":2018,"type":"movie"},{"title":"The Secret in Their Eyes","year":2009,"type":"movie"},{"title":"Amores Perros","year":2000,"type":"movie"},{"title":"Talk to Her","year":2002,"type":"movie"},{"title":"All About My Mother","year":1999,"type":"movie"},{"title":"Volver","year":2006,"type":"movie"},{"title":"The Spirit of the Beehive","year":1973,"type":"movie"},{"title":"Wild Tales","year":2014,"type":"movie"},{"title":"Nine Queens","year":2000,"type":"movie"},{"title":"The Motorcycle Diaries","year":2004,"type":"movie"},{"title":"Open Your Eyes","year":1997,"type":"movie"},{"title":"The Orphanage","year":2007,"type":"movie"},{"title":"Pain and Glory","year":2019,"type":"movie"}]},{"id":"italian-cinema-classics","title":"Italian Cinema Classics","subtitle":"Neorealist milestones, poetic dramas, and bold genre landmarks from Italy.","kind":"theme","symbol":"building.columns.fill","tint":"brown","source":null,"items":[{"title":"Cinema Paradiso","year":1988,"type":"movie"},{"title":"Bicycle Thieves","year":1948,"type":"movie"},{"title":"La Dolce Vita","year":1960,"type":"movie"},{"title":"Life Is Beautiful","year":1997,"type":"movie"},{"title":"The Leopard","year":1963,"type":"movie"},{"title":"Rome, Open City","year":1945,"type":"movie"},{"title":"Nights of Cabiria","year":1957,"type":"movie"},{"title":"Rocco and His Brothers","year":1960,"type":"movie"},{"title":"Investigation of a Citizen Above Suspicion","year":1970,"type":"movie"},{"title":"Umberto D.","year":1952,"type":"movie"},{"title":"Amarcord","year":1973,"type":"movie"},{"title":"The Conformist","year":1970,"type":"movie"},{"title":"The Great Beauty","year":2013,"type":"movie"},{"title":"Divorce Italian Style","year":1961,"type":"movie"}]},{"id":"steven-spielberg-films","title":"Steven Spielberg","subtitle":"Blockbuster adventures and historical dramas from one of cinema's defining directors.","kind":"director","symbol":"film","tint":"blue","source":null,"items":[{"title":"Jaws","year":1975,"type":"movie"},{"title":"Close Encounters of the Third Kind","year":1977,"type":"movie"},{"title":"Raiders of the Lost Ark","year":1981,"type":"movie"},{"title":"E.T. the Extra-Terrestrial","year":1982,"type":"movie"},{"title":"Indiana Jones and the Last Crusade","year":1989,"type":"movie"},{"title":"Jurassic Park","year":1993,"type":"movie"},{"title":"Schindler's List","year":1993,"type":"movie"},{"title":"Saving Private Ryan","year":1998,"type":"movie"},{"title":"A.I. Artificial Intelligence","year":2001,"type":"movie"},{"title":"Catch Me If You Can","year":2002,"type":"movie"},{"title":"Minority Report","year":2002,"type":"movie"},{"title":"Munich","year":2005,"type":"movie"},{"title":"Lincoln","year":2012,"type":"movie"},{"title":"The Fabelmans","year":2022,"type":"movie"}]},{"id":"british-crime-dramas","title":"British Crime Dramas","subtitle":"Sharp police procedurals, gritty detective stories, and acclaimed mysteries from the UK.","kind":"theme","symbol":"magnifyingglass","tint":"blue","source":null,"items":[{"title":"Sherlock","year":2010,"type":"series"},{"title":"Luther","year":2010,"type":"series"},{"title":"Line of Duty","year":2012,"type":"series"},{"title":"Broadchurch","year":2013,"type":"series"},{"title":"Peaky Blinders","year":2013,"type":"series"},{"title":"Happy Valley","year":2014,"type":"series"},{"title":"Slow Horses","year":2022,"type":"series"},{"title":"Bodyguard","year":2018,"type":"series"},{"title":"The Fall","year":2013,"type":"series"},{"title":"Endeavour","year":2012,"type":"series"},{"title":"Top Boy","year":2011,"type":"series"},{"title":"Gangs of London","year":2020,"type":"series"},{"title":"Prime Suspect","year":1991,"type":"series"},{"title":"Shetland","year":2013,"type":"series"}]},{"id":"anime-series","title":"Essential Anime Series","subtitle":"Standout Japanese animated series spanning dark fantasy, sci-fi, and action.","kind":"theme","symbol":"sparkles","tint":"purple","source":null,"items":[{"title":"Attack on Titan","year":2013,"type":"series"},{"title":"Fullmetal Alchemist: Brotherhood","year":2009,"type":"series"},{"title":"Death Note","year":2006,"type":"series"},{"title":"Cowboy Bebop","year":1998,"type":"series"},{"title":"Demon Slayer: Kimetsu no Yaiba","year":2019,"type":"series"},{"title":"Jujutsu Kaisen","year":2020,"type":"series"},{"title":"Steins;Gate","year":2011,"type":"series"},{"title":"Hunter x Hunter","year":2011,"type":"series"},{"title":"Vinland Saga","year":2019,"type":"series"},{"title":"Frieren: Beyond Journey's End","year":2023,"type":"series"},{"title":"Neon Genesis Evangelion","year":1995,"type":"series"},{"title":"Mob Psycho 100","year":2016,"type":"series"},{"title":"Monster","year":2004,"type":"series"},{"title":"Spy x Family","year":2022,"type":"series"}]},{"id":"sci-fi-series","title":"Sci-Fi Television","subtitle":"Ambitious television exploring space frontiers, dystopian futures, and alternate realities.","kind":"theme","symbol":"wand.and.stars","tint":"cyan","source":null,"items":[{"title":"Severance","year":2022,"type":"series"},{"title":"The Expanse","year":2015,"type":"series"},{"title":"Black Mirror","year":2011,"type":"series"},{"title":"Dark","year":2017,"type":"series"},{"title":"Andor","year":2022,"type":"series"},{"title":"Battlestar Galactica","year":2004,"type":"series"},{"title":"Stranger Things","year":2016,"type":"series"},{"title":"Fallout","year":2024,"type":"series"},{"title":"Silo","year":2023,"type":"series"},{"title":"Westworld","year":2016,"type":"series"},{"title":"Fringe","year":2008,"type":"series"},{"title":"Firefly","year":2002,"type":"series"},{"title":"Star Trek: The Next Generation","year":1987,"type":"series"},{"title":"Foundation","year":2021,"type":"series"}]},{"id":"half-hour-comedies","title":"Comedies Under 30 Minutes","subtitle":"Crisp, fast-paced comedy series that deliver a full story in half an hour.","kind":"theme","symbol":"clock.fill","tint":"yellow","source":null,"items":[{"title":"Fleabag","year":2016,"type":"series"},{"title":"What We Do in the Shadows","year":2019,"type":"series"},{"title":"Veep","year":2012,"type":"series"},{"title":"It's Always Sunny in Philadelphia","year":2005,"type":"series"},{"title":"30 Rock","year":2006,"type":"series"},{"title":"Flight of the Conchords","year":2007,"type":"series"},{"title":"The Good Place","year":2016,"type":"series"},{"title":"Schitt's Creek","year":2015,"type":"series"},{"title":"Community","year":2009,"type":"series"},{"title":"Peep Show","year":2003,"type":"series"},{"title":"New Girl","year":2011,"type":"series"},{"title":"Broad City","year":2014,"type":"series"},{"title":"Derry Girls","year":2018,"type":"series"},{"title":"Arrested Development","year":2003,"type":"series"}]},{"id":"hbo-prestige-dramas","title":"HBO Classics & Dramas","subtitle":"Landmark dramas and boundary-pushing series from HBO's television catalog.","kind":"studio","symbol":"crown.fill","tint":"indigo","source":null,"items":[{"title":"The Sopranos","year":1999,"type":"series"},{"title":"The Wire","year":2002,"type":"series"},{"title":"Succession","year":2018,"type":"series"},{"title":"Deadwood","year":2004,"type":"series"},{"title":"Six Feet Under","year":2001,"type":"series"},{"title":"Boardwalk Empire","year":2010,"type":"series"},{"title":"True Detective","year":2014,"type":"series"},{"title":"The Leftovers","year":2014,"type":"series"},{"title":"Game of Thrones","year":2011,"type":"series"},{"title":"The Last of Us","year":2023,"type":"series"},{"title":"The White Lotus","year":2021,"type":"series"},{"title":"House of the Dragon","year":2022,"type":"series"},{"title":"Euphoria","year":2019,"type":"series"},{"title":"Rome","year":2005,"type":"series"}]},{"id":"scandinavian-noir","title":"Scandinavian Noir","subtitle":"Moody crime mysteries and bleak thrillers set across the Nordic countries.","kind":"theme","symbol":"snowflake","tint":"teal","source":null,"items":[{"title":"The Bridge","year":2011,"type":"series"},{"title":"The Killing","year":2007,"type":"series"},{"title":"Borgen","year":2010,"type":"series"},{"title":"Trapped","year":2015,"type":"series"},{"title":"The Chestnut Man","year":2021,"type":"series"},{"title":"Deadwind","year":2018,"type":"series"},{"title":"Wallander","year":2008,"type":"series"},{"title":"Young Wallander","year":2020,"type":"series"},{"title":"Occupied","year":2015,"type":"series"},{"title":"Wisting","year":2019,"type":"series"},{"title":"The Valhalla Murders","year":2019,"type":"series"},{"title":"Quicksand","year":2019,"type":"series"},{"title":"A Nearly Normal Family","year":2023,"type":"series"},{"title":"Beck","year":1997,"type":"series"}]},{"id":"true-crime-docuseries","title":"True Crime Docuseries","subtitle":"Multi-part investigations into real-life crimes, trials, and unsolved mysteries.","kind":"theme","symbol":"eye.fill","tint":"red","source":null,"items":[{"title":"Making a Murderer","year":2015,"type":"series"},{"title":"The Jinx: The Life and Deaths of Robert Durst","year":2015,"type":"series"},{"title":"Wild Wild Country","year":2018,"type":"series"},{"title":"Tiger King","year":2020,"type":"series"},{"title":"The Staircase","year":2004,"type":"series"},{"title":"Evil Genius","year":2018,"type":"series"},{"title":"Don't F**k with Cats: Hunting an Internet Killer","year":2019,"type":"series"},{"title":"The Keepers","year":2017,"type":"series"},{"title":"I'll Be Gone in the Dark","year":2020,"type":"series"},{"title":"Wormwood","year":2017,"type":"series"},{"title":"American Nightmare","year":2024,"type":"series"},{"title":"Night Stalker: The Hunt for a Serial Killer","year":2021,"type":"series"},{"title":"The Trials of Gabriel Fernandez","year":2020,"type":"series"},{"title":"Murder Among the Mormons","year":2021,"type":"series"}]},{"id":"landmark-docuseries","title":"Landmark Docuseries","subtitle":"In-depth nonfiction series covering natural history, science, sports, and world events.","kind":"theme","symbol":"globe.americas.fill","tint":"green","source":null,"items":[{"title":"Planet Earth","year":2006,"type":"series"},{"title":"Planet Earth II","year":2016,"type":"series"},{"title":"Blue Planet II","year":2017,"type":"series"},{"title":"Cosmos: A Spacetime Odyssey","year":2014,"type":"series"},{"title":"Cosmos: A Personal Voyage","year":1980,"type":"series"},{"title":"The Last Dance","year":2020,"type":"series"},{"title":"Our Planet","year":2019,"type":"series"},{"title":"The Vietnam War","year":2017,"type":"series"},{"title":"The Civil War","year":1990,"type":"series"},{"title":"Chef's Table","year":2015,"type":"series"},{"title":"Formula 1: Drive to Survive","year":2019,"type":"series"},{"title":"Prehistoric Planet","year":2022,"type":"series"},{"title":"100 Foot Wave","year":2021,"type":"series"},{"title":"Life","year":2009,"type":"series"}]},{"id":"adult-animated-series","title":"Animated Series for Adults","subtitle":"Mature animated storytelling ranging from razor-sharp satire to dark fantasy.","kind":"theme","symbol":"tv","tint":"orange","source":null,"items":[{"title":"BoJack Horseman","year":2014,"type":"series"},{"title":"Arcane","year":2021,"type":"series"},{"title":"Blue Eye Samurai","year":2023,"type":"series"},{"title":"Invincible","year":2021,"type":"series"},{"title":"Rick and Morty","year":2013,"type":"series"},{"title":"Futurama","year":1999,"type":"series"},{"title":"South Park","year":1997,"type":"series"},{"title":"The Simpsons","year":1989,"type":"series"},{"title":"Bob's Burgers","year":2011,"type":"series"},{"title":"Archer","year":2009,"type":"series"},{"title":"Scavengers Reign","year":2023,"type":"series"},{"title":"Genndy Tartakovsky's Primal","year":2019,"type":"series"},{"title":"Castlevania","year":2017,"type":"series"},{"title":"Harley Quinn","year":2019,"type":"series"}]},{"id":"workplace-comedies","title":"Workplace Comedies","subtitle":"Ensemble comedies set in offices, hospitals, schools, and chaotic teams.","kind":"theme","symbol":"briefcase.fill","tint":"mint","source":null,"items":[{"title":"The Office","year":2005,"type":"series"},{"title":"Parks and Recreation","year":2009,"type":"series"},{"title":"Brooklyn Nine-Nine","year":2013,"type":"series"},{"title":"Abbott Elementary","year":2021,"type":"series"},{"title":"Ted Lasso","year":2020,"type":"series"},{"title":"The IT Crowd","year":2006,"type":"series"},{"title":"Superstore","year":2015,"type":"series"},{"title":"Scrubs","year":2001,"type":"series"},{"title":"Silicon Valley","year":2014,"type":"series"},{"title":"Mythic Quest","year":2020,"type":"series"},{"title":"Party Down","year":2009,"type":"series"},{"title":"Better Off Ted","year":2009,"type":"series"},{"title":"NewsRadio","year":1995,"type":"series"},{"title":"The Thick of It","year":2005,"type":"series"}]},{"id":"period-drama-series","title":"Period Dramas","subtitle":"Lavish historical dramas and character portraits set across bygone eras.","kind":"theme","symbol":"building.columns.fill","tint":"brown","source":null,"items":[{"title":"Downton Abbey","year":2010,"type":"series"},{"title":"The Crown","year":2016,"type":"series"},{"title":"Mad Men","year":2007,"type":"series"},{"title":"Bridgerton","year":2020,"type":"series"},{"title":"Pachinko","year":2022,"type":"series"},{"title":"Pride and Prejudice","year":1995,"type":"series"},{"title":"Wolf Hall","year":2015,"type":"series"},{"title":"The Gilded Age","year":2022,"type":"series"},{"title":"Outlander","year":2014,"type":"series"},{"title":"The Marvelous Mrs. Maisel","year":2017,"type":"series"},{"title":"The Tudors","year":2007,"type":"series"},{"title":"Black Sails","year":2014,"type":"series"},{"title":"The Great","year":2020,"type":"series"},{"title":"Call the Midwife","year":2012,"type":"series"}]},{"id":"fantasy-epic-series","title":"Fantasy Epics","subtitle":"Mythic worlds, magic systems, and sprawling quests serialized for television.","kind":"theme","symbol":"flame.fill","tint":"red","source":null,"items":[{"title":"Game of Thrones","year":2011,"type":"series"},{"title":"House of the Dragon","year":2022,"type":"series"},{"title":"The Lord of the Rings: The Rings of Power","year":2022,"type":"series"},{"title":"The Witcher","year":2019,"type":"series"},{"title":"Avatar: The Last Airbender","year":2005,"type":"series"},{"title":"The Sandman","year":2022,"type":"series"},{"title":"His Dark Materials","year":2019,"type":"series"},{"title":"Shadow and Bone","year":2021,"type":"series"},{"title":"The Wheel of Time","year":2021,"type":"series"},{"title":"Good Omens","year":2019,"type":"series"},{"title":"Once Upon a Time","year":2011,"type":"series"},{"title":"Merlin","year":2008,"type":"series"},{"title":"Buffy the Vampire Slayer","year":1997,"type":"series"},{"title":"Supernatural","year":2005,"type":"series"}]},{"id":"mystery-box-series","title":"Mystery Box Series","subtitle":"Puzzle-driven shows packed with cryptic clues, strange worlds, and overarching secrets.","kind":"theme","symbol":"magnifyingglass","tint":"purple","source":null,"items":[{"title":"Lost","year":2004,"type":"series"},{"title":"Severance","year":2022,"type":"series"},{"title":"Dark","year":2017,"type":"series"},{"title":"Twin Peaks","year":1990,"type":"series"},{"title":"From","year":2022,"type":"series"},{"title":"Yellowjackets","year":2021,"type":"series"},{"title":"The Leftovers","year":2014,"type":"series"},{"title":"Westworld","year":2016,"type":"series"},{"title":"1899","year":2022,"type":"series"},{"title":"Russian Doll","year":2019,"type":"series"},{"title":"The OA","year":2016,"type":"series"},{"title":"Manifest","year":2018,"type":"series"},{"title":"Wayward Pines","year":2015,"type":"series"},{"title":"Watchmen","year":2019,"type":"series"}]},{"id":"k-dramas","title":"Korean Dramas","subtitle":"Beloved South Korean series spanning romance, thriller, fantasy, and slice-of-life drama.","kind":"theme","symbol":"heart.fill","tint":"pink","source":null,"items":[{"title":"Squid Game","year":2021,"type":"series"},{"title":"Crash Landing on You","year":2019,"type":"series"},{"title":"Kingdom","year":2019,"type":"series"},{"title":"The Glory","year":2022,"type":"series"},{"title":"All of Us Are Dead","year":2022,"type":"series"},{"title":"My Mister","year":2018,"type":"series"},{"title":"Reply 1988","year":2015,"type":"series"},{"title":"Guardian: The Lonely and Great God","year":2016,"type":"series"},{"title":"Extraordinary Attorney Woo","year":2022,"type":"series"},{"title":"Vincenzo","year":2021,"type":"series"},{"title":"It's Okay to Not Be Okay","year":2020,"type":"series"},{"title":"Signal","year":2016,"type":"series"},{"title":"Twenty-Five Twenty-One","year":2022,"type":"series"},{"title":"Hospital Playlist","year":2020,"type":"series"}]},{"id":"espionage-series","title":"Espionage & Political Thrillers","subtitle":"Serialized tales of undercover agents, geopolitical intrigue, and shifting loyalties.","kind":"theme","symbol":"bolt.fill","tint":"blue","source":null,"items":[{"title":"The Americans","year":2013,"type":"series"},{"title":"Homeland","year":2011,"type":"series"},{"title":"Slow Horses","year":2022,"type":"series"},{"title":"House of Cards","year":2013,"type":"series"},{"title":"The Night Manager","year":2016,"type":"series"},{"title":"Killing Eve","year":2018,"type":"series"},{"title":"The Diplomat","year":2023,"type":"series"},{"title":"Mr. Robot","year":2015,"type":"series"},{"title":"24","year":2001,"type":"series"},{"title":"Tom Clancy's Jack Ryan","year":2018,"type":"series"},{"title":"Berlin Station","year":2016,"type":"series"},{"title":"Counterpart","year":2017,"type":"series"},{"title":"Patriot","year":2015,"type":"series"},{"title":"Tehran","year":2020,"type":"series"}]}]}
    """#
}
