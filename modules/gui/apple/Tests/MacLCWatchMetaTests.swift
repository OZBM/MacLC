/*****************************************************************************
 * MacLCWatchMetaTests.swift: unit tests for Watch meta JSON parsing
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

@MainActor @Suite struct MacLCWatchMetaTests {
    @Test func metaParsingFullMovieFixture() throws {
        let json = """
        {
          "meta": {
            "id": "tt0816692",
            "type": "movie",
            "name": "Interstellar",
            "releaseInfo": "2014",
            "released": "2014-11-07T00:00:00.000Z",
            "runtime": "169 min",
            "imdbRating": "8.7",
            "description": "A team of explorers travel through a wormhole in space.",
            "genres": ["Adventure", "Drama", "Sci-Fi"],
            "country": "United States, United Kingdom",
            "awards": "Won 1 Oscar. 44 wins & 148 nominations total",
            "director": ["Christopher Nolan"],
            "writer": ["Jonathan Nolan", "Christopher Nolan", "Jonathan Nolan"],
            "cast": [
              "Matthew McConaughey", "Anne Hathaway", "Jessica Chastain",
              "Michael Caine", "Mackenzie Foy", "John Lithgow",
              "Ellen Burstyn", "Matt Damon", "Casey Affleck",
              "Wes Bentley", "Topher Grace", "David Gyasi",
              "Bill Irwin", "Timothée Chalamet", "David Oyelowo",
              "William Devane", "Elyes Gabel"
            ],
            "trailerStreams": [
              {"title": "Official Trailer", "ytId": "zSWdZVtXT7E"},
              {"title": "Teaser Trailer", "ytId": "2LqzF5WauAw"},
              {"title": "Duplicate Trailer", "ytId": "zSWdZVtXT7E"},
              {"title": "IMAX Trailer", "ytId": "0vxOhd4qlnA"}
            ],
            "trailers": [
              {"source": "fallbackIgnored", "type": "Trailer"}
            ]
          }
        }
        """

        let base = WatchTitle(id: "tt0816692", type: "movie", name: "Interstellar")
        let meta = try MacLCPortableWatchBackend.meta(fromData: Data(json.utf8), title: base)

        #expect(meta.directors == ["Christopher Nolan"])
        #expect(meta.writers == ["Jonathan Nolan", "Christopher Nolan"])
        #expect(meta.cast.count == 15)
        #expect(meta.cast.first == "Matthew McConaughey")
        #expect(meta.cast.last == "David Oyelowo")
        #expect(!meta.cast.contains("William Devane"))

        #expect(meta.trailerYouTubeID == "zSWdZVtXT7E")
        #expect(meta.trailerYouTubeIDs == ["zSWdZVtXT7E", "2LqzF5WauAw", "0vxOhd4qlnA"])
        #expect(meta.sceneURLs.count == 9)
        #expect(meta.sceneURLs.first?.absoluteString == "https://i.ytimg.com/vi/zSWdZVtXT7E/maxres1.jpg")

        #expect(meta.country == "United States, United Kingdom")
        #expect(meta.awards == "Won 1 Oscar. 44 wins & 148 nominations total")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let released = try #require(meta.released)
        let components = calendar.dateComponents([.year, .month, .day], from: released)
        #expect(components.year == 2014)
        #expect(components.month == 11)
        #expect(components.day == 7)
    }

    @Test func metaParsingFallbacksToLinksAndTrailers() throws {
        let json = """
        {
          "meta": {
            "id": "tt0133093",
            "type": "movie",
            "name": "The Matrix",
            "released": "1999-03-31",
            "country": ["United States", "Australia"],
            "awards": "   ",
            "trailers": [
              {"source": "vKQi3bBA1y8", "type": "Trailer"},
              {"source": "m8e-FF8MsqU", "type": "Trailer"},
              {"source": "vKQi3bBA1y8", "type": "Trailer"}
            ],
            "links": [
              {"name": "Keanu Reeves", "category": "Cast", "url": "stremio:///search?search=Keanu"},
              {"name": "Laurence Fishburne", "category": "Cast", "url": "stremio:///search?search=Laurence"},
              {"name": "Keanu Reeves", "category": "Cast", "url": "stremio:///search?search=Keanu"},
              {"name": "Lana Wachowski", "category": "Directors", "url": "stremio:///search?search=Lana"},
              {"name": "Lilly Wachowski", "category": "Directors", "url": "stremio:///search?search=Lilly"},
              {"name": "Lana Wachowski", "category": "Writers", "url": "stremio:///search?search=Lana"},
              {"name": "Lilly Wachowski", "category": "Writers", "url": "stremio:///search?search=Lilly"}
            ]
          }
        }
        """

        let base = WatchTitle(id: "tt0133093", type: "movie", name: "The Matrix")
        let meta = try MacLCPortableWatchBackend.meta(fromData: Data(json.utf8), title: base)

        #expect(meta.cast == ["Keanu Reeves", "Laurence Fishburne"])
        #expect(meta.directors == ["Lana Wachowski", "Lilly Wachowski"])
        #expect(meta.writers == ["Lana Wachowski", "Lilly Wachowski"])
        #expect(meta.trailerYouTubeID == "vKQi3bBA1y8")
        #expect(meta.trailerYouTubeIDs == ["vKQi3bBA1y8", "m8e-FF8MsqU"])
        #expect(meta.country == "United States, Australia")
        #expect(meta.awards == nil)
        #expect(meta.released != nil)
    }
}
