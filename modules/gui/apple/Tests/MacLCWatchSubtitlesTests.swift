/*****************************************************************************
 * MacLCWatchSubtitlesTests.swift: subtitle add-on parsing and choice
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
import Testing
@testable import MacLCUI

struct MacLCWatchSubtitlesTests {
    @Test func parsesOpenSubtitlesAnswerAndLanguageCodes() {
        let json = #"{"subtitles":[{"id":"1","url":"https://subs5.strem.io/a/1","lang":"eng"},{"id":"2","url":"https://subs5.strem.io/a/2","lang":"fre"},{"id":"3","url":"https://subs5.strem.io/a/3","lang":"pob"},{"id":4,"url":"https://subs5.strem.io/a/4","lang":"xxq"}]}"#
        let subs = MacLCWatchSubtitles.parse(Data(json.utf8))
        #expect(subs.map(\.language) == ["en", "fr", "pt", nil])
        #expect(subs[3].id == "4")
    }

    @Test func picksChosenLanguageFirstThenDeviceLanguages() {
        func sub(_ id: Int, _ lang: String) -> WatchSubtitle {
            WatchSubtitle(id: "\(id)", url: URL(string: "https://x/\(id)")!, language: lang)
        }
        let all = [sub(1, "es"), sub(2, "fr"), sub(3, "en"), sub(4, "fr"), sub(5, "fr"), sub(6, "fr"), sub(7, "de")]
        let picked = MacLCWatchSubtitles.pick(all, chosen: "fr", device: ["en", "fr"])
        #expect(picked.map(\.id) == ["2", "4", "5", "3"])
        #expect(MacLCWatchSubtitles.pick(all, chosen: "", device: ["de"]).map(\.id) == ["7"])
    }

    @Test func buildsSubtitlesRequestFromStremioAddress() {
        let url = MacLCWatchSubtitles.requestURL(transportURL: "stremio://opensubtitles-v3.strem.io/manifest.json",
                                                 type: "series", videoID: "tt0903747:1:2")
        #expect(url?.absoluteString == "https://opensubtitles-v3.strem.io/subtitles/series/tt0903747:1:2.json")
    }
}
