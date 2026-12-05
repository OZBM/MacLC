/*****************************************************************************
 * MacLCWatchStreamFacts.swift: what a stream's texts say about it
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

/* Ports MacLCStreamFacts (modules/gui/macosx/addons/MacLCStreamFacts.m) to
 * Swift for the shared MacLCUI package. Reads an add-on stream's name,
 * description (title) and filename into WatchStreamFacts without guessing
 * missing fields. */

import Foundation

public enum MacLCWatchStreamFactsParser {
    private enum Resolution: Int, Comparable {
        case unknown = 0
        case sd
        case p720
        case p1080
        case uhd4K

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String? {
            switch self {
            case .uhd4K:   "4K"
            case .p1080:   "1080p"
            case .p720:    "720p"
            case .sd:      "SD"
            case .unknown: nil
            }
        }
    }

    private enum DynamicRange: Int, Comparable {
        case unknown = 0
        case sdr
        case hlg
        case hdr
        case hdr10
        case hdr10Plus
        case dolbyVision

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String? {
            switch self {
            case .dolbyVision: "Dolby Vision"
            case .hdr10Plus:   "HDR10+"
            case .hdr10:       "HDR10"
            case .hdr:         "HDR"
            case .hlg:         "HLG"
            case .sdr, .unknown: nil
            }
        }
    }

    private enum Source: Int {
        case unknown = 0
        case remux
        case bluRay
        case webDL
        case webRip
        case hdtv
        case dvd
        case screener
        case telesync
        case cam

        var label: String? {
            switch self {
            case .remux:    "Remux"
            case .bluRay:   "Blu-ray"
            case .webDL:    "WEB-DL"
            case .webRip:   "WEBRip"
            case .hdtv:     "HDTV"
            case .dvd:      "DVD"
            case .screener: "Screener"
            case .telesync: "Telesync"
            case .cam:      "Cam"
            case .unknown:  nil
            }
        }
    }

    private struct AudioTrack {
        let format: String
        let channels: String?

        var isLossless: Bool {
            switch format {
            case "Dolby Atmos", "Dolby TrueHD", "DTS:X", "DTS-HD MA", "FLAC", "PCM":
                true
            default:
                false
            }
        }

        var isImmersive: Bool {
            format == "Dolby Atmos" || format == "DTS:X"
        }

        var displayString: String {
            if let channels, !channels.isEmpty {
                return "\(format) \(channels)"
            }
            return format
        }
    }

    private static let flagToLanguageCode: [Character: String] = [
        "🇬🇧": "en", "🇺🇸": "en",
        "🇫🇷": "fr",
        "🇪🇸": "es", "🇲🇽": "es",
        "🇮🇹": "it",
        "🇩🇪": "de",
        "🇵🇹": "pt", "🇧🇷": "pt",
        "🇷🇺": "ru",
        "🇯🇵": "ja",
        "🇰🇷": "ko",
        "🇨🇳": "zh", "🇹🇼": "zh",
        "🇮🇳": "hi",
        "🇳🇱": "nl",
        "🇵🇱": "pl",
        "🇹🇷": "tr",
        "🇸🇦": "ar",
        "🇸🇪": "sv",
        "🇩🇰": "da",
        "🇳🇴": "no",
        "🇫🇮": "fi",
        "🇨🇿": "cs",
        "🇭🇺": "hu",
        "🇬🇷": "el",
        "🇮🇱": "he",
        "🇹🇭": "th",
        "🇺🇦": "uk",
        "🇷🇴": "ro",
        "🇻🇳": "vi",
        "🇮🇩": "id",
    ]

    private static let tokenDelimiters = CharacterSet(charactersIn: ". _-[]()/\\+,")

    private static let seedersRegex = /👤\s*([0-9]+)/
    private static let sizeRegex = /(?:💾|Size:\s*)\s*([0-9]+(?:[.,][0-9]+)?)\s*(TB|GB|MB|KB|B|GiB|MiB|KiB|TiB)/.ignoresCase()
    private static let fallbackSizeRegex = /\b([0-9]+(?:[.,][0-9]+)?)\s*(TB|GB|MB|KB|GiB|MiB|KiB|TiB)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let providerRegex = /(?:⚙️|⚙)\s*([^\n\r]+)/
    private static let resolutionRegex = /(?:^|[^a-z0-9])(2160p|4k|uhd|1080p|1080i|fhd|720p|576p|480p|sd|dvdrip)(?![a-z0-9])/.ignoresCase()

    private static let dvRegex = /\b(DV|DoVi|Dolby Vision|DolbyVision)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let hdr10PlusRegex = /(?:^|[^a-z0-9])(HDR10\+|HDR10Plus|HDR10 Plus)(?![a-z0-9+])/.ignoresCase()
    private static let hdr10Regex = /\bHDR10\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let hlgRegex = /\bHLG\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let hdrRegex = /\bHDR\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let sdrRegex = /\bSDR\b/.ignoresCase().wordBoundaryKind(.simple)

    private static let av1Regex = /\b(AV1|AV01)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let hevcRegex = /\b(x265|h265|h\.265|hevc)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let avcRegex = /\b(x264|h264|h\.264|avc)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let vp9Regex = /\bvp9\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let xvidRegex = /\bxvid\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let divxRegex = /\bdivx\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let mpeg2Regex = /\b(mpeg2|mpeg-2)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let vc1Regex = /\b(vc-1|vc1)\b/.ignoresCase().wordBoundaryKind(.simple)

    private static let remuxRegex = /\b(REMUX|BDREMUX)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let bluRayRegex = /\b(BluRay|Blu-Ray|BDRip|BRRip|BD50|BD25)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let webDLRegex = /\b(WEB-DL|WEBDL|WEB)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let webRipRegex = /\b(WEBRip|WEB-Rip)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let hdtvRegex = /\b(HDTV|PDTV|DSR|TVRip)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let dvdRegex = /\b(DVDRip|DVD|DVD5|DVD9|DVD-Rip)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let compoundCamRegex = /\b(HDCAM|CAMRip)\b/.ignoresCase().wordBoundaryKind(.simple)

    private static let channelsRegex = /(?:^|[^0-9])(7[._]1|5[._]1|2[._]0|1[._]0)(?![0-9])/
    private static let atmosRegex = /\bAtmos\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let dtsxRegex = /\b(DTS:X|DTS-X|DTSX)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let trueHDRegex = /\bTrueHD\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let dtsHDRegex = /\b(DTS-HD|DTSHD|DTS-HD MA|DTS-HD\.MA)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let dtsRegex = /\bDTS\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let ddpRegex = /\b(DDP|E-AC-3|EAC3|Dolby Digital Plus)(?:\b|(?=[0-9]))|\bDD\+(?![a-zA-Z])/.ignoresCase().wordBoundaryKind(.simple)
    private static let ddRegex = /\b(AC-3|AC3|DD|Dolby Digital)(?:\b|(?=[0-9]))/.ignoresCase().wordBoundaryKind(.simple)
    private static let aacRegex = /\bAAC(?:\b|(?=[0-9]))/.ignoresCase().wordBoundaryKind(.simple)
    private static let flacRegex = /\bFLAC\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let pcmRegex = /\b(LPCM|PCM)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let opusRegex = /\bOpus\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let mp3Regex = /\bMP3\b/.ignoresCase().wordBoundaryKind(.simple)

    private static let directorsCutRegex = /\bDirector'?s Cut\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let multiAudioRegex = /\b(Multi Audio|Dual Audio|Multi-Audio|Dual-Audio)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let multiSubsRegex = /\b(Multi Subs|Multi-Subs|Multisub|Multisubs)\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let subItaRegex = /\bSub Ita\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let engSubsRegex = /\bEng Subs?\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let subEspRegex = /\bSub Esp\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let napisyPLRegex = /\bNapisy PL\b/.ignoresCase().wordBoundaryKind(.simple)
    private static let seasonTokenRegex = /^s[0-9]{1,2}(e[0-9]{1,2})?$/.ignoresCase()

    public static func facts(name: String?, description: String?, filename: String?) -> WatchStreamFacts {
        let rawName = name ?? ""
        let rawTitle = description ?? ""
        let rawFilename = filename ?? ""

        let titleLines = rawTitle
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let firstLine: String = if let first = titleLines.first {
            first
        } else if !rawFilename.isEmpty {
            rawFilename
        } else {
            rawName
        }

        // Pack detection (a season pack or collection names a file inside it on line 1).
        let statsLineIndex = titleLines.firstIndex { isStatsLine($0) }
        var hasPack = false
        if let statsLineIndex, statsLineIndex > 1 {
            hasPack = true
        } else if statsLineIndex == nil, titleLines.count > 1 {
            let line1 = titleLines[1]
            if !isStatsLine(line1) {
                let hasFlag = line1.contains { flagToLanguageCode[$0] != nil }
                let lower1 = line1.lowercased()
                if !hasFlag && !lower1.contains("multi subs") && !lower1.contains("dual audio") {
                    hasPack = true
                }
            }
        }

        var allText = ""
        if !rawName.isEmpty { allText += rawName + "\n" }
        if !rawTitle.isEmpty { allText += rawTitle + "\n" }
        if !rawFilename.isEmpty { allText += rawFilename + "\n" }

        let debridService = parseDebridService(in: allText)
        let isTorrent = allText.contains("👤")
        let seeders = parseSeeders(in: allText)
        let sizeBytes = parseSizeBytes(in: allText)
        let provider = parseProvider(in: allText)
        let health = computeHealth(debridService: debridService, isTorrent: isTorrent, seeders: seeders)

        let resolution = parseResolution(name: rawName, titleLines: titleLines, filename: rawFilename)
        let (dynamicRange, hdrFormats, _) = parseDynamicRange(in: allText)
        _ = hdrFormats
        let videoCodec = parseVideoCodec(in: allText)

        let releaseTokens = tokenize(firstLine)
        let boundaryIdx = findBoundaryIndex(in: releaseTokens)
        var postBoundaryTokenSet = Set<String>()
        if let boundaryIdx {
            for token in releaseTokens[(boundaryIdx + 1)...] {
                postBoundaryTokenSet.insert(token.uppercased())
            }
        }
        if hasPack, titleLines.count > 1 {
            let fileTokens = tokenize(titleLines[1])
            if let fileBoundary = findBoundaryIndex(in: fileTokens) {
                for token in fileTokens[(fileBoundary + 1)...] {
                    postBoundaryTokenSet.insert(token.uppercased())
                }
            }
        }
        if !rawFilename.isEmpty {
            let filenameTokens = tokenize(rawFilename)
            if let fnBoundary = findBoundaryIndex(in: filenameTokens) {
                for token in filenameTokens[(fnBoundary + 1)...] {
                    postBoundaryTokenSet.insert(token.uppercased())
                }
            }
        }

        let source = parseSource(in: allText, postBoundaryTokens: postBoundaryTokenSet, hasBoundary: boundaryIdx != nil)
        let audioTracks = parseAudio(in: allText)
        let editionNotes = parseEditionNotes(in: allText, postBoundaryTokens: postBoundaryTokenSet, hasBoundary: boundaryIdx != nil)

        let _ = isMultiLanguage(in: allText, postBoundaryTokens: postBoundaryTokenSet)
        let _ = allText.contains(multiSubsRegex)
        let subtitleCodes = parseSubtitleLanguages(in: allText, postBoundaryTokens: postBoundaryTokenSet)
        let languageCodes = parseSpokenLanguages(
            in: allText,
            titleLines: titleLines,
            releaseTokens: releaseTokens,
            boundaryIdx: boundaryIdx
        )

        let verdict = computeVerdict(
            resolution: resolution,
            source: source,
            health: health,
            debridService: debridService,
            isTorrent: isTorrent,
            seeders: seeders,
            hasAudio: !audioTracks.isEmpty,
            sizeBytes: sizeBytes
        )

        let summary = buildSummary(
            verdict: verdict,
            health: health,
            source: source,
            debridService: debridService,
            isTorrent: isTorrent,
            seeders: seeders,
            isUpscaled: editionNotes.contains("UPSCALED")
        )

        return WatchStreamFacts(
            resolution: resolution.label,
            dynamicRange: dynamicRange.label,
            videoCodec: videoCodec,
            source: source.label,
            audio: audioTracks.map(\.displayString),
            languages: languageCodes.map { displayName(forLanguageCode: $0) },
            subtitleLanguages: subtitleCodes.map { displayName(forLanguageCode: $0) },
            sizeBytes: sizeBytes,
            seeders: seeders,
            provider: provider,
            verdict: verdict,
            health: health,
            summary: summary
        )
    }

    // MARK: - Tokenization & boundaries

    private static func isStatsLine(_ line: String) -> Bool {
        line.contains("👤") || line.contains("💾") || line.contains("⚙️") || line.contains("⚙")
    }

    private static func tokenize(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        return text.components(separatedBy: tokenDelimiters).filter { !$0.isEmpty }
    }

    private static func isYearToken(_ token: String) -> Bool {
        let bytes = Array(token.utf8)
        guard bytes.count == 4 else { return false }
        let is19xx = bytes[0] == UInt8(ascii: "1") && bytes[1] == UInt8(ascii: "9")
        let is20xx = bytes[0] == UInt8(ascii: "2") && bytes[1] == UInt8(ascii: "0")
        guard is19xx || is20xx else { return false }
        return (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[2]) &&
               (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[3])
    }

    private static func isSeasonToken(_ token: String) -> Bool {
        guard token.count >= 2 else { return false }
        return token.wholeMatch(of: seasonTokenRegex) != nil
    }

    private static func findBoundaryIndex(in tokens: [String]) -> Int? {
        for (index, token) in tokens.enumerated() {
            if index > 0 && isYearToken(token) {
                return index
            }
            if isSeasonToken(token) {
                return index
            }
        }
        return nil
    }

    // MARK: - Debrid, torrent stats & health

    private static func parseDebridService(in allText: String) -> String? {
        let upper = allText.uppercased()
        if upper.contains("[RD+]") || upper.contains("[RD]") { return "Real-Debrid" }
        if upper.contains("[AD+]") || upper.contains("[AD]") { return "AllDebrid" }
        if upper.contains("[PM+]") || upper.contains("[PM]") { return "Premiumize" }
        if upper.contains("[TB+]") || upper.contains("[TB]") { return "TorBox" }
        if upper.contains("[DL+]") || upper.contains("[DL]") { return "Debrid-Link" }
        if upper.contains("[ED+]") || upper.contains("[ED]") { return "EasyDebrid" }
        if upper.contains("[OC+]") || upper.contains("[OC]") { return "Offcloud" }
        if upper.contains("[PK+]") || upper.contains("[PIKPAK+]") { return "PikPak" }
        return nil
    }

    private static func parseSeeders(in allText: String) -> Int {
        guard let match = allText.firstMatch(of: seedersRegex),
              let value = Int(match.1) else {
            return -1
        }
        return value
    }

    private static func parseSizeBytes(in allText: String) -> Int64 {
        let match = allText.firstMatch(of: sizeRegex) ?? allText.firstMatch(of: fallbackSizeRegex)
        guard let match else { return 0 }
        let numberString = String(match.1).replacingOccurrences(of: ",", with: ".")
        guard let number = Double(numberString), number.isFinite, number >= 0 else { return 0 }
        let unit = match.2.uppercased()
        let multiplier: Double
        if unit.hasPrefix("T") {
            multiplier = 1024.0 * 1024.0 * 1024.0 * 1024.0
        } else if unit.hasPrefix("G") {
            multiplier = 1024.0 * 1024.0 * 1024.0
        } else if unit.hasPrefix("M") {
            multiplier = 1024.0 * 1024.0
        } else if unit.hasPrefix("K") {
            multiplier = 1024.0
        } else {
            multiplier = 1.0
        }
        let product = (number * multiplier).rounded(.toNearestOrAwayFromZero)
        guard product.isFinite, product >= 0, product < Double(Int64.max) else { return 0 }
        return Int64(product)
    }

    private static func parseProvider(in allText: String) -> String? {
        guard let match = allText.firstMatch(of: providerRegex) else { return nil }
        let trimmed = match.1.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.components(separatedBy: .whitespaces).first, !first.isEmpty else {
            return nil
        }
        return first
    }

    private static func computeHealth(
        debridService: String?,
        isTorrent: Bool,
        seeders: Int
    ) -> WatchStreamFacts.Health {
        if debridService != nil {
            return .excellent
        } else if !isTorrent || seeders < 0 {
            return .unknown
        } else if seeders == 0 {
            return .none
        } else if seeders <= 4 {
            return .weak
        } else if seeders <= 19 {
            return .fair
        } else if seeders <= 99 {
            return .good
        } else {
            return .excellent
        }
    }

    // MARK: - Video facts

    private static func parseResolution(name: String, titleLines: [String], filename: String) -> Resolution {
        var sources: [String] = []
        if !name.isEmpty { sources.append(name) }
        let titleWithoutStats = titleLines
            .filter { !isStatsLine($0) }
            .joined(separator: "\n")
        if !titleWithoutStats.isEmpty { sources.append(titleWithoutStats) }
        if !filename.isEmpty { sources.append(filename) }

        for source in sources {
            guard let match = source.firstMatch(of: resolutionRegex) else { continue }
            let token = match.1.lowercased()
            if token == "2160p" || token == "4k" || token == "uhd" {
                return .uhd4K
            } else if token.hasPrefix("1080") || token == "fhd" {
                return .p1080
            } else if token == "720p" {
                return .p720
            } else {
                return .sd
            }
        }
        return .unknown
    }

    private static func parseDynamicRange(in allText: String) -> (DynamicRange, [String], Bool) {
        let hasDV = allText.contains(dvRegex)
        let hasHDR10Plus = allText.contains(hdr10PlusRegex)
        let hasHDR10 = allText.contains(hdr10Regex) && !hasHDR10Plus
        let hasHLG = allText.contains(hlgRegex)
        let hasHDR = allText.contains(hdrRegex) && !hasHDR10 && !hasHDR10Plus
        let hasSDR = allText.contains(sdrRegex)

        var hdrFormats: [String] = []
        if hasDV { hdrFormats.append("Dolby Vision") }
        if hasHDR10Plus { hdrFormats.append("HDR10+") }
        if hasHDR10 { hdrFormats.append("HDR10") }
        if hasHDR { hdrFormats.append("HDR") }
        if hasHLG { hdrFormats.append("HLG") }

        let dynamicRange: DynamicRange = if hasDV {
            .dolbyVision
        } else if hasHDR10Plus {
            .hdr10Plus
        } else if hasHDR10 {
            .hdr10
        } else if hasHDR {
            .hdr
        } else if hasHLG {
            .hlg
        } else if hasSDR {
            .sdr
        } else {
            .unknown
        }

        let lower = allText.lowercased()
        let tenBit = hasDV || hasHDR10Plus || hasHDR10 || hasHDR || hasHLG ||
            lower.contains("10bit") || lower.contains("10-bit") || lower.contains("hi10p")

        return (dynamicRange, hdrFormats, tenBit)
    }

    private static func parseVideoCodec(in allText: String) -> String? {
        if allText.contains(av1Regex) { return "AV1" }
        if allText.contains(hevcRegex) { return "HEVC" }
        if allText.contains(avcRegex) { return "AVC" }
        if allText.contains(vp9Regex) { return "VP9" }
        if allText.contains(xvidRegex) { return "XviD" }
        if allText.contains(divxRegex) { return "DivX" }
        if allText.contains(mpeg2Regex) { return "MPEG-2" }
        if allText.contains(vc1Regex) { return "VC-1" }
        return nil
    }

    private static func parseSource(
        in allText: String,
        postBoundaryTokens: Set<String>,
        hasBoundary: Bool
    ) -> Source {
        var source: Source = .unknown
        if allText.contains(remuxRegex) {
            source = .remux
        } else if allText.contains(bluRayRegex) {
            source = .bluRay
        } else if allText.contains(webDLRegex) && !allText.contains(webRipRegex) {
            source = .webDL
        } else if allText.contains(webRipRegex) {
            source = .webRip
        } else if allText.contains(hdtvRegex) {
            source = .hdtv
        } else if allText.contains(dvdRegex) {
            source = .dvd
        }

        let hasCam = postBoundaryTokens.contains("CAM") ||
            postBoundaryTokens.contains("HDCAM") ||
            postBoundaryTokens.contains("CAMRIP") ||
            (allText.contains(compoundCamRegex) && hasBoundary)
        let hasTelesync = postBoundaryTokens.contains("TELESYNC") ||
            postBoundaryTokens.contains("HDTS") ||
            postBoundaryTokens.contains("TS") ||
            postBoundaryTokens.contains("TELECINE") ||
            postBoundaryTokens.contains("TC")
        let hasScreener = postBoundaryTokens.contains("SCREENER") ||
            postBoundaryTokens.contains("SCR") ||
            postBoundaryTokens.contains("DVDSCR") ||
            postBoundaryTokens.contains("R5")

        if hasCam {
            source = .cam
        } else if hasTelesync && source == .unknown {
            source = .telesync
        } else if hasScreener && source == .unknown {
            source = .screener
        }
        return source
    }

    // MARK: - Audio

    private static func parseAudio(in allText: String) -> [AudioTrack] {
        var foundChannels: String?
        for match in allText.matches(of: channelsRegex) {
            let channels = String(match.1).replacingOccurrences(of: "_", with: ".")
            if channels == "7.1" {
                foundChannels = "7.1"
                break
            } else if channels == "5.1" {
                foundChannels = "5.1"
            } else if channels == "2.0" && (foundChannels == nil || foundChannels == "1.0") {
                foundChannels = "2.0"
            } else if foundChannels == nil {
                foundChannels = channels
            }
        }

        let hasAtmos = allText.contains(atmosRegex)
        let hasDTSX = allText.contains(dtsxRegex)
        let hasTrueHD = allText.contains(trueHDRegex)
        let hasDTSHD = allText.contains(dtsHDRegex)
        let hasDTS = allText.contains(dtsRegex) && !hasDTSX && !hasDTSHD
        let hasDDP = allText.contains(ddpRegex)
        let hasDD = allText.contains(ddRegex) && !hasDDP
        let hasAAC = allText.contains(aacRegex)
        let hasFLAC = allText.contains(flacRegex)
        let hasPCM = allText.contains(pcmRegex)
        let hasOpus = allText.contains(opusRegex)
        let hasMP3 = allText.contains(mp3Regex)

        var tracks: [AudioTrack] = []
        if hasAtmos {
            tracks.append(AudioTrack(format: "Dolby Atmos", channels: foundChannels))
        } else if hasDTSX {
            tracks.append(AudioTrack(format: "DTS:X", channels: foundChannels))
        } else if hasTrueHD {
            tracks.append(AudioTrack(format: "Dolby TrueHD", channels: foundChannels))
        } else if hasDTSHD {
            tracks.append(AudioTrack(format: "DTS-HD MA", channels: foundChannels))
        }

        if hasFLAC { tracks.append(AudioTrack(format: "FLAC", channels: foundChannels)) }
        if hasPCM { tracks.append(AudioTrack(format: "PCM", channels: foundChannels)) }
        if hasDTS && !hasDTSX && !hasDTSHD { tracks.append(AudioTrack(format: "DTS", channels: foundChannels)) }
        if hasDDP && !hasAtmos { tracks.append(AudioTrack(format: "Dolby Digital Plus", channels: foundChannels)) }
        if hasDD && !hasAtmos && !hasDDP { tracks.append(AudioTrack(format: "Dolby Digital", channels: foundChannels)) }
        if hasAAC { tracks.append(AudioTrack(format: "AAC", channels: foundChannels)) }
        if hasOpus { tracks.append(AudioTrack(format: "Opus", channels: foundChannels)) }
        if hasMP3 { tracks.append(AudioTrack(format: "MP3", channels: foundChannels)) }
        return tracks
    }

    // MARK: - Edition notes, languages & subtitles

    private static func parseEditionNotes(
        in allText: String,
        postBoundaryTokens: Set<String>,
        hasBoundary: Bool
    ) -> [String] {
        var notes: [String] = []
        if postBoundaryTokens.contains("REMASTERED") || postBoundaryTokens.contains("REMASTER") {
            notes.append("REMASTERED")
        }
        if postBoundaryTokens.contains("CRITERION") {
            notes.append("CRITERION")
        }
        if postBoundaryTokens.contains("EXTENDED") {
            notes.append("EXTENDED")
        }
        if hasBoundary && (postBoundaryTokens.contains("DIRECTOR'S") || allText.contains(directorsCutRegex)) {
            notes.append("Director's Cut")
        }
        if postBoundaryTokens.contains("IMAX") {
            notes.append("IMAX")
        }
        if postBoundaryTokens.contains("UNRATED") {
            notes.append("UNRATED")
        }
        if postBoundaryTokens.contains("UPSCALED") || postBoundaryTokens.contains("UPSCALE") {
            notes.append("UPSCALED")
        }
        return notes
    }

    private static func isMultiLanguage(in allText: String, postBoundaryTokens: Set<String>) -> Bool {
        postBoundaryTokens.contains("MULTI") ||
            postBoundaryTokens.contains("DUAL") ||
            allText.contains(multiAudioRegex)
    }

    private static func parseSubtitleLanguages(
        in allText: String,
        postBoundaryTokens: Set<String>
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ code: String) {
            if seen.insert(code).inserted {
                result.append(code)
            }
        }

        if postBoundaryTokens.contains("VOSTFR") || postBoundaryTokens.contains("SUBFRENCH") {
            add("fr")
        }
        if postBoundaryTokens.contains("SUBITA") || allText.contains(subItaRegex) {
            add("it")
        }
        if postBoundaryTokens.contains("SUBENG") || allText.contains(engSubsRegex) {
            add("en")
        }
        if postBoundaryTokens.contains("SUBESP") || allText.contains(subEspRegex) {
            add("es")
        }
        if allText.contains(napisyPLRegex) {
            add("pl")
        }
        return result
    }

    private static func parseSpokenLanguages(
        in allText: String,
        titleLines: [String],
        releaseTokens: [String],
        boundaryIdx: Int?
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ code: String) {
            if seen.insert(code).inserted {
                result.append(code)
            }
        }

        // Flag emojis across allText in exact order of appearance.
        for character in allText {
            if let code = flagToLanguageCode[character] {
                add(code)
            }
        }

        // Explicit language lines (with flags or Multi Subs / Dual Audio).
        for line in titleLines {
            let hasFlag = line.contains { flagToLanguageCode[$0] != nil }
            let lower = line.lowercased()
            let isExplicitLine = hasFlag || lower.contains("multi subs") || lower.contains("dual audio")
            guard isExplicitLine else { continue }
            for token in tokenize(line) {
                switch token.uppercased() {
                case "TURKO", "TUR":      add("tr")
                case "ESP", "ESPANOL":    add("es")
                case "ITA", "ITALIANO":   add("it")
                case "FRA", "FRANCAIS":   add("fr")
                case "GER", "DEUTSCH":    add("de")
                case "RUS":               add("ru")
                case "ENG", "ENGLISH":    add("en")
                default:                  break
                }
            }
        }

        // Release-name language tokens after the year or season boundary.
        if let boundaryIdx, boundaryIdx + 1 < releaseTokens.count {
            for token in releaseTokens[(boundaryIdx + 1)...] {
                switch token.uppercased() {
                case "ENG", "ENGLISH":                            add("en")
                case "FRENCH", "TRUEFRENCH", "VFF", "VFQ", "VF2": add("fr")
                case "ITA", "ITALIAN":                            add("it")
                case "SPA", "SPANISH", "CASTELLANO", "LATINO":    add("es")
                case "GER", "GERMAN", "DEUTSCH":                  add("de")
                case "RUS", "RUSSIAN":                            add("ru")
                case "JAP", "JPN", "JAPANESE":                    add("ja")
                case "KOR", "KOREAN":                             add("ko")
                case "HIN", "HINDI":                              add("hi")
                case "POR", "PORTUGUESE":                         add("pt")
                case "POL", "POLISH":                             add("pl")
                case "TUR", "TURKISH", "TURKO":                   add("tr")
                case "DUTCH":                                     add("nl")
                case "SWEDISH":                                   add("sv")
                case "DANISH":                                    add("da")
                case "NORWEGIAN":                                 add("no")
                case "FINNISH":                                   add("fi")
                case "CZECH":                                     add("cs")
                case "HUNGARIAN":                                 add("hu")
                case "GREEK":                                     add("el")
                case "HEBREW":                                    add("he")
                case "THAI":                                      add("th")
                case "UKRAINIAN":                                 add("uk")
                case "ROMANIAN":                                  add("ro")
                case "VIETNAMESE":                                add("vi")
                case "INDONESIAN":                                add("id")
                default:                                          break
                }
            }
        }

        return result
    }

    private static func displayName(forLanguageCode code: String) -> String {
        guard !code.isEmpty else { return "" }
        let locale = Locale.current
        if let name = locale.localizedString(forLanguageCode: code), !name.isEmpty {
            return name.capitalized(with: locale)
        }
        return code.uppercased()
    }

    // MARK: - Verdict & summary

    private static func computeVerdict(
        resolution: Resolution,
        source: Source,
        health: WatchStreamFacts.Health,
        debridService: String?,
        isTorrent: Bool,
        seeders: Int,
        hasAudio: Bool,
        sizeBytes: Int64
    ) -> WatchStreamFacts.Verdict {
        if source == .cam || source == .telesync || source == .screener || (isTorrent && seeders == 0) {
            return .poor
        }

        let isGoodSource = source == .remux || source == .bluRay || source == .webDL || source == .webRip || source == .hdtv
        let isTopSource = source == .remux || source == .bluRay || source == .webDL
        let isHealthGoodOrBetter = health == .good || health == .excellent || debridService != nil
        let isHealthFairOrBetter = health == .fair || isHealthGoodOrBetter

        if (resolution == .p1080 || resolution == .uhd4K) && isTopSource && isHealthGoodOrBetter {
            return .great
        } else if (resolution >= .p1080 && isGoodSource && isHealthFairOrBetter) ||
                    (resolution >= .p720 && isHealthGoodOrBetter) {
            return .good
        } else if resolution == .unknown && source == .unknown && health == .unknown && !hasAudio && sizeBytes == 0 {
            return .unknown
        } else {
            return .okay
        }
    }

    private static func buildSummary(
        verdict: WatchStreamFacts.Verdict,
        health: WatchStreamFacts.Health,
        source: Source,
        debridService: String?,
        isTorrent: Bool,
        seeders: Int,
        isUpscaled: Bool
    ) -> String? {
        switch verdict {
        case .unknown:
            return nil
        case .poor:
            if source == .cam || source == .telesync {
                return "Recorded in a cinema: poor picture."
            }
            if source == .screener {
                return "Early screener copy: uneven picture."
            }
            if isTorrent && seeders == 0 {
                return "Nobody is sharing it right now."
            }
            return "Poor quality."
        case .great:
            if isUpscaled {
                return debridService != nil
                    ? "Upscaled picture, plays instantly."
                    : "Upscaled picture, plays smoothly."
            }
            return debridService != nil
                ? "Great picture, plays instantly."
                : "Great picture, plays smoothly."
        case .good:
            if isUpscaled {
                if debridService != nil {
                    return "Upscaled picture, plays instantly."
                }
                if health == .excellent || health == .good {
                    return "Upscaled picture, plays smoothly."
                }
                return "Upscaled picture, steady connection."
            }
            if debridService != nil {
                return "Good picture, plays instantly."
            }
            if health == .excellent || health == .good {
                return "Good picture, plays smoothly."
            }
            if health == .fair {
                return "Good picture, steady connection."
            }
            return "Good picture."
        case .okay:
            let weakTorrent = isTorrent && health == .weak && debridService == nil
            if isUpscaled && weakTorrent {
                return "Upscaled copy, few people sharing: may pause."
            }
            if isUpscaled {
                return "Upscaled copy, not a true 4K master."
            }
            if weakTorrent {
                return "Very few people sharing: may pause."
            }
            if debridService != nil {
                return "Playable copy, plays instantly."
            }
            if health == .excellent || health == .good {
                return "Playable copy, plays smoothly."
            }
            if health == .fair {
                return "Playable copy, steady connection."
            }
            return "Playable copy."
        }
    }
}
