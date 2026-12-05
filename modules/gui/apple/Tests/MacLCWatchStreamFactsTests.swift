/*****************************************************************************
 * MacLCWatchStreamFactsTests.swift: tests for MacLCWatchStreamFactsParser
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

@MainActor @Suite struct MacLCWatchStreamFactsTests {
    private static func languageName(_ code: String) -> String {
        let locale = Locale.current
        if let name = locale.localizedString(forLanguageCode: code), !name.isEmpty {
            return name.capitalized(with: locale)
        }
        return code.uppercased()
    }

    // MARK: - 29 Real Torrentio Fixture Streams (torrentio-tt0063350.json)

    @Test func torrentioFixtureStream00() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n4k HDR",
            description: "Night Of The Living Dead 1968 Upscaled BluRay 2160p HDR10 HEVC LPCM 1.0 x265-E\n👤 3 💾 15.77 GB ⚙️ 1337x",
            filename: "Night Of The Living Dead 1968.mkv"
        )
        #expect(facts.resolution == "4K")
        #expect(facts.dynamicRange == "HDR10")
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["PCM 1.0"])
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 3)
        #expect(facts.health == .weak)
        #expect(facts.verdict == .okay)
        #expect(facts.sizeBytes > 15_000_000_000)
        #expect(facts.provider == "1337x")
        #expect(facts.summary == "Upscaled copy, few people sharing: may pause.")
    }

    @Test func torrentioFixtureStream01() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n4k",
            description: "Night of the Living Dead 1968 2160p BluRay\n👤 39 💾 4.35 GB ⚙️ YTS",
            filename: "Night.Of.The.Living.Dead.1968.2160p.4K.BluRay.x265.10bit.AAC5.1-[YTS.MX].mkv"
        )
        #expect(facts.resolution == "4K")
        #expect(facts.dynamicRange == nil)
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["AAC 5.1"])
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 39)
        #expect(facts.health == .good)
        #expect(facts.verdict == .great)
        #expect(facts.sizeBytes > 4_000_000_000)
        #expect(facts.provider == "YTS")
        #expect(facts.summary == "Great picture, plays smoothly.")
    }

    @Test func torrentioFixtureStream02() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n4k",
            description: "Night.of.the.Living.Dead.1968.2160p.BluRay.REMUX.HEVC.SDR.LPCM.1.0-FGT\n👤 6 💾 55.47 GB ⚙️ RARBG",
            filename: "Night.of.the.Living.Dead.1968.2160p.BluRay.REMUX.HEVC.SDR.LPCM.1.0-FGT.mkv"
        )
        #expect(facts.resolution == "4K")
        #expect(facts.dynamicRange == nil)
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Remux")
        #expect(facts.audio == ["PCM 1.0"])
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 6)
        #expect(facts.health == .fair)
        #expect(facts.verdict == .good)
        #expect(facts.sizeBytes > 50_000_000_000)
        #expect(facts.provider == "RARBG")
        #expect(facts.summary == "Good picture, steady connection.")
    }

    @Test func torrentioFixtureStream03() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead 1968 1080p BluRay\n👤 100 💾 1.51 GB ⚙️ YTS",
            filename: "Night.Of.The.Living.Dead.1968.1080p.BluRay.x264-[YTS.AM].mp4"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 100)
        #expect(facts.health == .excellent)
        #expect(facts.verdict == .great)
        #expect(facts.sizeBytes > 1_500_000_000)
        #expect(facts.provider == "YTS")
    }

    @Test func torrentioFixtureStream04() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night.of.the.Living.Dead.1968.REMASTERED.1080p.BluRay.X264-AMIABLE\n👤 71 💾 9.85 GB ⚙️ RARBG",
            filename: nil
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 71)
        #expect(facts.health == .good)
        #expect(facts.verdict == .great)
        #expect(facts.sizeBytes > 9_000_000_000)
        #expect(facts.provider == "RARBG")
    }

    @Test func torrentioFixtureStream05() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night Of The Living Dead Remastered Collection 1968 2009\nNight Of The Living Dead Remastered Collection - Horror 1968 2009 1080p/01 Night Of The Living Dead Remastered - Horror 1968 Eng Rus Multi Subs 1080p [H264-mp4].mp4\n👤 10 💾 7.34 GB ⚙️ TorrentGalaxy\nMulti Subs / 🇬🇧 / 🇷🇺",
            filename: "01 Night Of The Living Dead Remastered - Horror 1968 Eng Rus Multi Subs 1080p [H264-mp4].mp4"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.languages == [Self.languageName("en"), Self.languageName("ru")])
        #expect(facts.seeders == 10)
        #expect(facts.sizeBytes > 7_000_000_000)
        #expect(facts.provider == "TorrentGalaxy")
    }

    @Test func torrentioFixtureStream06() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead 1968 1080p BluRay x264-OFT\n👤 8 💾 3.99 GB ⚙️ ThePirateBay",
            filename: "Night of the Living Dead 1968 1080p BluRay x264-OFT.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 8)
        #expect(facts.sizeBytes > 3_500_000_000)
        #expect(facts.provider == "ThePirateBay")
    }

    @Test func torrentioFixtureStream07() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "George A. Romero's Dead Trilogy REMASTERED 1080p BluRay HEVC x265-SUBS\nNight Of The Living Dead 1968 CRITERION REMASTERED 1080p BluRay x265-RARBG.mp4\n👤 7 💾 1.51 GB ⚙️ ThePirateBay",
            filename: "Night Of The Living Dead 1968 CRITERION REMASTERED 1080p BluRay x265-RARBG.mp4"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.seeders == 7)
        #expect(facts.sizeBytes > 1_500_000_000)
        #expect(facts.provider == "ThePirateBay")
    }

    @Test func torrentioFixtureStream08() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead (1968) Remastered 1080p Bluray x264 Amiab\nNight.of.the.Living.Dead.1968.REMASTERED.1080p.BluRay.X264-AMIABLE.mp4\n👤 5 💾 531.52 MB ⚙️ EXT",
            filename: "Night.of.the.Living.Dead.1968.REMASTERED.1080p.BluRay.X264-AMIABLE.mp4"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.seeders == 5)
        #expect(facts.health == .fair)
        #expect(facts.sizeBytes > 500_000_000)
        #expect(facts.provider == "EXT")
    }

    @Test func torrentioFixtureStream09() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead (1968) Remastered 1080p Bluray x264 Amiab\nNight.of.the.Living.Dead.1968.REMASTERED.1080p.BluRay.X264-AMIABLE.mkv\n👤 5 💾 9.84 GB ⚙️ EXT",
            filename: "Night.of.the.Living.Dead.1968.REMASTERED.1080p.BluRay.X264-AMIABLE.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.seeders == 5)
        #expect(facts.sizeBytes > 9_000_000_000)
        #expect(facts.provider == "EXT")
    }

    @Test func torrentioFixtureStream10() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead (1968) 1080p Ita Eng MIRCrew\n👤 4 💾 2.02 GB ⚙️ ThePirateBay\n🇬🇧 / 🇮🇹",
            filename: "La notte dei morti viventi - Night of the Living Dead (1968) 1080p h264 Ac3 Ita Eng Sub Ita Eng-MIRCrew.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.audio == ["Dolby Digital"])
        #expect(facts.languages == [Self.languageName("en"), Self.languageName("it")])
        #expect(facts.subtitleLanguages == [Self.languageName("it"), Self.languageName("en")])
        #expect(facts.seeders == 4)
        #expect(facts.health == .weak)
        #expect(facts.sizeBytes > 2_000_000_000)
        #expect(facts.provider == "ThePirateBay")
    }

    @Test func torrentioFixtureStream11() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night of the Living Dead (1968) Criterion (1080p BluRay x265 HEVC 10bit AAC 1.0 Tigole) [QxR]\n👤 4 💾 5.8 GB ⚙️ 1337x",
            filename: nil
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["AAC 1.0"])
        #expect(facts.seeders == 4)
        #expect(facts.sizeBytes > 5_000_000_000)
        #expect(facts.provider == "1337x")
    }

    @Test func torrentioFixtureStream12() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night Of The Living Dead (1968) [1080p.BluRay.x264.AAC-YTS.AM] [Napisy PL]\n👤 1 💾 1.51 GB ⚙️ BestTorrents\n🇵🇱",
            filename: "Night.Of.The.Living.Dead.1968.1080p.BluRay.x264-[YTS.AM].mp4"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["AAC"])
        #expect(facts.languages == [Self.languageName("pl")])
        #expect(facts.subtitleLanguages.contains(Self.languageName("pl")))
        #expect(facts.seeders == 1)
        #expect(facts.sizeBytes > 1_500_000_000)
        #expect(facts.provider == "BestTorrents")
    }

    @Test func torrentioFixtureStream13() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Zombies Movies Collection 1080p AV1 AC3/Opus ITA/ENG Multisub\n(1968) La Notte Dei Morti Viventi - Night Of The Living Dead.mkv\n👤 1 💾 924.45 MB ⚙️ ilCorSaRoNeRo\nMulti Subs / 🇬🇧 / 🇮🇹",
            filename: "(1968) La Notte Dei Morti Viventi - Night Of The Living Dead.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "AV1")
        #expect(facts.audio == ["Dolby Digital", "Opus"])
        #expect(facts.languages == [Self.languageName("en"), Self.languageName("it")])
        #expect(facts.seeders == 1)
        #expect(facts.sizeBytes > 900_000_000)
        #expect(facts.provider == "ilCorSaRoNeRo")
    }

    @Test func torrentioFixtureStream14() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "La noche de los muertos vivientes 1968 [BluRay 1080p][AC3 2.0 Castellano AC3 5.1-Ingles+Subs][ES-EN]\n👤 1 💾 10.77 GB ⚙️ Wolfmax4k\n🇬🇧 / 🇪🇸",
            filename: "La noche de los muertos vivientes 1968 BD1080.www.pctnew.org.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["Dolby Digital 5.1"])
        #expect(facts.languages == [Self.languageName("en"), Self.languageName("es")])
        #expect(facts.seeders == 1)
        #expect(facts.sizeBytes > 10_000_000_000)
        #expect(facts.provider == "Wolfmax4k")
    }

    @Test func torrentioFixtureStream15() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Night Of The Living Dead 1968 Remastered BDRip 1080p Ita Eng X265-NAHOM\n👤 1 💾 2.61 GB ⚙️ MagnetDL\n🇬🇧 / 🇮🇹",
            filename: "Night of the Living Dead 1968 Remastered BDRip 1080p Ita Eng x265-NAHOM.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages == [Self.languageName("en"), Self.languageName("it")])
        #expect(facts.seeders == 1)
        #expect(facts.sizeBytes > 2_500_000_000)
        #expect(facts.provider == "MagnetDL")
    }

    @Test func torrentioFixtureStream16() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n720p",
            description: "Night of the Living Dead 1968 Remastered 720p BluRay x264 DuaL-TURKO\n👤 46 💾 925.34 MB ⚙️ ThePirateBay\nDual Audio / 🇹🇷",
            filename: "Night of the Living Dead 1968 Remastered 720p BluRay x264 DuaL-TURKO.mkv"
        )
        #expect(facts.resolution == "720p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages == [Self.languageName("tr")])
        #expect(facts.seeders == 46)
        #expect(facts.health == .good)
        #expect(facts.verdict == .good)
        #expect(facts.sizeBytes > 900_000_000)
        #expect(facts.provider == "ThePirateBay")
    }

    @Test func torrentioFixtureStream17() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n720p",
            description: "La noche de los muertos vivientes Estallido zombi (2026) [Bluray 720p][Esp]\n👤 30 💾 2.43 GB ⚙️ Wolfmax4k\n🇪🇸",
            filename: "La noche de los muertos vivientes Estallido zombi (2026) [Bluray 720p][Esp].mkv"
        )
        #expect(facts.resolution == "720p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages == [Self.languageName("es")])
        #expect(facts.seeders == 30)
        #expect(facts.sizeBytes > 2_000_000_000)
        #expect(facts.provider == "Wolfmax4k")
    }

    @Test func torrentioFixtureStream18() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n720p",
            description: "Night of the Living Dead 1968 720p BluRay\n👤 28 💾 790.37 MB ⚙️ YTS",
            filename: "Night.Of.The.Living.Dead.1968.720p.BluRay.x264-[YTS.AM].mp4"
        )
        #expect(facts.resolution == "720p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 28)
        #expect(facts.sizeBytes > 700_000_000)
        #expect(facts.provider == "YTS")
    }

    @Test func torrentioFixtureStream19() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n720p",
            description: "Night Of The Living Dead 1968 720p BRRip x264-x0r\n👤 28 💾 1.62 GB ⚙️ ThePirateBay",
            filename: nil
        )
        #expect(facts.resolution == "720p")
        #expect(facts.source == "Blu-ray")
        #expect(facts.languages.isEmpty)
        #expect(facts.seeders == 28)
        #expect(facts.sizeBytes > 1_500_000_000)
        #expect(facts.provider == "ThePirateBay")
    }

    @Test func torrentioFixtureStream20() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "101 Horror Movies Mega Pack Mixed x264 [i c]\nNight of the Living Dead 1968.mkv\n👤 12 💾 2.22 GB ⚙️ TorrentGalaxy",
            filename: "Night of the Living Dead 1968.mkv"
        )
        #expect(facts.resolution == nil)
        #expect(facts.videoCodec == "AVC")
        #expect(facts.seeders == 12)
        #expect(facts.sizeBytes > 2_000_000_000)
        #expect(facts.provider == "TorrentGalaxy")
    }

    @Test func torrentioFixtureStreams21To23() {
        let cases: [(String, String, Int64)] = [
            (
                "Adam Curtis Collection (Century of the Self The Trap etc.)\nThe Living Dead (1995)/The Living Dead - 02 - You Have Used Me as a Fish Long Enough.avi\n👤 11 💾 474.51 MB ⚙️ ThePirateBay",
                "The Living Dead - 02 - You Have Used Me as a Fish Long Enough.avi",
                400_000_000
            ),
            (
                "Adam Curtis Collection (Century of the Self The Trap etc.)\nThe Living Dead (1995)/The Living Dead - 03 - The Attic.avi\n👤 11 💾 476.94 MB ⚙️ ThePirateBay",
                "The Living Dead - 03 - The Attic.avi",
                400_000_000
            ),
            (
                "Adam Curtis Collection (Century of the Self The Trap etc.)\nThe Living Dead (1995)/The Living Dead - 01 - On the Desperate Edge of Now.avi\n👤 11 💾 470.56 MB ⚙️ ThePirateBay",
                "The Living Dead - 01 - On the Desperate Edge of Now.avi",
                400_000_000
            ),
        ]
        for (description, filename, minBytes) in cases {
            let facts = MacLCWatchStreamFactsParser.facts(name: "Torrentio", description: description, filename: filename)
            #expect(facts.seeders == 11)
            #expect(facts.health == .fair)
            #expect(facts.sizeBytes > minBytes)
            #expect(facts.provider == "ThePirateBay")
        }
    }

    @Test func torrentioFixtureStream24() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "horor\nzombies/George A. Romero's Dead Series/Originals/1) Night of the Living Dead (1968).avi\n👤 6 💾 700.23 MB ⚙️ Wolfmax4k\n🇪🇸",
            filename: "1) Night of the Living Dead (1968).avi"
        )
        #expect(facts.resolution == nil)
        #expect(facts.languages == [Self.languageName("es")])
        #expect(facts.seeders == 6)
        #expect(facts.sizeBytes > 700_000_000)
        #expect(facts.provider == "Wolfmax4k")
    }

    @Test func torrentioFixtureStreams25To28() {
        let f25 = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "101 Horror Movies Mega Pack Vol 6 Mixed x264 [i c]\nNight of the Living Dead (In Color) (1968).mkv\n👤 5 💾 991.01 MB ⚙️ TorrentGalaxy",
            filename: "Night of the Living Dead (In Color) (1968).mkv"
        )
        #expect(f25.seeders == 5)
        #expect(f25.sizeBytes > 900_000_000)
        #expect(f25.provider == "TorrentGalaxy")

        let f26 = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "101 Horror Movies Mega Pack Vol 6 Mixed x264 [i c]\nNight of the Living Dead (40th Anniversary Edition).mkv\n👤 5 💾 1.31 GB ⚙️ TorrentGalaxy",
            filename: "Night of the Living Dead (40th Anniversary Edition).mkv"
        )
        #expect(f26.seeders == 5)
        #expect(f26.sizeBytes > 1_000_000_000)
        #expect(f26.provider == "TorrentGalaxy")

        let f27 = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "101 Horror Movies Mega Pack Vol 6 Mixed x264 [i c]\nNight of the Living Dead (1968).mkv\n👤 5 💾 1.64 GB ⚙️ TorrentGalaxy",
            filename: "Night of the Living Dead (1968).mkv"
        )
        #expect(f27.seeders == 5)
        #expect(f27.sizeBytes > 1_500_000_000)
        #expect(f27.provider == "TorrentGalaxy")

        let f28 = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio",
            description: "Night Of The Living Dead 30th Aniversary Edition\n👤 1 💾 4.37 GB ⚙️ ThePirateBay",
            filename: nil
        )
        #expect(f28.seeders == 1)
        #expect(f28.sizeBytes > 4_000_000_000)
        #expect(f28.provider == "ThePirateBay")
    }

    // MARK: - Specific Releases from MacLCStreamFactsTest.m

    @Test func duneRelease() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Dune.Part.Two.2024.2160p.UHD.BluRay.x265.TrueHD.Atmos.7.1.DV.HDR10-FraMeSToR",
            filename: nil
        )
        #expect(facts.resolution == "4K")
        #expect(facts.dynamicRange == "Dolby Vision")
        #expect(facts.videoCodec == "HEVC")
        #expect(facts.source == "Blu-ray")
        #expect(facts.audio == ["Dolby Atmos 7.1"])
    }

    @Test func hdcamMovie() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Movie.2025.HDCAM.x264-XYZ",
            filename: nil
        )
        #expect(facts.source == "Cam")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.verdict == .poor)
        #expect(facts.summary == "Recorded in a cinema: poor picture.")
    }

    @Test func debridStream() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "[RD+] Torrentio\n1080p",
            description: nil,
            filename: nil
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.health == .excellent)
        #expect(facts.verdict == .good)
        #expect(facts.summary == "Good picture, plays instantly.")
    }

    @Test func showSeasonNoFileLine() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Show.S01.1080p.WEB-DL.DDP5.1.H.264-GRP",
            filename: nil
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.source == "WEB-DL")
        #expect(facts.videoCodec == "AVC")
        #expect(facts.audio == ["Dolby Digital Plus 5.1"])
    }

    @Test func frenchRelease() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Le.Film.2020.FRENCH.1080p.BluRay.x264",
            filename: nil
        )
        #expect(facts.languages == [Self.languageName("fr")])
    }

    @Test func vostfrSubtitlesOnly() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Film.2021.VOSTFR.1080p.WEB",
            filename: nil
        )
        #expect(facts.subtitleLanguages == [Self.languageName("fr")])
        #expect(facts.languages.isEmpty)
        #expect(facts.source == "WEB-DL")
    }

    @Test func multiVFFHDR10Plus() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "Title.2019.MULTi.VFF.2160p.WEB-DL.HDR10Plus",
            filename: nil
        )
        #expect(facts.languages == [Self.languageName("fr")])
        #expect(facts.resolution == "4K")
        #expect(facts.dynamicRange == "HDR10+")
        #expect(facts.source == "WEB-DL")
    }

    @Test func theSpanishPrisonerDoesNotMisreadTitleAsLanguage() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: nil,
            description: "The.Spanish.Prisoner.1997.1080p.BluRay",
            filename: nil
        )
        #expect(!facts.languages.contains(Self.languageName("es")))
        #expect(facts.languages.isEmpty)
    }

    @Test func sizeParsingFormats() {
        let f1 = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film 2024\n15.77 GB", filename: nil)
        #expect(f1.sizeBytes > 15_000_000_000)

        let f2 = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film 2024\n531.52 MB", filename: nil)
        #expect(f2.sizeBytes > 500_000_000)

        let f3 = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film 2024\n1,2 GB", filename: nil)
        #expect(f3.sizeBytes > 1_200_000_000)

        let f4 = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film 2024\nSize: 2.5 GiB", filename: nil)
        #expect(f4.sizeBytes == 2_684_354_560)
    }

    @Test func middotSeparatedStatsLine() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p HDR",
            description: "Night of the Living Dead 1968 1080p BluRay\n👤 39 · 💾 4.35 GB · ⚙️ YTS",
            filename: "Night.Living.Dead.1968.mkv"
        )
        #expect(facts.resolution == "1080p")
        #expect(facts.dynamicRange == "HDR")
        #expect(facts.seeders == 39)
        #expect(facts.provider == "YTS")
        #expect(facts.sizeBytes > 4_000_000_000)
        #expect(facts.health == .good)
        #expect(facts.verdict == .great)
    }

    // MARK: - Additional Coverage: Dynamic Range, Codecs, Sources, Audio, Health & Verdicts

    @Test func dynamicRangeFormats() {
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K HDR10+", description: nil, filename: nil).dynamicRange == "HDR10+")
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K HDR10 Plus", description: nil, filename: nil).dynamicRange == "HDR10+")
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K HDR10", description: nil, filename: nil).dynamicRange == "HDR10")
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K HDR", description: nil, filename: nil).dynamicRange == "HDR")
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K HLG", description: nil, filename: nil).dynamicRange == "HLG")
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K SDR", description: nil, filename: nil).dynamicRange == nil)
        #expect(MacLCWatchStreamFactsParser.facts(name: "4K DoVi HDR10+", description: nil, filename: nil).dynamicRange == "Dolby Vision")
    }

    @Test func videoCodecs() {
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.AV01", filename: nil).videoCodec == "AV1")
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.H.265", filename: nil).videoCodec == "HEVC")
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.AVC", filename: nil).videoCodec == "AVC")
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.VP9", filename: nil).videoCodec == "VP9")
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.XviD", filename: nil).videoCodec == "XviD")
        #expect(MacLCWatchStreamFactsParser.facts(name: nil, description: "Movie.2024.MPEG-2", filename: nil).videoCodec == "MPEG-2")
    }

    @Test func sourcesAndVerdictRules() {
        let webRip = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.1080p.WEBRip\n👤 10", filename: nil)
        #expect(webRip.source == "WEBRip")
        #expect(webRip.verdict == .good)

        let hdtv = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.720p.HDTV\n👤 10", filename: nil)
        #expect(hdtv.source == "HDTV")
        #expect(hdtv.verdict == .okay)

        let dvd = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.DVDRip", filename: nil)
        #expect(dvd.source == "DVD")
        #expect(dvd.resolution == "SD")

        let screener = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2025.DVDSCR.x264", filename: nil)
        #expect(screener.source == "Screener")
        #expect(screener.verdict == .poor)
        #expect(screener.summary == "Early screener copy: uneven picture.")

        let telesync = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2025.HDTS.x264", filename: nil)
        #expect(telesync.source == "Telesync")
        #expect(telesync.verdict == .poor)
        #expect(telesync.summary == "Recorded in a cinema: poor picture.")

        let deadTorrent = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.1080p.BluRay\n👤 0", filename: nil)
        #expect(deadTorrent.health == .none)
        #expect(deadTorrent.verdict == .poor)
        #expect(deadTorrent.summary == "Nobody is sharing it right now.")

        let debridZeroSeeds = MacLCWatchStreamFactsParser.facts(name: "[AD+] Torrentio\n4K", description: "Film.2024.2160p.WEB-DL\n👤 0", filename: nil)
        #expect(debridZeroSeeds.health == .excellent)
        #expect(debridZeroSeeds.verdict == .poor) // torrent with 0 seeders still poor per MacLCStreamFacts.m
    }

    @Test func audioFormatsAndChannelPrecedence() {
        let dtsHD = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.1080p.BluRay.DTS-HD.MA.7.1", filename: nil)
        #expect(dtsHD.audio == ["DTS-HD MA 7.1"])

        let dtsX = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.2160p.BluRay.DTS:X.7.1", filename: nil)
        #expect(dtsX.audio == ["DTS:X 7.1"])

        let trueHD = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.2160p.REMUX.TrueHD.5.1", filename: nil)
        #expect(trueHD.audio == ["Dolby TrueHD 5.1"])

        let ddPlus = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.1080p.WEB-DL.DD+ 5.1", filename: nil)
        #expect(ddPlus.audio == ["Dolby Digital Plus 5.1"])

        let flac = MacLCWatchStreamFactsParser.facts(name: nil, description: "Film.2024.1080p.BluRay.FLAC.2.0", filename: nil)
        #expect(flac.audio == ["FLAC 2.0"])
    }

    @Test func emptyAndUnknownInputs() {
        let empty = MacLCWatchStreamFactsParser.facts(name: nil, description: nil, filename: nil)
        #expect(empty.resolution == nil)
        #expect(empty.dynamicRange == nil)
        #expect(empty.videoCodec == nil)
        #expect(empty.source == nil)
        #expect(empty.audio.isEmpty)
        #expect(empty.languages.isEmpty)
        #expect(empty.subtitleLanguages.isEmpty)
        #expect(empty.sizeBytes == 0)
        #expect(empty.seeders == -1)
        #expect(empty.provider == nil)
        #expect(empty.health == .unknown)
        #expect(empty.verdict == .unknown)
        #expect(empty.summary == nil)

        let nameOnly = MacLCWatchStreamFactsParser.facts(name: "Addon", description: "Just a Movie", filename: nil)
        #expect(nameOnly.verdict == .unknown)
        #expect(nameOnly.summary == nil)
    }

    @Test func flagDeduplicationAndOrdering() {
        let facts = MacLCWatchStreamFactsParser.facts(
            name: "Torrentio\n1080p",
            description: "Film 2024\n👤 25 💾 2.0 GB\n🇫🇷 / 🇺🇸 / 🇬🇧 / 🇯🇵",
            filename: nil
        )
        #expect(facts.languages == [
            Self.languageName("fr"),
            Self.languageName("en"),
            Self.languageName("ja"),
        ])
    }
}
