/*****************************************************************************
 * MacLCInnerTubeTests.swift: InnerTube parsing, auth and backend tests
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
import os
import Testing
@testable import MacLCUI

// Serialized: MockURLProtocol keeps one global handler.
@MainActor @Suite(.serialized) struct MacLCInnerTubeTests {

    // MARK: - Search response parsing

    @Test func parsesSearchResultsAcrossRenderers() throws {
        let json = """
        {
          "contents": {
            "twoColumnSearchResultsRenderer": {
              "primaryContents": {
                "sectionListRenderer": {
                  "contents": [
                    {
                      "itemSectionRenderer": {
                        "contents": [
                          {
                            "videoRenderer": {
                              "videoId": "aqz-KE-bpKQ",
                              "title": { "runs": [{ "text": "Big Buck Bunny 4K" }] },
                              "ownerText": {
                                "runs": [{
                                  "text": "Blender Studio",
                                  "navigationEndpoint": {
                                    "browseEndpoint": {
                                      "browseId": "UCSMOQeBJ2RAnuFungnQOxLg",
                                      "canonicalBaseUrl": "/@BlenderStudio"
                                    }
                                  }
                                }]
                              },
                              "ownerBadges": [{
                                "metadataBadgeRenderer": { "style": "BADGE_STYLE_TYPE_VERIFIED" }
                              }],
                              "thumbnail": {
                                "thumbnails": [
                                  { "url": "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg", "width": 480, "height": 360 },
                                  { "url": "https://i.ytimg.com/vi/aqz-KE-bpKQ/hq720.jpg", "width": 1280, "height": 720 }
                                ]
                              },
                              "lengthText": { "simpleText": "12:34" },
                              "viewCountText": { "simpleText": "1.2M views" },
                              "publishedTimeText": { "simpleText": "3 days ago" }
                            }
                          },
                          {
                            "channelRenderer": {
                              "channelId": "UCSMOQeBJ2RAnuFungnQOxLg",
                              "title": { "simpleText": "Blender Studio" },
                              "navigationEndpoint": {
                                "browseEndpoint": {
                                  "browseId": "UCSMOQeBJ2RAnuFungnQOxLg",
                                  "canonicalBaseUrl": "/@BlenderStudio"
                                }
                              },
                              "subscriberCountText": { "simpleText": "@BlenderStudio" },
                              "videoCountText": { "simpleText": "577K subscribers" },
                              "descriptionSnippet": { "runs": [{ "text": "Open movies and training" }] },
                              "ownerBadges": [{
                                "metadataBadgeRenderer": { "style": "BADGE_STYLE_TYPE_VERIFIED" }
                              }],
                              "thumbnail": {
                                "thumbnails": [
                                  { "url": "//yt3.googleusercontent.com/avatar=s176", "width": 176, "height": 176 }
                                ]
                              }
                            }
                          },
                          {
                            "playlistRenderer": {
                              "playlistId": "PL6B3937A5D230E335",
                              "title": { "simpleText": "Blender Open Movies" },
                              "shortBylineText": { "runs": [{ "text": "Blender Studio" }] },
                              "videoCount": "12",
                              "thumbnails": [{
                                "thumbnails": [
                                  { "url": "https://i.ytimg.com/vi/aqz-KE-bpKQ/mqdefault.jpg", "width": 320, "height": 180 }
                                ]
                              }]
                            }
                          },
                          {
                            "lockupViewModel": {
                              "contentId": "M7lc1UVf-VE",
                              "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
                              "contentImage": {
                                "thumbnailViewModel": {
                                  "image": {
                                    "sources": [
                                      { "url": "https://i.ytimg.com/vi/M7lc1UVf-VE/hq720.jpg", "width": 1280, "height": 720 }
                                    ]
                                  },
                                  "overlays": [{
                                    "thumbnailOverlayBadgeViewModel": {
                                      "thumbnailBadges": [{
                                        "thumbnailBadgeViewModel": { "text": "8:15" }
                                      }]
                                    }
                                  }]
                                }
                              },
                              "metadata": {
                                "lockupMetadataViewModel": {
                                  "title": { "content": "Modern Lockup Video" },
                                  "metadata": {
                                    "contentMetadataViewModel": {
                                      "metadataRows": [
                                        { "metadataParts": [{ "text": { "content": "Swift Explorers" } }] },
                                        { "metadataParts": [
                                          { "text": { "content": "45K views" } },
                                          { "text": { "content": "2 weeks ago" } }
                                        ]}
                                      ]
                                    }
                                  }
                                }
                              }
                            }
                          },
                          {
                            "reelItemRenderer": {
                              "videoId": "9bZkp7q19f0",
                              "headline": { "simpleText": "Quick Reel Short" },
                              "viewCountText": { "simpleText": "890K views" },
                              "thumbnail": {
                                "thumbnails": [{ "url": "https://i.ytimg.com/vi/9bZkp7q19f0/hqdefault.jpg", "width": 480, "height": 360 }]
                              }
                            }
                          },
                          {
                            "shortsLockupViewModel": {
                              "entityId": "shorts-shelf-item-kJQP7kiw5Fk",
                              "onTap": {
                                "innertubeCommand": {
                                  "reelWatchEndpoint": { "videoId": "kJQP7kiw5Fk" }
                                }
                              },
                              "overlayMetadata": {
                                "primaryText": { "content": "Lockup Short Clip" },
                                "secondaryText": { "content": "2.4M views" }
                              },
                              "thumbnail": {
                                "sources": [{ "url": "https://i.ytimg.com/vi/kJQP7kiw5Fk/oar2.jpg", "width": 405, "height": 720 }]
                              }
                            }
                          }
                        ]
                      }
                    },
                    {
                      "continuationItemRenderer": {
                        "continuationEndpoint": {
                          "continuationCommand": { "token": "SEARCH_CONT_TOKEN_1" }
                        }
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let parsed = try MacLCInnerTube.parsePage(from: Data(json.utf8), title: "blender", limit: 30, now: now)

        #expect(parsed.continuationToken == "SEARCH_CONT_TOKEN_1")
        #expect(parsed.page.mayHaveMore)
        #expect(parsed.page.results.count == 6)

        // 1. videoRenderer
        guard case .video(let v1) = parsed.page.results[0] else {
            Issue.record("Expected videoRenderer as first result"); return
        }
        #expect(v1.id == "aqz-KE-bpKQ")
        #expect(v1.title == "Big Buck Bunny 4K")
        #expect(v1.channelName == "Blender Studio")
        #expect(v1.channelID == "UCSMOQeBJ2RAnuFungnQOxLg")
        #expect(v1.channelURL?.absoluteString == "https://www.youtube.com/@BlenderStudio")
        #expect(v1.isChannelVerified)
        #expect(v1.thumbnailURL?.absoluteString == "https://i.ytimg.com/vi/aqz-KE-bpKQ/hq720.jpg")
        #expect(v1.duration == 754)
        #expect(v1.viewCount == 1_200_000)
        #expect(v1.published == now.addingTimeInterval(-3 * 86_400))
        #expect(!v1.isShort)

        // 2. channelRenderer
        guard case .channel(let ch) = parsed.page.results[1] else {
            Issue.record("Expected channelRenderer as second result"); return
        }
        #expect(ch.id == "UCSMOQeBJ2RAnuFungnQOxLg")
        #expect(ch.name == "Blender Studio")
        #expect(ch.handle == "@BlenderStudio")
        #expect(ch.subscriberCount == 577_000)
        #expect(ch.isVerified)
        #expect(ch.avatarURL?.absoluteString == "https://yt3.googleusercontent.com/avatar=s176")

        // 3. playlistRenderer
        guard case .playlist(let pl) = parsed.page.results[2] else {
            Issue.record("Expected playlistRenderer as third result"); return
        }
        #expect(pl.id == "PL6B3937A5D230E335")
        #expect(pl.title == "Blender Open Movies")
        #expect(pl.channelName == "Blender Studio")
        #expect(pl.videoCount == 12)

        // 4. lockupViewModel
        guard case .video(let lockup) = parsed.page.results[3] else {
            Issue.record("Expected lockupViewModel video as fourth result"); return
        }
        #expect(lockup.id == "M7lc1UVf-VE")
        #expect(lockup.title == "Modern Lockup Video")
        #expect(lockup.channelName == "Swift Explorers")
        #expect(lockup.duration == 495)
        #expect(lockup.viewCount == 45_000)
        #expect(lockup.published == now.addingTimeInterval(-14 * 86_400))

        // 5. reelItemRenderer as short
        guard case .video(let reel) = parsed.page.results[4] else {
            Issue.record("Expected reelItemRenderer as fifth result"); return
        }
        #expect(reel.id == "9bZkp7q19f0")
        #expect(reel.title == "Quick Reel Short")
        #expect(reel.viewCount == 890_000)
        #expect(reel.isShort)

        // 6. shortsLockupViewModel as short
        guard case .video(let shortLockup) = parsed.page.results[5] else {
            Issue.record("Expected shortsLockupViewModel as sixth result"); return
        }
        #expect(shortLockup.id == "kJQP7kiw5Fk")
        #expect(shortLockup.title == "Lockup Short Clip")
        #expect(shortLockup.viewCount == 2_400_000)
        #expect(shortLockup.isShort)
    }

    // MARK: - Browse feed parsing (richGridRenderer -> richItemRenderer -> videoRenderer)

    @Test func parsesBrowseRichGridFeedAndChannelHeader() throws {
        let json = """
        {
          "header": {
            "c4TabbedHeaderRenderer": {
              "channelId": "UCSMOQeBJ2RAnuFungnQOxLg",
              "title": "Blender Studio",
              "subscriberCountText": { "simpleText": "580K subscribers" },
              "badges": [{ "metadataBadgeRenderer": { "style": "BADGE_STYLE_TYPE_VERIFIED" } }],
              "avatar": {
                "thumbnails": [{ "url": "https://yt3.googleusercontent.com/ch=s176", "width": 176, "height": 176 }]
              }
            }
          },
          "contents": {
            "twoColumnBrowseResultsRenderer": {
              "tabs": [
                {
                  "tabRenderer": {
                    "selected": false,
                    "title": "Home"
                  }
                },
                {
                  "tabRenderer": {
                    "selected": true,
                    "title": "Videos",
                    "content": {
                      "richGridRenderer": {
                        "contents": [
                          {
                            "richItemRenderer": {
                              "content": {
                                "videoRenderer": {
                                  "videoId": "YE7VzlLtp-4",
                                  "title": { "runs": [{ "text": "Sintel" }] },
                                  "lengthText": { "simpleText": "14:48" },
                                  "viewCountText": { "simpleText": "9.2M views" },
                                  "publishedTimeText": { "simpleText": "1 year ago" }
                                }
                              }
                            }
                          },
                          {
                            "continuationItemRenderer": {
                              "continuationEndpoint": {
                                "continuationCommand": { "token": "GRID_NEXT_1" }
                              }
                            }
                          }
                        ]
                      }
                    }
                  }
                }
              ]
            }
          }
        }
        """

        let parsed = try MacLCInnerTube.parsePage(from: Data(json.utf8), limit: 30)
        #expect(parsed.page.channel?.id == "UCSMOQeBJ2RAnuFungnQOxLg")
        #expect(parsed.page.channel?.name == "Blender Studio")
        #expect(parsed.page.channel?.subscriberCount == 580_000)
        #expect(parsed.page.title == "Blender Studio")
        #expect(parsed.continuationToken == "GRID_NEXT_1")
        #expect(parsed.page.videos.count == 1)
        let video = try #require(parsed.page.videos.first)
        #expect(video.id == "YE7VzlLtp-4")
        #expect(video.channelName == "Blender Studio")
        #expect(video.channelID == "UCSMOQeBJ2RAnuFungnQOxLg")
        #expect(video.isChannelVerified)
        #expect(video.duration == 888)
        #expect(video.viewCount == 9_200_000)
    }

    // MARK: - Playlist parsing

    @Test func parsesPlaylistVideosAndHeader() throws {
        let json = """
        {
          "header": {
            "playlistHeaderRenderer": {
              "playlistId": "PL6B3937A5D230E335",
              "title": { "simpleText": "Open Movies" },
              "ownerText": { "runs": [{ "text": "Blender Studio" }] },
              "numVideosText": { "runs": [{ "text": "2 videos" }] }
            }
          },
          "contents": {
            "twoColumnBrowseResultsRenderer": {
              "tabs": [{
                "tabRenderer": {
                  "selected": true,
                  "content": {
                    "sectionListRenderer": {
                      "contents": [{
                        "itemSectionRenderer": {
                          "contents": [{
                            "playlistVideoListRenderer": {
                              "contents": [
                                {
                                  "playlistVideoRenderer": {
                                    "videoId": "aqz-KE-bpKQ",
                                    "title": { "runs": [{ "text": "Big Buck Bunny" }] },
                                    "shortBylineText": { "runs": [{ "text": "Blender Studio" }] },
                                    "lengthSeconds": "635"
                                  }
                                },
                                {
                                  "playlistVideoRenderer": {
                                    "videoId": "YE7VzlLtp-4",
                                    "title": { "runs": [{ "text": "Sintel" }] },
                                    "shortBylineText": { "runs": [{ "text": "Blender Studio" }] },
                                    "lengthText": { "simpleText": "14:48" }
                                  }
                                }
                              ]
                            }
                          }]
                        }
                      }]
                    }
                  }
                }
              }]
            }
          }
        }
        """

        let parsed = try MacLCInnerTube.parsePage(from: Data(json.utf8), limit: 100)
        #expect(parsed.page.playlist?.id == "PL6B3937A5D230E335")
        #expect(parsed.page.playlist?.title == "Open Movies")
        #expect(parsed.page.playlist?.videoCount == 2)
        #expect(!parsed.page.mayHaveMore)
        #expect(parsed.page.videos.map(\.id) == ["aqz-KE-bpKQ", "YE7VzlLtp-4"])
        #expect(parsed.page.videos[0].duration == 635)
        #expect(parsed.page.videos[1].duration == 888)
    }

    // MARK: - Continuation handling

    @Test func parsesContinuationResponseAndPaginatesUpToLimit() async throws {
        let firstPageJSON = """
        {
          "contents": {
            "twoColumnSearchResultsRenderer": {
              "primaryContents": {
                "sectionListRenderer": {
                  "contents": [
                    {
                      "itemSectionRenderer": {
                        "contents": [
                          {
                            "videoRenderer": {
                              "videoId": "aqz-KE-bpKQ",
                              "title": { "simpleText": "First Video" }
                            }
                          }
                        ]
                      }
                    },
                    {
                      "continuationItemRenderer": {
                        "continuationEndpoint": {
                          "continuationCommand": { "token": "PAGE_2_TOKEN" }
                        }
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let continuationJSON = """
        {
          "onResponseReceivedCommands": [
            {
              "appendContinuationItemsAction": {
                "continuationItems": [
                  {
                    "itemSectionRenderer": {
                      "contents": [
                        {
                          "videoRenderer": {
                            "videoId": "YE7VzlLtp-4",
                            "title": { "simpleText": "Second Video" }
                          }
                        },
                        {
                          "videoRenderer": {
                            "videoId": "M7lc1UVf-VE",
                            "title": { "simpleText": "Third Video" }
                          }
                        }
                      ]
                    }
                  }
                ]
              }
            }
          ]
        }
        """

        // Direct continuation parsing
        let contParsed = try MacLCInnerTube.parsePage(from: Data(continuationJSON.utf8), limit: 10)
        #expect(contParsed.page.videos.map(\.id) == ["YE7VzlLtp-4", "M7lc1UVf-VE"])
        #expect(contParsed.continuationToken == nil)

        // End-to-end backend pagination with mock URLSession
        let session = MockURLProtocol.makeSession { request, bodyData in
            let body = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            if body["continuation"] as? String == "PAGE_2_TOKEN" {
                return (200, Data(continuationJSON.utf8))
            }
            return (200, Data(firstPageJSON.utf8))
        }

        let backend = MacLCPortableYouTubeBackend(session: session, cookieProvider: { [] })
        let page = try await backend.search("blender", filter: .videos, limit: 2)
        #expect(page.videos.map(\.id) == ["aqz-KE-bpKQ", "YE7VzlLtp-4"])
        #expect(page.mayHaveMore)
    }

    // MARK: - String parsing ("1.2M views", "3 days ago", "12:34")

    @Test func parsesViewCountsRelativeDatesAndDurations() {
        #expect(MacLCInnerTube.parseViewCount("1.2M views") == 1_200_000)
        #expect(MacLCInnerTube.parseViewCount("999 views") == 999)
        #expect(MacLCInnerTube.parseViewCount("1 view") == 1)
        #expect(MacLCInnerTube.parseViewCount("No views") == 0)
        #expect(MacLCInnerTube.parseViewCount("12K watching") == 12_000)
        #expect(MacLCInnerTube.parseViewCount("3.4B views") == 3_400_000_000)
        #expect(MacLCInnerTube.parseViewCount("1,234 views") == 1_234)
        #expect(MacLCInnerTube.parseViewCount("1,812,345,678 views") == 1_812_345_678)
        #expect(MacLCInnerTube.parseViewCount(nil) == -1)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(MacLCInnerTube.parseRelativeDate("3 days ago", now: now) == now.addingTimeInterval(-3 * 86_400))
        #expect(MacLCInnerTube.parseRelativeDate("Streamed 2 hours ago", now: now) == now.addingTimeInterval(-2 * 3_600))
        #expect(MacLCInnerTube.parseRelativeDate("2 weeks ago", now: now) == now.addingTimeInterval(-14 * 86_400))
        #expect(MacLCInnerTube.parseRelativeDate("1 year ago", now: now) == now.addingTimeInterval(-365 * 86_400))
        #expect(MacLCInnerTube.parseRelativeDate("just now", now: now) == now)

        #expect(MacLCInnerTube.parseDuration("12:34") == 754)
        #expect(MacLCInnerTube.parseDuration("1:02:03") == 3_723)
        #expect(MacLCInnerTube.parseDuration("0:42") == 42)
        #expect(MacLCInnerTube.parseDuration("LIVE") == 0)
    }

    // MARK: - SAPISIDHASH computation

    @Test func computesSAPISIDHashAndAuthHeaders() throws {
        let timestamp = 1_760_000_000
        let sapisid = "AbCdEf123456/secret"
        let expectedDigest = Insecure.SHA1.hash(data: Data("\(timestamp) \(sapisid) https://www.youtube.com".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let expectedHeader = "SAPISIDHASH \(timestamp)_\(expectedDigest)"

        let computed = MacLCInnerTube.sapisidHash(sapisid: sapisid, timestamp: timestamp)
        #expect(computed == expectedHeader)

        let cookies = [
            MacLCYouTubeCookie(name: "SAPISID", value: sapisid, domain: ".youtube.com"),
            MacLCYouTubeCookie(name: "SID", value: "sid-token", domain: ".youtube.com"),
            MacLCYouTubeCookie(name: "NID", value: "google-only", domain: ".google.com"),
        ]
        let request = try MacLCInnerTube.buildRequest(
            endpoint: .browse,
            payload: ["browseId": "FEsubscriptions"],
            client: .web,
            cookies: cookies,
            now: Date(timeIntervalSince1970: TimeInterval(timestamp))
        )

        #expect(request.value(forHTTPHeaderField: "Authorization") == expectedHeader)
        #expect(request.value(forHTTPHeaderField: "Origin") == "https://www.youtube.com")
        #expect(request.value(forHTTPHeaderField: "X-Origin") == "https://www.youtube.com")
        #expect(request.value(forHTTPHeaderField: "X-Goog-AuthUser") == "0")
        let cookieHeader = try #require(request.value(forHTTPHeaderField: "Cookie"))
        #expect(cookieHeader.contains("SAPISID=\(sapisid)"))
        #expect(cookieHeader.contains("SID=sid-token"))
        #expect(!cookieHeader.contains("NID=google-only"))
    }

    // MARK: - Details & Player parsing

    @Test func parsesNextDetailsAndChapters() throws {
        let json = """
        {
          "contents": {
            "twoColumnWatchNextResults": {
              "results": {
                "results": {
                  "contents": [
                    {
                      "videoPrimaryInfoRenderer": {
                        "title": { "runs": [{ "text": "Big Buck Bunny" }] },
                        "viewCount": {
                          "videoViewCountRenderer": {
                            "viewCount": { "simpleText": "18,400,000 views" }
                          }
                        },
                        "videoActions": {
                          "menuRenderer": {
                            "topLevelButtons": [
                              {
                                "segmentedLikeDislikeButtonViewModel": {
                                  "likeButtonViewModel": {
                                    "likeButtonViewModel": {
                                      "toggleButtonViewModel": {
                                        "toggleButtonViewModel": {
                                          "defaultButtonViewModel": {
                                            "buttonViewModel": { "title": "412K" }
                                          }
                                        }
                                      }
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      }
                    },
                    {
                      "videoSecondaryInfoRenderer": {
                        "owner": {
                          "videoOwnerRenderer": {
                            "title": { "runs": [{ "text": "Blender Studio" }] },
                            "subscriberCountText": { "simpleText": "580K subscribers" }
                          }
                        },
                        "attributedDescription": {
                          "content": "0:00 Intro\\n3:00 The Chase\\n10:35 Credits"
                        }
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let base = YouTubeVideo(id: "aqz-KE-bpKQ", title: "Big Buck Bunny", duration: 650)
        let detailed = try MacLCInnerTube.parseNextDetails(from: Data(json.utf8), base: base)
        #expect(detailed.likeCount == 412_000)
        #expect(detailed.channelFollowerCount == 580_000)
        #expect(detailed.chapters.count == 3)
        #expect(detailed.chapters[0] == YouTubeChapter(title: "Intro", start: 0, end: 180))
        #expect(detailed.chapters[1] == YouTubeChapter(title: "The Chase", start: 180, end: 635))
        #expect(detailed.chapters[2] == YouTubeChapter(title: "Credits", start: 635, end: 650))
    }

    @Test func parsesPlayerResponseAndErrors() throws {
        let okJSON = """
        {
          "playabilityStatus": { "status": "OK" },
          "streamingData": {
            "hlsManifestUrl": "https://manifest.googlevideo.com/api/manifest/hls_variant/example.m3u8"
          },
          "videoDetails": {
            "title": "Big Buck Bunny",
            "author": "Blender Studio",
            "channelId": "UCSMOQeBJ2RAnuFungnQOxLg",
            "lengthSeconds": "635"
          }
        }
        """

        let stream = try MacLCInnerTube.parsePlayer(from: Data(okJSON.utf8))
        #expect(stream.streamURL?.absoluteString == "https://manifest.googlevideo.com/api/manifest/hls_variant/example.m3u8")
        #expect(stream.duration == 635)
        #expect(stream.dashManifest == nil)

        // No HLS: H.264 and AAC files described as DASH with their byte ranges.
        let adaptiveJSON = """
        {
          "playabilityStatus": { "status": "OK" },
          "streamingData": { "adaptiveFormats": [
            { "itag": 137, "url": "https://v.example/137?a=1&b=2", "mimeType": "video/mp4; codecs=\\"avc1.640028\\"",
              "bitrate": 4342201, "width": 1920, "height": 1080, "approxDurationMs": "157124",
              "initRange": { "start": "0", "end": "741" }, "indexRange": { "start": "742", "end": "1145" } },
            { "itag": 248, "url": "https://v.example/vp9", "mimeType": "video/webm; codecs=\\"vp09.00.40.08\\"",
              "initRange": { "start": "0", "end": "10" }, "indexRange": { "start": "11", "end": "20" } },
            { "itag": 140, "url": "https://a.example/140", "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
              "bitrate": 130640, "audioSampleRate": "44100", "approxDurationMs": "157175",
              "initRange": { "start": "0", "end": "722" }, "indexRange": { "start": "723", "end": "946" } }
          ] }
        }
        """
        let adaptive = try MacLCInnerTube.parsePlayer(from: Data(adaptiveJSON.utf8))
        let manifest = try #require(adaptive.dashManifest)
        #expect(adaptive.streamURL == nil)
        #expect(manifest.contains("mediaPresentationDuration=\"PT157.175S\""))
        #expect(manifest.contains("<BaseURL>https://v.example/137?a=1&amp;b=2</BaseURL>"))
        #expect(manifest.contains("codecs=\"avc1.640028\" bandwidth=\"4342201\" width=\"1920\" height=\"1080\""))
        #expect(manifest.contains("<SegmentBase indexRange=\"723-946\"><Initialization range=\"0-722\"/>"))
        #expect(!manifest.contains("vp9"))

        let loginJSON = """
        {
          "playabilityStatus": {
            "status": "LOGIN_REQUIRED",
            "reason": "Sign in to confirm you're not a bot"
          }
        }
        """
        do {
            _ = try MacLCInnerTube.parsePlayer(from: Data(loginJSON.utf8))
            Issue.record("Expected LOGIN_REQUIRED to throw")
        } catch let error as YouTubeError {
            #expect(error.kind == .signInRequired)
        }
    }

    // MARK: - Signed-out guard & Demo backend

    @Test func signedOutFeedThrowsSignInRequiredAndDemoBackendWorks() async throws {
        let session = MockURLProtocol.makeSession { _, _ in (200, Data("{}".utf8)) }
        let backend = MacLCPortableYouTubeBackend(session: session, cookieProvider: { [] })

        do {
            _ = try await backend.feed(.subscriptions, limit: 10)
            Issue.record("Expected feed(.subscriptions) while signed out to throw")
        } catch let error as YouTubeError {
            #expect(error.kind == .signInRequired)
        }

        let demo = MacLCDemoYouTubeBackend()
        let store = YouTubeStore(backend: demo)
        #expect(!store.isSignedIn)
        #expect(store.categories.first?.title == "All")
        #expect(store.categories.count == 12)

        do {
            _ = try await store.feed(.watchLater)
            Issue.record("Expected demo feed while signed out to throw")
        } catch let error as YouTubeError {
            #expect(error.kind == .signInRequired)
        }

        store.signIn()
        #expect(store.isSignedIn)
        let watchLater = try await store.feed(.watchLater)
        #expect(!watchLater.videos.isEmpty)

        let search = try await store.search("Blender", filter: .channels)
        #expect(search.results.contains { if case .channel(let c) = $0 { c.name == "Blender Studio" } else { false } })

        store.signOut()
        #expect(!store.isSignedIn)
    }
}

// MARK: - Mock URLProtocol for HTTP tests

private nonisolated final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handlerLock = OSAllocatedUnfairLock<(@Sendable (URLRequest, Data) -> (Int, Data))?>(initialState: nil)

    static func makeSession(handler: @escaping @Sendable (URLRequest, Data) -> (Int, Data)) -> URLSession {
        handlerLock.withLock { $0 = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let handler = Self.handlerLock.withLock { $0 }
        let bodyData = request.httpBody ?? Self.readStream(request.httpBodyStream)
        let (status, data) = handler?(request, bodyData) ?? (500, Data())
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://www.youtube.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func readStream(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            result.append(buffer, count: count)
        }
        return result
    }
}
