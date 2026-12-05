/*****************************************************************************
 * MacLCInnerTube.swift: YouTube InnerTube request building and JSON parsing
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

import CryptoKit
import Foundation

public enum MacLCInnerTube {
    public enum Endpoint: String, Sendable {
        case search = "search"
        case browse = "browse"
        case next = "next"
        case player = "player"
        case resolveURL = "navigation/resolve_url"
        case accountMenu = "account/account_menu"
    }

    public enum ClientProfile: Sendable {
        case web
        case ios
    }

    public struct ParsedPage: Hashable, Sendable {
        public var page: YouTubePage
        public var continuationToken: String?

        public init(page: YouTubePage, continuationToken: String? = nil) {
            self.page = page
            self.continuationToken = continuationToken
        }
    }

    public struct PlayerStream: Hashable, Sendable {
        /// The HLS master playlist; nil when YouTube sent only separate files.
        public var streamURL: URL?
        /// A DASH manifest over those separate files, for libvlc to play from a file.
        public var dashManifest: String? = nil
        public var title: String?
        public var channelName: String?
        public var channelID: String?
        public var duration: Double
    }

    public static let origin = "https://www.youtube.com"
    public static let webClientName = "WEB"
    public static let webClientVersion = "2.20261201.01.00"
    public static let iosClientName = "IOS"
    public static let iosClientVersion = "20.10.4"
    public static let iosDeviceModel = "iPhone16,2"
    public static let iosOSName = "iPhone"
    public static let iosOSVersion = "18.3.2.22D82"
    public static let iosUserAgent =
        "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)"

    // MARK: - Locale & Auth

    public static var languageCode: String {
        let first = Locale.preferredLanguages.first ?? "en"
        let code = first.split(separator: "-").first.map { String($0).lowercased() } ?? "en"
        return code.isEmpty ? "en" : code
    }

    public static var regionCode: String {
        Locale.current.region?.identifier.uppercased() ?? "US"
    }

    public static func sapisidHash(sapisid: String, timestamp: Int, origin: String = MacLCInnerTube.origin) -> String {
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    public static func buildRequest(
        endpoint: Endpoint,
        payload: [String: Any],
        client: ClientProfile = .web,
        cookies: [MacLCYouTubeCookie] = [],
        now: Date = Date()
    ) throws -> URLRequest {
        guard let url = URL(string: "\(origin)/youtubei/v1/\(endpoint.rawValue)?prettyPrint=false") else {
            throw YouTubeError(
                kind: .failed,
                title: "Couldn't build YouTube request",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }

        let clientDict: [String: Any] = switch client {
        case .web:
            [
                "clientName": webClientName,
                "clientVersion": webClientVersion,
                "hl": languageCode,
                "gl": regionCode,
            ]
        case .ios:
            [
                "clientName": iosClientName,
                "clientVersion": iosClientVersion,
                "deviceModel": iosDeviceModel,
                "osName": iosOSName,
                "osVersion": iosOSVersion,
                "userAgent": iosUserAgent,
                "hl": languageCode,
                "gl": regionCode,
            ]
        }

        var body = payload
        body["context"] = ["client": clientDict]

        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw YouTubeError(
                kind: .failed,
                title: "Couldn't build YouTube request",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = data
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue(origin, forHTTPHeaderField: "X-Origin")

        if client == .ios {
            request.setValue(iosUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("5", forHTTPHeaderField: "X-YouTube-Client-Name")
            request.setValue(iosClientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        }

        if let cookieHeader = MacLCYouTubeCookieStore.cookieHeader(for: cookies, now: now) {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
            if let sapisid = MacLCYouTubeCookieStore.sapisid(from: cookies, now: now) {
                let ts = Int(now.timeIntervalSince1970)
                request.setValue(sapisidHash(sapisid: sapisid, timestamp: ts), forHTTPHeaderField: "Authorization")
            }
        }

        return request
    }

    // MARK: - Search / Browse Parsing

    public static func parsePage(
        from data: Data,
        title: String = "",
        fallbackChannel: YouTubeChannel? = nil,
        limit: Int = 0,
        now: Date = Date()
    ) throws -> ParsedPage {
        let root = try decodeJSONDict(data)
        try throwIfAPIError(in: root)

        let channelHeader = parseChannelHeader(from: root)
        let effectiveChannel = fallbackChannel ?? channelHeader
        let playlistHeader = parsePlaylistHeader(from: root)

        var results: [YouTubeResult] = []
        var seenIDs: Set<String> = []
        var continuationToken: String?

        walkContainers(root, fallbackChannel: effectiveChannel, now: now) { result in
            if seenIDs.insert(result.id).inserted {
                results.append(result)
            }
        } continuationFound: { token in
            if continuationToken == nil, !token.isEmpty {
                continuationToken = token
            }
        }

        var mayHaveMore = continuationToken != nil
        if limit > 0, results.count > limit {
            results = Array(results.prefix(limit))
            mayHaveMore = true
        } else if limit > 0, results.count >= limit {
            mayHaveMore = true
        }

        if let playlist = playlistHeader, playlist.videoCount >= 0, results.count >= playlist.videoCount, continuationToken == nil {
            mayHaveMore = false
        }

        let resolvedTitle: String = if !title.isEmpty {
            title
        } else if let ch = channelHeader?.name, !ch.isEmpty {
            ch
        } else if let pl = playlistHeader?.title, !pl.isEmpty {
            pl
        } else {
            ""
        }

        let page = YouTubePage(
            title: resolvedTitle,
            channel: channelHeader,
            playlist: playlistHeader,
            results: results,
            mayHaveMore: mayHaveMore
        )
        return ParsedPage(page: page, continuationToken: continuationToken)
    }

    public static func mergePages(title: String, pages: [YouTubePage], limit: Int) -> YouTubePage {
        var results: [YouTubeResult] = []
        var seen: Set<String> = []
        var longest = 0
        var mayHaveMore = false

        for page in pages {
            longest = max(longest, page.results.count)
            mayHaveMore = mayHaveMore || page.mayHaveMore
        }

        for index in 0..<longest {
            for page in pages where index < page.results.count {
                let result = page.results[index]
                if seen.insert(result.id).inserted {
                    results.append(result)
                }
            }
        }

        if limit > 0, results.count > limit {
            results = Array(results.prefix(limit))
            mayHaveMore = true
        }

        return YouTubePage(title: title, results: results, mayHaveMore: mayHaveMore)
    }

    // MARK: - Next (Video Details) Parsing

    public static func parseNextDetails(from data: Data, base video: YouTubeVideo, now: Date = Date()) throws -> YouTubeVideo {
        let root = try decodeJSONDict(data)
        try throwIfAPIError(in: root)

        var updated = video

        if let primary = findFirstRenderer(named: "videoPrimaryInfoRenderer", in: root) {
            if let title = text(from: primary["title"]), !title.isEmpty {
                updated.title = title
            }
            if let viewRenderer = (primary["viewCount"] as? [String: Any])?["videoViewCountRenderer"] as? [String: Any] {
                let viewsText = text(from: viewRenderer["viewCount"]) ?? text(from: viewRenderer["shortViewCount"])
                let parsedViews = parseViewCount(viewsText)
                if parsedViews >= 0 {
                    updated.viewCount = parsedViews
                }
                if let isLive = viewRenderer["isLive"] as? Bool, isLive {
                    updated.isLive = true
                }
            }
            if let dateString = text(from: primary["dateText"]),
               let date = parseRelativeDate(dateString, now: now) ?? parseAbsoluteDate(dateString) {
                updated.published = date
            }
            let likes = parseLikeCount(from: primary)
            if likes >= 0 {
                updated.likeCount = likes
            }
        }

        if let secondary = findFirstRenderer(named: "videoSecondaryInfoRenderer", in: root) {
            if let owner = (secondary["owner"] as? [String: Any])?["videoOwnerRenderer"] as? [String: Any] {
                if let name = text(from: owner["title"]), !name.isEmpty {
                    updated.channelName = name
                }
                let channelNav = extractChannelNav(from: owner)
                if let channelID = channelNav.id {
                    updated.channelID = channelID
                }
                if let channelURL = channelNav.url {
                    updated.channelURL = channelURL
                }
                if hasVerifiedBadge(owner["badges"]) {
                    updated.isChannelVerified = true
                }
                let followers = parseAbbreviatedCount(text(from: owner["subscriberCountText"]))
                if followers >= 0 {
                    updated.channelFollowerCount = followers
                }
            }
            let description = (secondary["attributedDescription"] as? [String: Any])?["content"] as? String
                ?? text(from: secondary["description"])
            if let description, !description.isEmpty {
                updated.descriptionText = description
            }
        }

        var chapters = parseEngagementChapters(from: root, videoDuration: updated.duration)
        if chapters.isEmpty, let description = updated.descriptionText {
            chapters = parseChapters(fromDescription: description, videoDuration: updated.duration)
        }
        if !chapters.isEmpty {
            updated.chapters = chapters
        }

        return updated
    }

    // MARK: - Player Parsing

    public static func parsePlayer(from data: Data) throws -> PlayerStream {
        let root = try decodeJSONDict(data)
        try throwIfAPIError(in: root)

        let playability = root["playabilityStatus"] as? [String: Any]
        let status = playability?["status"] as? String
        if status != "OK" {
            let reason = (playability?["reason"] as? String)
                ?? text(from: ((playability?["errorScreen"] as? [String: Any])?["playerErrorMessageRenderer"] as? [String: Any])?["reason"])
                ?? "This video can't be played."
            let lower = (status ?? "").lowercased()
            let lowerReason = reason.lowercased()
            if lower == "login_required"
                || lowerReason.contains("sign in")
                || lowerReason.contains("private") {
                throw YouTubeError(kind: .signInRequired, title: "Sign in to watch this", detail: reason)
            }
            throw YouTubeError(kind: .failed, title: "Can't play this video", detail: reason)
        }

        let streamingData = root["streamingData"] as? [String: Any] ?? [:]
        let hlsURL = (streamingData["hlsManifestUrl"] as? String).flatMap(URL.init(string:))
        let dash = hlsURL == nil ? dashManifest(for: streamingData) : nil
        guard hlsURL != nil || dash != nil else {
            throw YouTubeError(
                kind: .failed,
                title: "Can't play this video",
                detail: "YouTube didn't provide a playable stream for this video."
            )
        }

        let details = root["videoDetails"] as? [String: Any]
        let duration = (details?["lengthSeconds"] as? String).flatMap(Double.init)
            ?? (details?["lengthSeconds"] as? Double)
            ?? 0

        return PlayerStream(
            streamURL: hlsURL,
            dashManifest: dash,
            title: details?["title"] as? String,
            channelName: details?["author"] as? String,
            channelID: details?["channelId"] as? String,
            duration: max(0, duration)
        )
    }


    /// Some videos (label music) come without HLS, only as separate video and
    /// audio files. googlevideo refuses open-ended requests for those files, so
    /// they are described as DASH on-demand: libvlc then asks for bounded byte
    /// ranges and plays video and audio on one clock. H.264 and AAC only, which
    /// every Apple device decodes in hardware.
    static func dashManifest(for streamingData: [String: Any]) -> String? {
        let formats = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
        func range(_ value: Any?) -> String? {
            guard let range = value as? [String: Any],
                  let start = range["start"] as? String, let end = range["end"] as? String else { return nil }
            return "\(start)-\(end)"
        }
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
        }
        var durationMs = 0
        func representations(_ prefix: String, codec: String) -> [String] {
            formats.compactMap { format in
                guard let mime = format["mimeType"] as? String, mime.hasPrefix(prefix), mime.contains(codec),
                      let url = format["url"] as? String,
                      let initRange = range(format["initRange"]), let indexRange = range(format["indexRange"]),
                      let codecs = mime.split(separator: "\"").dropFirst().first else { return nil }
                durationMs = max(durationMs, Int(format["approxDurationMs"] as? String ?? "") ?? 0)
                var attributes = "id=\"\(format["itag"] as? Int ?? 0)\" codecs=\"\(codecs)\" bandwidth=\"\(format["bitrate"] as? Int ?? 0)\""
                if let width = format["width"] as? Int, let height = format["height"] as? Int {
                    attributes += " width=\"\(width)\" height=\"\(height)\""
                }
                if let rate = format["audioSampleRate"] as? String { attributes += " audioSamplingRate=\"\(rate)\"" }
                return """
                <Representation \(attributes)><BaseURL>\(escaped(url))</BaseURL>\
                <SegmentBase indexRange="\(indexRange)"><Initialization range="\(initRange)"/></SegmentBase></Representation>
                """
            }
        }
        let video = representations("video/mp4", codec: "avc1")
        let audio = representations("audio/mp4", codec: "mp4a")
        guard !video.isEmpty, !audio.isEmpty, durationMs > 0 else { return nil }
        let duration = String(format: "PT%.3fS", Double(durationMs) / 1000)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <MPD xmlns="urn:mpeg:dash:schema:mpd:2011" profiles="urn:mpeg:dash:profile:isoff-on-demand:2011" \
        type="static" mediaPresentationDuration="\(duration)" minBufferTime="PT2S"><Period>
        <AdaptationSet mimeType="video/mp4" subsegmentAlignment="true">
        \(video.joined(separator: "\n"))
        </AdaptationSet>
        <AdaptationSet mimeType="audio/mp4" subsegmentAlignment="true">
        \(audio.joined(separator: "\n"))
        </AdaptationSet>
        </Period></MPD>
        """
    }

    // MARK: - Resolve URL & Account Menu Parsing

    public static func parseResolveURL(from data: Data) -> String? {
        guard let root = try? decodeJSONDict(data),
              let endpoint = root["endpoint"] as? [String: Any],
              let browse = endpoint["browseEndpoint"] as? [String: Any],
              let browseID = browse["browseId"] as? String,
              !browseID.isEmpty else {
            return nil
        }
        return browseID
    }

    public static func parseAccountAvatarURL(from data: Data) -> URL? {
        guard let root = try? decodeJSONDict(data),
              let header = findFirstRenderer(named: "activeAccountHeaderRenderer", in: root),
              let photo = header["accountPhoto"] as? [String: Any] else {
            return nil
        }
        let thumbs = extractThumbnails(from: photo)
        let best = thumbs.max { $0.width < $1.width }
        guard let url = best?.url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    // MARK: - URL Helpers

    public static func videoID(from url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        var candidate: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            candidate = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com")
                    || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            if url.path == "/watch" {
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                candidate = items?.first(where: { $0.name == "v" })?.value
            } else if parts.count >= 2, ["shorts", "live", "embed", "v"].contains(parts[0]) {
                candidate = parts[1]
            }
        }
        guard let candidate, isVideoID(candidate) else { return nil }
        return candidate
    }

    public static func playlistID(from url: URL) -> String? {
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let list = items.first(where: { $0.name == "list" })?.value,
           !list.isEmpty {
            return list
        }
        return nil
    }

    public static func channelBrowseID(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "channel", parts[1].hasPrefix("UC") {
            return parts[1]
        }
        return nil
    }

    // MARK: - Human String Parsing ("1.2M views", "3 days ago", "12:34")

    public static func parseDuration(_ text: String?) -> Double {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return 0
        }
        let parts = raw.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty, parts.count <= 3 else { return 0 }
        var total = 0.0
        for part in parts {
            guard part >= 0 else { return 0 }
            total = total * 60 + part
        }
        return total
    }

    public static func parseViewCount(_ text: String?) -> Int64 {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return -1
        }
        let lower = raw.lowercased()
        if lower == "no views" || lower.hasPrefix("no views") {
            return 0
        }
        return parseAbbreviatedCount(raw)
    }

    public static func parseAbbreviatedCount(_ text: String?) -> Int64 {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return -1
        }
        let pattern = #"(\d+(?:[.,]\d{3})*(?:[.,]\d+)?)\s*([KMBkmb])?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let numRange = Range(match.range(at: 1), in: raw) else {
            return -1
        }

        var numStr = String(raw[numRange])
        let suffix: String? = if let sufRange = Range(match.range(at: 2), in: raw) {
            String(raw[sufRange]).uppercased()
        } else {
            nil
        }

        if suffix != nil {
            // "1,2M" vs "1,200M"
            if !numStr.contains("."), let comma = numStr.lastIndex(of: ",") {
                let decimals = numStr.distance(from: numStr.index(after: comma), to: numStr.endIndex)
                if decimals <= 2 {
                    numStr = numStr.replacingOccurrences(of: ",", with: ".")
                } else {
                    numStr = numStr.replacingOccurrences(of: ",", with: "")
                }
            } else {
                numStr = numStr.replacingOccurrences(of: ",", with: "")
            }
        } else {
            // A full count: every separator groups thousands ("1,812,345,678", "1.234").
            numStr = numStr.filter(\.isNumber)
        }

        guard let base = Double(numStr), base.isFinite, base >= 0 else { return -1 }
        let multiplier: Double = switch suffix {
        case "K": 1_000
        case "M": 1_000_000
        case "B": 1_000_000_000
        default: 1
        }
        return Int64((base * multiplier).rounded())
    }

    public static func parseRelativeDate(_ text: String?, now: Date = Date()) -> Date? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        if lower.contains("just now") || lower == "today" {
            return now
        }
        if lower == "yesterday" {
            return now.addingTimeInterval(-86_400)
        }

        let pattern = #"(\d+)\s+(second|sec|minute|min|hour|hr|day|week|wk|month|mo|year|yr)s?\s+ago"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
              let countRange = Range(match.range(at: 1), in: lower),
              let unitRange = Range(match.range(at: 2), in: lower),
              let value = Double(lower[countRange]) else {
            return nil
        }

        let unit = String(lower[unitRange])
        let secondsPerUnit: Double = switch unit {
        case "second", "sec": 1
        case "minute", "min": 60
        case "hour", "hr": 3_600
        case "day": 86_400
        case "week", "wk": 7 * 86_400
        case "month", "mo": 30 * 86_400
        case "year", "yr": 365 * 86_400
        default: 0
        }
        guard secondsPerUnit > 0 else { return nil }
        return now.addingTimeInterval(-value * secondsPerUnit)
    }

    public static func parseChapters(fromDescription description: String, videoDuration: Double = 0) -> [YouTubeChapter] {
        let lines = description.components(separatedBy: .newlines)
        let pattern = #"^\s*[\[\(]?((?:\d{1,2}:)?\d{1,2}:\d{2})[\]\)]?\s*[-–—:|]?\s*(.+?)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var raw: [(title: String, start: Double)] = []
        for line in lines {
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = regex.firstMatch(in: line, range: range),
                  let tsRange = Range(match.range(at: 1), in: line),
                  let titleRange = Range(match.range(at: 2), in: line) else {
                continue
            }
            let start = parseDuration(String(line[tsRange]))
            let title = String(line[titleRange]).trimmingCharacters(in: CharacterSet(charactersIn: "-–—:| ").union(.whitespaces))
            guard !title.isEmpty else { continue }
            if let prev = raw.last, start <= prev.start {
                continue
            }
            raw.append((title: title, start: start))
        }

        guard raw.count >= 2, raw[0].start == 0 else { return [] }
        return finalizeChapters(raw, videoDuration: videoDuration)
    }

    // MARK: - Private JSON Decoding & Error Checking

    private static func decodeJSONDict(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty else {
            throw YouTubeError(
                kind: .failed,
                title: "Unexpected response",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw YouTubeError(
                kind: .failed,
                title: "Unexpected response",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }
        guard let dict = json as? [String: Any] else {
            throw YouTubeError(
                kind: .failed,
                title: "Unexpected response",
                detail: "YouTube changed something MacLC reads; try again later."
            )
        }
        return dict
    }

    private static func throwIfAPIError(in root: [String: Any]) throws {
        guard let error = root["error"] as? [String: Any] else { return }
        let code = error["code"] as? Int
        let status = (error["status"] as? String)?.uppercased()
        let message = (error["message"] as? String) ?? "YouTube returned an error."
        if code == 401 || status == "UNAUTHENTICATED" {
            throw YouTubeError(
                kind: .signInRequired,
                title: "Sign in to see this",
                detail: "Your YouTube session expired. Sign in again to continue."
            )
        }
        throw YouTubeError(
            kind: .failed,
            title: "Couldn't load from YouTube",
            detail: message
        )
    }

    // MARK: - Container Walker

    private static func walkContainers(
        _ node: Any,
        fallbackChannel: YouTubeChannel?,
        now: Date,
        resultFound: (YouTubeResult) -> Void,
        continuationFound: (String) -> Void
    ) {
        if let array = node as? [Any] {
            for element in array {
                walkContainers(element, fallbackChannel: fallbackChannel, now: now, resultFound: resultFound, continuationFound: continuationFound)
            }
            return
        }

        guard let dict = node as? [String: Any] else { return }

        // Check leaf renderers first.
        if let v = dict["videoRenderer"] as? [String: Any],
           let video = parseVideoRenderer(v, fallbackChannel: fallbackChannel, now: now) {
            resultFound(.video(video))
            return
        }
        if let v = dict["gridVideoRenderer"] as? [String: Any],
           let video = parseVideoRenderer(v, fallbackChannel: fallbackChannel, now: now) {
            resultFound(.video(video))
            return
        }
        if let v = dict["compactVideoRenderer"] as? [String: Any],
           let video = parseVideoRenderer(v, fallbackChannel: fallbackChannel, now: now) {
            resultFound(.video(video))
            return
        }
        if let v = dict["playlistVideoRenderer"] as? [String: Any],
           let video = parseVideoRenderer(v, fallbackChannel: fallbackChannel, now: now) {
            resultFound(.video(video))
            return
        }
        if let r = dict["reelItemRenderer"] as? [String: Any],
           let video = parseReelItemRenderer(r, fallbackChannel: fallbackChannel) {
            resultFound(.video(video))
            return
        }
        if let s = dict["shortsLockupViewModel"] as? [String: Any],
           let video = parseShortsLockupViewModel(s, fallbackChannel: fallbackChannel) {
            resultFound(.video(video))
            return
        }
        if let c = dict["channelRenderer"] as? [String: Any],
           let channel = parseChannelRenderer(c) {
            resultFound(.channel(channel))
            return
        }
        if let c = dict["gridChannelRenderer"] as? [String: Any],
           let channel = parseChannelRenderer(c) {
            resultFound(.channel(channel))
            return
        }
        if let p = dict["playlistRenderer"] as? [String: Any],
           let playlist = parsePlaylistRenderer(p) {
            resultFound(.playlist(playlist))
            return
        }
        if let p = dict["gridPlaylistRenderer"] as? [String: Any],
           let playlist = parsePlaylistRenderer(p) {
            resultFound(.playlist(playlist))
            return
        }
        if let l = dict["lockupViewModel"] as? [String: Any],
           let result = parseLockupViewModel(l, fallbackChannel: fallbackChannel, now: now) {
            resultFound(result)
            return
        }
        if let cont = dict["continuationItemRenderer"] as? [String: Any],
           let token = extractContinuationToken(from: cont) {
            continuationFound(token)
            return
        }

        // Legacy `continuations` array on list renderers.
        if let continuations = dict["continuations"] as? [Any] {
            for item in continuations {
                if let entry = item as? [String: Any],
                   let nextData = entry["nextContinuationData"] as? [String: Any],
                   let token = nextData["continuation"] as? String,
                   !token.isEmpty {
                    continuationFound(token)
                }
            }
        }

        // Special handling for `tabs`: prefer selected tab(s) with content so unselected tab stubs don't leak.
        if let tabs = dict["tabs"] as? [Any] {
            let tabDicts = tabs.compactMap { ($0 as? [String: Any])?["tabRenderer"] as? [String: Any] }
            let selectedWithContent = tabDicts.filter { ($0["selected"] as? Bool) == true && $0["content"] != nil }
            let chosen = selectedWithContent.isEmpty ? tabDicts.filter { $0["content"] != nil } : selectedWithContent
            for tab in chosen {
                if let content = tab["content"] {
                    walkContainers(content, fallbackChannel: fallbackChannel, now: now, resultFound: resultFound, continuationFound: continuationFound)
                }
            }
            for (key, value) in dict where key != "tabs" {
                if !shouldSkipContainerKey(key) {
                    walkContainers(value, fallbackChannel: fallbackChannel, now: now, resultFound: resultFound, continuationFound: continuationFound)
                }
            }
            return
        }

        let orderedKeys = containerKeysOrder(for: dict)
        for key in orderedKeys where !shouldSkipContainerKey(key) {
            if let value = dict[key] {
                walkContainers(value, fallbackChannel: fallbackChannel, now: now, resultFound: resultFound, continuationFound: continuationFound)
            }
        }
    }

    private static func containerKeysOrder(for dict: [String: Any]) -> [String] {
        let priority = [
            "contents", "primaryContents", "twoColumnSearchResultsRenderer",
            "twoColumnBrowseResultsRenderer", "sectionListRenderer", "itemSectionRenderer",
            "richGridRenderer", "richItemRenderer", "richSectionRenderer", "richShelfRenderer",
            "shelfRenderer", "reelShelfRenderer", "horizontalListRenderer",
            "expandedShelfContentsRenderer", "gridRenderer", "playlistVideoListRenderer",
            "onResponseReceivedActions", "onResponseReceivedCommands",
            "appendContinuationItemsAction", "reloadContinuationItemsCommand",
            "continuationContents", "sectionListContinuation", "richGridContinuation",
            "playlistVideoListContinuation", "gridContinuation", "itemSectionContinuation",
            "continuationItems", "items", "content",
        ]
        var result: [String] = []
        var seen: Set<String> = []
        for key in priority where dict[key] != nil {
            result.append(key)
            seen.insert(key)
        }
        for key in dict.keys.sorted() where !seen.contains(key) {
            result.append(key)
        }
        return result
    }

    private static func shouldSkipContainerKey(_ key: String) -> Bool {
        switch key {
        case "responseContext", "trackingParams", "topbar", "header", "metadata",
             "microformat", "sidebar", "adSlotRenderer", "promotedSparklesWebRenderer",
             "searchPyvRenderer", "chips", "filterMenu", "subMenu":
            true
        default:
            false
        }
    }

    private static func extractContinuationToken(from dict: [String: Any]) -> String? {
        if let endpoint = dict["continuationEndpoint"] as? [String: Any],
           let command = endpoint["continuationCommand"] as? [String: Any],
           let token = command["token"] as? String,
           !token.isEmpty {
            return token
        }
        if let button = (dict["button"] as? [String: Any])?["buttonRenderer"] as? [String: Any],
           let command = (button["command"] as? [String: Any])?["continuationCommand"] as? [String: Any],
           let token = command["token"] as? String,
           !token.isEmpty {
            return token
        }
        return nil
    }

    // MARK: - Video Renderers

    private static func parseVideoRenderer(
        _ d: [String: Any],
        fallbackChannel: YouTubeChannel?,
        now: Date
    ) -> YouTubeVideo? {
        guard let id = d["videoId"] as? String, isVideoID(id) else { return nil }
        let title = text(from: d["title"]) ?? text(from: d["headline"])
        guard let title, !title.isEmpty else { return nil }

        let ownerSource = d["ownerText"] ?? d["longBylineText"] ?? d["shortBylineText"]
        var channelName = text(from: ownerSource)
        let channelNav = extractChannelNav(fromRunsContainer: ownerSource)
        var channelID = channelNav.id
        var channelURL = channelNav.url
        var isVerified = hasVerifiedBadge(d["ownerBadges"])

        if channelName == nil, channelID == nil, let fallbackChannel {
            channelName = fallbackChannel.name
            channelID = fallbackChannel.identifierOrNil
            channelURL = fallbackChannel.url
            isVerified = fallbackChannel.isVerified
        }

        let thumbnail = bestThumbnail(from: extractThumbnails(from: d["thumbnail"]), videoID: id)

        var duration = parseDuration(text(from: d["lengthText"]))
        if duration == 0 {
            if let lenStr = d["lengthSeconds"] as? String, let secs = Double(lenStr), secs > 0 {
                duration = secs
            } else if let secs = d["lengthSeconds"] as? Double, secs > 0 {
                duration = secs
            }
        }

        var isLive = hasBadge(d["badges"], style: "BADGE_STYLE_TYPE_LIVE_NOW", label: "LIVE")
        var isUpcoming = d["upcomingEventData"] != nil

        if let overlays = d["thumbnailOverlays"] as? [[String: Any]] {
            for overlay in overlays {
                if let timeStatus = overlay["thumbnailOverlayTimeStatusRenderer"] as? [String: Any] {
                    let style = (timeStatus["style"] as? String)?.uppercased()
                    let label = text(from: timeStatus["text"])?.uppercased()
                    if style == "LIVE" || label == "LIVE" {
                        isLive = true
                    } else if style == "UPCOMING" || label == "UPCOMING" {
                        isUpcoming = true
                    } else if duration == 0, let label {
                        duration = parseDuration(label)
                    }
                }
            }
        }

        let viewsText = text(from: d["viewCountText"]) ?? text(from: d["shortViewCountText"])
        let viewCount = parseViewCount(viewsText)
        let published = parseRelativeDate(text(from: d["publishedTimeText"]), now: now)

        let navURL = (((d["navigationEndpoint"] as? [String: Any])?["commandMetadata"] as? [String: Any])?["webCommandMetadata"] as? [String: Any])?["url"] as? String
        let isShort = navURL?.contains("/shorts/") == true
            || (d["navigationEndpoint"] as? [String: Any])?["reelWatchEndpoint"] != nil

        return YouTubeVideo(
            id: id,
            title: title,
            channelName: channelName,
            channelID: channelID,
            channelURL: channelURL,
            isChannelVerified: isVerified,
            thumbnailURL: thumbnail,
            duration: isLive ? 0 : duration,
            viewCount: viewCount,
            published: published,
            isLive: isLive,
            isUpcoming: isUpcoming,
            isShort: isShort
        )
    }

    private static func parseReelItemRenderer(
        _ d: [String: Any],
        fallbackChannel: YouTubeChannel?
    ) -> YouTubeVideo? {
        guard let id = d["videoId"] as? String, isVideoID(id) else { return nil }
        let title = text(from: d["headline"])
            ?? ((d["accessibility"] as? [String: Any])?["accessibilityData"] as? [String: Any])?["label"] as? String
        guard let title, !title.isEmpty else { return nil }

        let thumbnail = bestThumbnail(from: extractThumbnails(from: d["thumbnail"]), videoID: id)
        let viewCount = parseViewCount(text(from: d["viewCountText"]))

        return YouTubeVideo(
            id: id,
            title: title,
            channelName: fallbackChannel?.name,
            channelID: fallbackChannel?.identifierOrNil,
            channelURL: fallbackChannel?.url,
            isChannelVerified: fallbackChannel?.isVerified ?? false,
            thumbnailURL: thumbnail,
            duration: 0,
            viewCount: viewCount,
            isShort: true
        )
    }

    private static func parseShortsLockupViewModel(
        _ d: [String: Any],
        fallbackChannel: YouTubeChannel?
    ) -> YouTubeVideo? {
        let onTap = (d["onTap"] as? [String: Any])?["innertubeCommand"] as? [String: Any]
        let reelVideoID = (onTap?["reelWatchEndpoint"] as? [String: Any])?["videoId"] as? String
        let webURL = ((onTap?["commandMetadata"] as? [String: Any])?["webCommandMetadata"] as? [String: Any])?["url"] as? String
        let entitySuffix = (d["entityId"] as? String)?.split(separator: "-").last.map(String.init)
        let urlID = webURL.flatMap { URL(string: origin + $0) }.flatMap(videoID(from:))

        guard let id = [reelVideoID, urlID, entitySuffix].compactMap({ $0 }).first(where: isVideoID) else {
            return nil
        }

        let overlay = d["overlayMetadata"] as? [String: Any]
        let title = text(from: overlay?["primaryText"]) ?? (d["accessibilityText"] as? String)
        guard let title, !title.isEmpty else { return nil }

        let viewCount = parseViewCount(text(from: overlay?["secondaryText"]))
        let thumbnail = bestThumbnail(from: extractThumbnails(from: d["thumbnail"]), videoID: id)

        return YouTubeVideo(
            id: id,
            title: title,
            channelName: fallbackChannel?.name,
            channelID: fallbackChannel?.identifierOrNil,
            channelURL: fallbackChannel?.url,
            isChannelVerified: fallbackChannel?.isVerified ?? false,
            thumbnailURL: thumbnail,
            duration: 0,
            viewCount: viewCount,
            isShort: true
        )
    }

    // MARK: - LockupViewModel

    private static func parseLockupViewModel(
        _ d: [String: Any],
        fallbackChannel: YouTubeChannel?,
        now: Date
    ) -> YouTubeResult? {
        let contentType = (d["contentType"] as? String) ?? ""
        let contentID = d["contentId"] as? String
        let onTap = ((d["rendererContext"] as? [String: Any])?["commandContext"] as? [String: Any])?["onTap"] as? [String: Any]
        let command = onTap?["innertubeCommand"] as? [String: Any]
        let watchID = (command?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        let reelID = (command?["reelWatchEndpoint"] as? [String: Any])?["videoId"] as? String
        let browseID = (command?["browseEndpoint"] as? [String: Any])?["browseId"] as? String

        let metadata = (d["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        guard let title = text(from: metadata?["title"]), !title.isEmpty else { return nil }

        let rows = ((metadata?["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any])?["metadataRows"] as? [[String: Any]] ?? []
        let rowStrings: [[String]] = rows.map { row in
            let parts = row["metadataParts"] as? [[String: Any]] ?? []
            return parts.compactMap { part in
                text(from: part["text"])
            }
        }

        if contentType == "LOCKUP_CONTENT_TYPE_PLAYLIST" || contentType == "LOCKUP_CONTENT_TYPE_PODCAST"
            || (browseID != nil && isPlaylistID(browseID ?? "")) {
            let rawID = browseID ?? contentID ?? ""
            let playlistID = rawID.hasPrefix("VL") ? String(rawID.dropFirst(2)) : rawID
            guard !playlistID.isEmpty else { return nil }

            let thumbVM = (((d["contentImage"] as? [String: Any])?["collectionThumbnailViewModel"] as? [String: Any])?["primaryThumbnail"] as? [String: Any])?["thumbnailViewModel"] as? [String: Any]
                ?? (d["contentImage"] as? [String: Any])?["thumbnailViewModel"] as? [String: Any]
            let thumb = bestThumbnail(from: extractThumbnails(from: thumbVM?["image"]), videoID: nil)
            let channelName = rowStrings.first?.first
            var videoCount = -1
            if let badge = firstLockupBadgeText(from: thumbVM) {
                let parsed = parseAbbreviatedCount(badge)
                if parsed >= 0 { videoCount = Int(parsed) }
            }

            return .playlist(YouTubePlaylist(
                id: playlistID,
                title: title,
                channelName: channelName,
                videoCount: videoCount,
                thumbnailURL: thumb
            ))
        }

        if contentType == "LOCKUP_CONTENT_TYPE_CHANNEL" {
            let id = browseID ?? contentID ?? ""
            guard !id.isEmpty, let url = URL(string: "\(origin)/channel/\(id)") else { return nil }
            return .channel(YouTubeChannel(id: id, name: title, url: url))
        }

        // Video (or short)
        guard let vid = [watchID, reelID, contentID].compactMap({ $0 }).first(where: isVideoID) else {
            return nil
        }

        let thumbVM = (d["contentImage"] as? [String: Any])?["thumbnailViewModel"] as? [String: Any]
        let thumbnail = bestThumbnail(from: extractThumbnails(from: thumbVM?["image"]), videoID: vid)
        let badgeText = firstLockupBadgeText(from: thumbVM)
        let upperBadge = badgeText?.uppercased() ?? ""
        let isLive = upperBadge == "LIVE"
        let isShort = reelID != nil || upperBadge == "SHORTS"
        let duration = isLive ? 0 : parseDuration(badgeText)

        var channelName = rowStrings.first?.first
        var viewCount: Int64 = -1
        var published: Date?

        let metaParts = rowStrings.dropFirst().flatMap { $0 }
        for part in metaParts {
            let lower = part.lowercased()
            if lower.contains("view") || lower.contains("watching") {
                viewCount = parseViewCount(part)
            } else if lower.contains("ago") || lower.contains("just now") {
                published = parseRelativeDate(part, now: now)
            }
        }

        let avatarCommand = ((((metadata?["image"] as? [String: Any])?["decoratedAvatarViewModel"] as? [String: Any])?["rendererContext"] as? [String: Any])?["commandContext"] as? [String: Any])?["onTap"] as? [String: Any]
        let avatarBrowse = (avatarCommand?["innertubeCommand"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
        var channelID = avatarBrowse?["browseId"] as? String
        var channelURL = (avatarBrowse?["canonicalBaseUrl"] as? String).flatMap { URL(string: origin + $0) }
            ?? channelID.flatMap { URL(string: "\(origin)/channel/\($0)") }

        if channelName == nil, channelID == nil, let fallbackChannel {
            channelName = fallbackChannel.name
            channelID = fallbackChannel.identifierOrNil
            channelURL = fallbackChannel.url
        }

        return .video(YouTubeVideo(
            id: vid,
            title: title,
            channelName: channelName,
            channelID: channelID,
            channelURL: channelURL,
            isChannelVerified: fallbackChannel?.isVerified ?? false,
            thumbnailURL: thumbnail,
            duration: duration,
            viewCount: viewCount,
            published: published,
            isLive: isLive,
            isShort: isShort
        ))
    }

    private static func firstLockupBadgeText(from thumbVM: [String: Any]?) -> String? {
        guard let overlays = thumbVM?["overlays"] as? [[String: Any]] else { return nil }
        for overlay in overlays {
            if let badgeOverlay = overlay["thumbnailOverlayBadgeViewModel"] as? [String: Any],
               let badges = badgeOverlay["thumbnailBadges"] as? [[String: Any]] {
                for badge in badges {
                    if let vm = badge["thumbnailBadgeViewModel"] as? [String: Any],
                       let label = vm["text"] as? String, !label.isEmpty {
                        return label
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Channel & Playlist Renderers

    private static func parseChannelRenderer(_ d: [String: Any]) -> YouTubeChannel? {
        let id = (d["channelId"] as? String) ?? ""
        let name = text(from: d["title"]) ?? text(from: d["displayName"])
        guard let name, !name.isEmpty else { return nil }

        let browse = (d["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
        let browseID = (browse?["browseId"] as? String) ?? id
        let canonical = browse?["canonicalBaseUrl"] as? String

        var handle: String?
        if let canonical, canonical.hasPrefix("/@") {
            handle = String(canonical.dropFirst())
        }

        // In modern YouTube search, `subscriberCountText` holds "@handle" and `videoCountText` holds "577K subscribers".
        let subText = text(from: d["subscriberCountText"])
        let vidText = text(from: d["videoCountText"])
        var subscriberCount: Int64 = -1

        if let subText {
            if subText.hasPrefix("@") {
                handle = handle ?? subText
            } else if subText.lowercased().contains("subscriber") {
                subscriberCount = parseAbbreviatedCount(subText)
            }
        }
        if subscriberCount < 0, let vidText, vidText.lowercased().contains("subscriber") {
            subscriberCount = parseAbbreviatedCount(vidText)
        }

        let resolvedID = browseID.isEmpty ? id : browseID
        let url: URL? = if let canonical, !canonical.isEmpty {
            URL(string: origin + canonical)
        } else if !resolvedID.isEmpty {
            URL(string: "\(origin)/channel/\(resolvedID)")
        } else if let handle {
            URL(string: "\(origin)/\(handle)")
        } else {
            nil
        }
        guard let url else { return nil }

        let avatarURL = bestAvatarURL(from: extractThumbnails(from: d["thumbnail"]))
        let description = text(from: d["descriptionSnippet"])
        let verified = hasVerifiedBadge(d["ownerBadges"])

        return YouTubeChannel(
            id: resolvedID,
            name: name,
            handle: handle,
            url: url,
            avatarURL: avatarURL,
            subscriberCount: subscriberCount,
            descriptionText: description,
            isVerified: verified
        )
    }

    private static func parsePlaylistRenderer(_ d: [String: Any]) -> YouTubePlaylist? {
        guard let id = d["playlistId"] as? String, !id.isEmpty,
              let title = text(from: d["title"]), !title.isEmpty else {
            return nil
        }

        let channelName = text(from: d["shortBylineText"]) ?? text(from: d["longBylineText"])
        let count: Int = if let countNum = d["videoCount"] as? Int {
            countNum
        } else if let countStr = d["videoCount"] as? String, let parsed = Int(countStr) {
            parsed
        } else {
            Int(parseAbbreviatedCount(text(from: d["videoCountText"]) ?? text(from: d["videoCountShortText"])))
        }

        let thumbContainer = d["thumbnails"]
            ?? d["thumbnail"]
            ?? ((d["thumbnailRenderer"] as? [String: Any])?["playlistVideoThumbnailRenderer"] as? [String: Any])?["thumbnail"]
        let thumbnail = bestThumbnail(from: extractThumbnails(from: thumbContainer), videoID: nil)

        return YouTubePlaylist(
            id: id,
            title: title,
            channelName: channelName,
            videoCount: count >= 0 ? count : -1,
            thumbnailURL: thumbnail
        )
    }

    // MARK: - Page Header Parsing

    private static func parseChannelHeader(from root: [String: Any]) -> YouTubeChannel? {
        let metadata = (root["metadata"] as? [String: Any])?["channelMetadataRenderer"] as? [String: Any]
        let header = root["header"] as? [String: Any]
        let c4 = header?["c4TabbedHeaderRenderer"] as? [String: Any]
        let pageHeader = (header?["pageHeaderRenderer"] as? [String: Any])?["content"] as? [String: Any]
        let pageVM = pageHeader?["pageHeaderViewModel"] as? [String: Any]

        let id = (c4?["channelId"] as? String)
            ?? (metadata?["externalId"] as? String)
            ?? ""
        let name = (c4?["title"] as? String)
            ?? text(from: (pageVM?["title"] as? [String: Any])?["dynamicTextViewModel"] as? [String: Any])
            ?? (metadata?["title"] as? String)
        guard let name, !name.isEmpty, (!id.isEmpty || metadata != nil || c4 != nil || pageVM != nil) else {
            return nil
        }

        var handle: String?
        if let vanity = metadata?["vanityChannelUrl"] as? String,
           let last = URL(string: vanity)?.lastPathComponent, last.hasPrefix("@") {
            handle = last
        }

        var subscriberCount = parseAbbreviatedCount(text(from: c4?["subscriberCountText"]))
        if let rows = ((pageVM?["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any])?["metadataRows"] as? [[String: Any]] {
            for row in rows {
                for part in (row["metadataParts"] as? [[String: Any]] ?? []) {
                    if let s = text(from: part["text"]) {
                        if s.hasPrefix("@") {
                            handle = handle ?? s
                        } else if s.lowercased().contains("subscriber"), subscriberCount < 0 {
                            subscriberCount = parseAbbreviatedCount(s)
                        }
                    }
                }
            }
        }

        let url: URL? = if !id.isEmpty {
            URL(string: "\(origin)/channel/\(id)")
        } else if let vanity = metadata?["channelUrl"] as? String {
            URL(string: vanity)
        } else if let handle {
            URL(string: "\(origin)/\(handle)")
        } else {
            nil
        }
        guard let url else { return nil }

        let avatarThumbs = extractThumbnails(from: c4?["avatar"])
            + extractThumbnails(from: (((pageVM?["image"] as? [String: Any])?["decoratedAvatarViewModel"] as? [String: Any])?["avatar"] as? [String: Any])?["avatarViewModel"] as? [String: Any])
            + extractThumbnails(from: metadata?["avatar"])
        let bannerThumbs = extractThumbnails(from: c4?["banner"])
            + extractThumbnails(from: (pageVM?["banner"] as? [String: Any])?["imageBannerViewModel"])

        let description = (metadata?["description"] as? String)
            ?? text(from: ((pageVM?["description"] as? [String: Any])?["descriptionPreviewViewModel"] as? [String: Any])?["description"])
        let verified = hasVerifiedBadge(c4?["badges"])

        return YouTubeChannel(
            id: id,
            name: name,
            handle: handle,
            url: url,
            avatarURL: bestAvatarURL(from: avatarThumbs),
            bannerURL: bestBannerURL(from: bannerThumbs),
            subscriberCount: subscriberCount,
            descriptionText: description,
            isVerified: verified
        )
    }

    private static func parsePlaylistHeader(from root: [String: Any]) -> YouTubePlaylist? {
        let header = (root["header"] as? [String: Any])?["playlistHeaderRenderer"] as? [String: Any]
        let meta = (root["metadata"] as? [String: Any])?["playlistMetadataRenderer"] as? [String: Any]
        let micro = (root["microformat"] as? [String: Any])?["microformatDataRenderer"] as? [String: Any]

        let id = (header?["playlistId"] as? String)
            ?? (meta?["urlCanonical"] as? String).flatMap(URL.init(string:)).flatMap(playlistID(from:))
            ?? (micro?["urlCanonical"] as? String).flatMap(URL.init(string:)).flatMap(playlistID(from:))
        let title = text(from: header?["title"]) ?? (meta?["title"] as? String)
        guard let id, !id.isEmpty, let title, !title.isEmpty else { return nil }

        let channelName = text(from: header?["ownerText"])
        let count = Int(parseAbbreviatedCount(text(from: header?["numVideosText"])))
        let thumbContainer = ((header?["playlistHeaderBanner"] as? [String: Any])?["heroPlaylistThumbnailRenderer"] as? [String: Any])?["thumbnail"]
        let thumbnail = bestThumbnail(from: extractThumbnails(from: thumbContainer), videoID: nil)

        return YouTubePlaylist(
            id: id,
            title: title,
            channelName: channelName,
            videoCount: count >= 0 ? count : -1,
            thumbnailURL: thumbnail
        )
    }

    // MARK: - Next / Chapters Helpers

    private static func parseLikeCount(from primary: [String: Any]) -> Int64 {
        guard let buttons = ((primary["videoActions"] as? [String: Any])?["menuRenderer"] as? [String: Any])?["topLevelButtons"] as? [[String: Any]] else {
            return -1
        }
        for button in buttons {
            if let toggle = button["toggleButtonRenderer"] as? [String: Any] {
                let iconType = (toggle["defaultIcon"] as? [String: Any])?["iconType"] as? String
                if iconType == "LIKE" {
                    let count = parseAbbreviatedCount(text(from: toggle["defaultText"]))
                    if count >= 0 { return count }
                }
            }
            if let segmented = button["segmentedLikeDislikeButtonViewModel"] as? [String: Any],
               let likeVM = (segmented["likeButtonViewModel"] as? [String: Any])?["likeButtonViewModel"] as? [String: Any],
               let toggleVM = (likeVM["toggleButtonViewModel"] as? [String: Any])?["toggleButtonViewModel"] as? [String: Any],
               let buttonVM = (toggleVM["defaultButtonViewModel"] as? [String: Any])?["buttonViewModel"] as? [String: Any] {
                let label = (buttonVM["title"] as? String) ?? (buttonVM["accessibilityText"] as? String)
                let count = parseAbbreviatedCount(label)
                if count >= 0 { return count }
            }
        }
        return -1
    }

    private static func parseEngagementChapters(from root: [String: Any], videoDuration: Double) -> [YouTubeChapter] {
        guard let panels = root["engagementPanels"] as? [[String: Any]] else { return [] }
        for panel in panels {
            guard let section = panel["engagementPanelSectionListRenderer"] as? [String: Any] else { continue }
            let identifier = (section["panelIdentifier"] as? String) ?? ""
            guard identifier.contains("chapters") || findFirstRenderer(named: "macroMarkersListRenderer", in: section) != nil else {
                continue
            }
            guard let list = findFirstRenderer(named: "macroMarkersListRenderer", in: section),
                  let contents = list["contents"] as? [[String: Any]] else {
                continue
            }
            var raw: [(title: String, start: Double)] = []
            for item in contents {
                guard let marker = item["macroMarkersListItemRenderer"] as? [String: Any] else { continue }
                let title = text(from: marker["title"]) ?? ""
                let watch = ((marker["onTap"] as? [String: Any])?["watchEndpoint"] as? [String: Any])
                let start: Double? = if let secs = watch?["startTimeSeconds"] as? Double {
                    secs
                } else if let secs = watch?["startTimeSeconds"] as? Int {
                    Double(secs)
                } else {
                    text(from: marker["timeDescription"]).map { parseDuration($0) }
                }
                guard let start, start >= 0 else { continue }
                raw.append((title: title, start: start))
            }
            if !raw.isEmpty {
                return finalizeChapters(raw, videoDuration: videoDuration)
            }
        }
        return []
    }

    private static func finalizeChapters(_ raw: [(title: String, start: Double)], videoDuration: Double) -> [YouTubeChapter] {
        raw.enumerated().map { index, item in
            let nextStart = index + 1 < raw.count ? raw[index + 1].start : max(item.start, videoDuration)
            return YouTubeChapter(title: item.title, start: item.start, end: max(item.start, nextStart))
        }
    }

    // MARK: - Generic JSON Utilities

    private static func findFirstRenderer(named name: String, in node: Any) -> [String: Any]? {
        if let dict = node as? [String: Any] {
            if let found = dict[name] as? [String: Any] {
                return found
            }
            for value in dict.values {
                if let found = findFirstRenderer(named: name, in: value) {
                    return found
                }
            }
        } else if let array = node as? [Any] {
            for element in array {
                if let found = findFirstRenderer(named: name, in: element) {
                    return found
                }
            }
        }
        return nil
    }

    static func text(from value: Any?) -> String? {
        if let str = value as? String {
            return str.isEmpty ? nil : str
        }
        guard let dict = value as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String, !simple.isEmpty {
            return simple
        }
        if let content = dict["content"] as? String, !content.isEmpty {
            return content
        }
        if let innerText = dict["text"] {
            return text(from: innerText)
        }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private static func extractChannelNav(fromRunsContainer container: Any?) -> (id: String?, url: URL?) {
        guard let dict = container as? [String: Any] else { return (nil, nil) }
        if let runs = dict["runs"] as? [[String: Any]] {
            for run in runs {
                let nav = extractChannelNav(from: run)
                if nav.id != nil || nav.url != nil { return nav }
            }
        }
        return extractChannelNav(from: dict)
    }

    private static func extractChannelNav(from dict: [String: Any]) -> (id: String?, url: URL?) {
        guard let nav = dict["navigationEndpoint"] as? [String: Any],
              let browse = nav["browseEndpoint"] as? [String: Any] else {
            return (nil, nil)
        }
        let id = (browse["browseId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let canonical = browse["canonicalBaseUrl"] as? String
        let url: URL? = if let canonical, !canonical.isEmpty {
            URL(string: origin + canonical)
        } else if let id {
            URL(string: "\(origin)/channel/\(id)")
        } else {
            nil
        }
        return (id, url)
    }

    private static func hasVerifiedBadge(_ value: Any?) -> Bool {
        hasBadge(value, style: "BADGE_STYLE_TYPE_VERIFIED", label: nil)
            || hasBadge(value, style: "BADGE_STYLE_TYPE_VERIFIED_ARTIST", label: nil)
    }

    private static func hasBadge(_ value: Any?, style: String, label: String?) -> Bool {
        guard let badges = value as? [[String: Any]] else { return false }
        for entry in badges {
            guard let renderer = entry["metadataBadgeRenderer"] as? [String: Any] else { continue }
            if let badgeStyle = renderer["style"] as? String, badgeStyle == style {
                return true
            }
            if let label, (renderer["label"] as? String)?.uppercased() == label {
                return true
            }
        }
        return false
    }

    private struct ThumbnailCandidate {
        var url: URL
        var width: Double
        var height: Double
        var explicitWidth: Bool
    }

    private static func extractThumbnails(from value: Any?) -> [ThumbnailCandidate] {
        var array: [[String: Any]] = []
        if let list = value as? [[String: Any]] {
            array = list
        } else if let dict = value as? [String: Any] {
            if let thumbs = dict["thumbnails"] as? [[String: Any]] {
                array = thumbs
            } else if let sources = dict["sources"] as? [[String: Any]] {
                array = sources
            } else if let image = dict["image"] {
                return extractThumbnails(from: image)
            }
        }

        return array.compactMap { item in
            guard var urlString = item["url"] as? String, !urlString.isEmpty else { return nil }
            if urlString.hasPrefix("//") { urlString = "https:" + urlString }
            guard let url = URL(string: urlString), url.scheme != nil, url.host != nil else { return nil }
            let w = (item["width"] as? Double) ?? (item["width"] as? Int).map(Double.init) ?? 0
            let h = (item["height"] as? Double) ?? (item["height"] as? Int).map(Double.init) ?? 0
            return ThumbnailCandidate(url: url, width: w, height: h, explicitWidth: w > 0)
        }
    }

    private static func bestThumbnail(from candidates: [ThumbnailCandidate], videoID: String?) -> URL? {
        var wide: [ThumbnailCandidate] = []
        var all: [ThumbnailCandidate] = []

        for item in candidates {
            let path = item.url.path
            var w = item.width
            let h = item.height
            var is16x9 = item.explicitWidth && h > 0 && abs(w / h - 16.0 / 9.0) < 0.05
            if !is16x9 {
                let named: Double = (path.contains("maxresdefault") || path.contains("hq720")) ? 1280
                    : path.contains("mqdefault") ? 320 : 0
                if named > 0, !(item.explicitWidth && h > 0) {
                    is16x9 = true
                    if w <= 0 { w = named }
                }
            }
            guard w > 0 else { continue }
            let entry = ThumbnailCandidate(url: item.url, width: w, height: h, explicitWidth: item.explicitWidth)
            all.append(entry)
            if is16x9 { wide.append(entry) }
        }

        let pool = wide.isEmpty ? all : wide
        var best: ThumbnailCandidate?
        for e in pool {
            guard let current = best else {
                best = e
                continue
            }
            let better: Bool
            if e.width == current.width {
                let eWebp = e.url.pathExtension == "webp" ? 1 : 0
                let cWebp = current.url.pathExtension == "webp" ? 1 : 0
                better = eWebp < cWebp || (eWebp == cWebp && e.explicitWidth && !current.explicitWidth)
            } else if e.width >= 640 && current.width >= 640 {
                better = e.width < current.width
            } else {
                better = e.width >= 640 || (current.width < 640 && e.width > current.width)
            }
            if better { best = e }
        }

        if let best { return best.url }
        if let first = candidates.first { return first.url }
        if let videoID {
            return URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
        }
        return nil
    }

    private static func bestAvatarURL(from candidates: [ThumbnailCandidate]) -> URL? {
        let square = candidates.filter { $0.width > 0 && abs($0.width - $0.height) <= 2 }
        return (square.isEmpty ? candidates : square).max { $0.width < $1.width }?.url
    }

    private static func bestBannerURL(from candidates: [ThumbnailCandidate]) -> URL? {
        let wide = candidates.filter { $0.height > 0 && $0.width / $0.height >= 2.5 }
        return (wide.isEmpty ? candidates : wide).max { $0.width < $1.width }?.url
    }

    private static func parseAbsoluteDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["MMM d, yyyy", "MMMM d, yyyy", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return date
            }
        }
        return nil
    }

    private static func isVideoID(_ s: String) -> Bool {
        guard s.count == 11 else { return false }
        return s.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "A" && scalar <= "Z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "-" || scalar == "_"
        }
    }

    private static func isPlaylistID(_ s: String) -> Bool {
        let prefixes = ["PL", "UU", "LL", "WL", "OL", "RD", "FL", "VL"]
        return prefixes.contains { s.hasPrefix($0) && (s.count > 2 || s == "LL" || s == "WL") }
    }
}

private extension YouTubeChannel {
    var identifierOrNil: String? { id.isEmpty ? nil : id }
}
