// Portable Watch backend, library persistence, Edit rotation and demo backend tests.
import Foundation
import Testing
@testable import MacLCUI

@MainActor @Suite struct MacLCWatchTests {
    @Test func catalogHeadingsRespectProviderNames() {
        var catalog = WatchCatalog(id: "a", catalogID: "top", type: "movie",
                                   name: "Popular Movies", addonName: "Example")
        #expect(catalog.shelfHeading == "Popular Movies")
        #expect(catalog.heroEyebrow == "POPULAR MOVIES")
        catalog.name = "Movie Picks"
        #expect(catalog.shelfHeading == "Movie Picks")
        catalog.name = "Popular"
        #expect(catalog.shelfHeading == "Popular Movies")
        #expect(catalog.heroEyebrow == "POPULAR MOVIE")
        #expect(catalog.topHeading == "Top 10 Movies")
        catalog.type = "series"
        catalog.name = "Popular TV Shows"
        #expect(catalog.shelfHeading == "Popular TV Shows")
        #expect(catalog.heroEyebrow == "POPULAR TV SHOWS")
        #expect(maclcWatchGenreHeading("Drama", type: catalog.type) == "Drama TV Shows")
    }

    @Test func catalogFailureDoesNotRepeatTheHeading() {
        let model = MacLCWatchBrowseModel(section: .watchHome, mediaType: nil)
        #expect(model.failureMessage == "Check your internet connection and try again.")
        model.lastError = NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Offline"])
        #expect(model.failureMessage == "Offline")
        model.lastError = WatchError(title: "Source unavailable", detail: "Try later.")
        #expect(model.failureMessage == "Source unavailable. Try later.")
    }

    private static func makeTempLibraryURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacLCWatchTests-\(UUID().uuidString)", isDirectory: true)
        return dir.appendingPathComponent("library.json")
    }

    @Test func catalogURLBuildingWithGenreAndSkip() {
        let topURL = MacLCPortableWatchBackend.catalogURL(
            baseURL: "https://v3-cinemeta.strem.io",
            type: "movie",
            catalogID: "top",
            genres: ["Action", "Sci-Fi"],
            requiresGenre: false,
            supportsSkip: true,
            genre: "Sci-Fi",
            skip: 100
        )
        #expect(topURL?.absoluteString == "https://v3-cinemeta.strem.io/catalog/movie/top/genre=Sci-Fi&skip=100.json")

        let encodedGenreURL = MacLCPortableWatchBackend.catalogURL(
            baseURL: "https://v3-cinemeta.strem.io",
            type: "series",
            catalogID: "top",
            genres: ["Reality-TV", "Talk Show"],
            requiresGenre: true,
            supportsSkip: false,
            genre: nil,
            skip: 50
        )
        #expect(encodedGenreURL?.absoluteString == "https://v3-cinemeta.strem.io/catalog/series/top/genre=Reality-TV.json")

        let spaceGenreURL = MacLCPortableWatchBackend.catalogURL(
            baseURL: "https://v3-cinemeta.strem.io",
            type: "series",
            catalogID: "top",
            genres: ["Talk Show"],
            requiresGenre: false,
            supportsSkip: true,
            genre: "Talk Show",
            skip: 0
        )
        #expect(spaceGenreURL?.absoluteString == "https://v3-cinemeta.strem.io/catalog/series/top/genre=Talk%20Show.json")

        let streamURL = MacLCPortableWatchBackend.resourceURL(
            baseURL: "https://torrentio.strem.fun",
            resource: "stream",
            type: "series",
            identifier: "tt0043194:1:1",
            extra: nil
        )
        #expect(streamURL?.absoluteString == "https://torrentio.strem.fun/stream/series/tt0043194:1:1.json")
    }

    @Test func metaParsingSeriesWithVideosIntoSeasons() throws {
        let json = """
        {
          "meta": {
            "id": "tt0043194",
            "type": "series",
            "name": "Dragnet",
            "releaseInfo": "1951–1959",
            "description": "Classic police procedural.",
            "genres": ["Crime", "Drama"],
            "cast": ["Jack Webb", "Ben Alexander"],
            "director": ["Jack Webb"],
            "trailerStreams": [{"ytId": "abc123xyz99"}],
            "videos": [
              {"id": "tt0043194:2:1", "season": 2, "episode": 1, "name": "The Big Sorrow", "released": "1952-09-01T00:00:00.000Z"},
              {"id": "tt0043194:0:1", "season": 0, "episode": 1, "name": "Special", "released": "1951-01-01T00:00:00.000Z"},
              {"id": "tt0043194:1:2", "season": 1, "episode": 2, "name": "The Big Actor", "released": "1951-12-20T00:00:00.000Z"},
              {"id": "tt0043194:1:1", "season": 1, "episode": 1, "name": "The Human Bomb", "released": "1951-12-16T00:00:00.000Z"}
            ]
          }
        }
        """
        let baseTitle = WatchTitle(id: "tt0043194", type: "series", name: "Dragnet")
        let meta = try MacLCPortableWatchBackend.meta(fromData: Data(json.utf8), title: baseTitle)

        #expect(meta.title.summary == "Classic police procedural.")
        #expect(meta.title.genres == ["Crime", "Drama"])
        #expect(meta.cast == ["Jack Webb", "Ben Alexander"])
        #expect(meta.directors == ["Jack Webb"])
        #expect(meta.trailerYouTubeID == "abc123xyz99")
        #expect(meta.seasons == [1, 2, 0])
        #expect(meta.episodes.map(\.id) == ["tt0043194:0:1", "tt0043194:1:1", "tt0043194:1:2", "tt0043194:2:1"])
    }

    @Test func streamParsingTorrentWithFileIdxAndURLStream() throws {
        let json = """
        {
          "streams": [
            {
              "name": "Torrentio\\n1080p",
              "title": "His Girl Friday 1940 1080p BluRay\\n👤 63 💾 1.44 GB ⚙️ YTS",
              "infoHash": "5d1cd67d7de2c2da4850203aa9e0bbcf8388e2d6",
              "fileIdx": 0,
              "behaviorHints": {
                "filename": "His.Girl.Friday.1940.1080p.BluRay.x264-[YTS.AM].mp4"
              }
            },
            {
              "name": "Direct",
              "title": "Direct 1080p MP4\\n1.2 GB",
              "url": "https://example.com/his-girl-friday.mp4"
            },
            {
              "name": "YouTube",
              "title": "Trailer",
              "ytId": "dQw4w9WgXcQ"
            }
          ]
        }
        """
        let streams = try MacLCPortableWatchBackend.streams(
            fromData: Data(json.utf8),
            addonName: "Torrentio",
            canPlayTorrents: false
        )
        #expect(streams.count == 3)

        let torrent = streams[0]
        #expect(torrent.isTorrent)
        #expect(!torrent.isPlayable)
        #expect(torrent.headline == "His Girl Friday 1940 1080p BluRay")
        #expect(torrent.details == "👤 63 💾 1.44 GB ⚙️ YTS")
        let expectedMagnet = "magnet:?xt=urn:btih:5d1cd67d7de2c2da4850203aa9e0bbcf8388e2d6"
            + "&dn=His%20Girl%20Friday%201940%201080p%20BluRay"
            + "&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce"
            + "&tr=udp%3A%2F%2Fopen.stealth.si%3A80%2Fannounce"
            + "&tr=udp%3A%2F%2Ftracker.torrent.eu.org%3A451%2Fannounce"
            + "&tr=udp%3A%2F%2Fexodus.desync.com%3A6969%2Fannounce"
            + "&tr=udp%3A%2F%2Fopen.demonii.com%3A1337%2Fannounce"
            + "#!/His.Girl.Friday.1940.1080p.BluRay.x264-%5BYTS.AM%5D.mp4"
        #expect(torrent.mrl == expectedMagnet)

        let playableTorrents = try MacLCPortableWatchBackend.streams(
            fromData: Data(json.utf8),
            addonName: "Torrentio",
            canPlayTorrents: true
        )
        #expect(playableTorrents[0].isPlayable)

        let direct = streams[1]
        #expect(!direct.isTorrent)
        #expect(direct.isPlayable)
        #expect(direct.mrl == "https://example.com/his-girl-friday.mp4")

        let yt = streams[2]
        #expect(!yt.isTorrent)
        #expect(!yt.isPlayable)
    }

    @Test func libraryRecordsPositionAndMarksWatchedAtThreshold() {
        let url = Self.makeTempLibraryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        var timestamp: TimeInterval = 1_760_000_000
        let library = MacLCWatchLibraryFile(fileURL: url) {
            timestamp += 10
            return Date(timeIntervalSince1970: timestamp)
        }
        let movie = WatchTitle(id: "tt0032599", type: "movie", name: "His Girl Friday", releaseInfo: "1940")

        // Mis-click below 15 s is ignored.
        library.recordPosition(10, duration: 1_000, for: movie, streamMRL: "https://example.com/m.mp4")
        #expect(library.entry(for: movie.id) == nil)

        // Position >= 15 s is recorded and resumable.
        library.recordPosition(400, duration: 1_000, for: movie, streamMRL: "https://example.com/m.mp4", streamLabel: "1080p · Archive")
        let inProgress = library.entry(for: movie.id)
        #expect(inProgress != nil)
        #expect(inProgress?.isWatched == false)
        #expect(inProgress?.resume?.kind == .resume)
        #expect(library.continueWatchingEntries.map(\.id) == [movie.id])

        // Reaching >= 92% marks watched and removes from Continue Watching.
        library.recordPosition(920, duration: 1_000, for: movie, streamMRL: "https://example.com/m.mp4")
        let watched = library.entry(for: movie.id)
        #expect(watched?.isWatched == true)
        #expect(watched?.resume == nil)
        #expect(library.continueWatchingEntries.isEmpty)

        // Restarting below 15 s clears watched.
        library.recordPosition(5, duration: 1_000, for: movie, streamMRL: "https://example.com/m.mp4")
        #expect(library.entry(for: movie.id)?.isWatched == false)
    }

    @Test func libraryNextUpAfterEpisodeWatched() {
        let url = Self.makeTempLibraryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let library = MacLCWatchLibraryFile(fileURL: url)
        let show = WatchTitle(id: "tt1", type: "series", name: "The Show", releaseInfo: "2024")
        let past = Date(timeIntervalSince1970: 1_700_000_000)
        let future = Date.now.addingTimeInterval(365 * 86_400)
        let episodes = [
            WatchEpisode(id: "tt1:1:1", season: 1, episode: 1, name: "Pilot", released: past),
            WatchEpisode(id: "tt1:1:2", season: 1, episode: 2, name: "Second", released: past),
            WatchEpisode(id: "tt1:2:1", season: 2, episode: 1, name: "Unaired", released: future),
        ]
        library.updateEpisodes(episodes, for: show)
        library.recordPosition(950, duration: 1_000, for: show, episode: episodes[0], streamMRL: "https://example.com/ep1.mp4")

        let afterFirst = library.entry(for: show.id)
        #expect(afterFirst?.isWatched == false)
        #expect(afterFirst?.watchedEpisodeCount == 1)
        #expect(afterFirst?.resume?.kind == .nextUp)
        #expect(afterFirst?.resume?.videoID == "tt1:1:2")
        #expect(afterFirst?.resume?.detailText == "Next: S1, E2 · Second")

        // Mark second released episode watched: future episode does not block series completion.
        library.markWatched(true, for: show, episodes: [episodes[1]])
        let completed = library.entry(for: show.id)
        #expect(completed?.isWatched == true)
        #expect(completed?.resume == nil)
    }

    @Test func libraryFavoritesRemoveFromHistoryAndPersistence() {
        let url = Self.makeTempLibraryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        var timestamp: TimeInterval = 1_760_000_000
        let library = MacLCWatchLibraryFile(fileURL: url) {
            timestamp += 10
            return Date(timeIntervalSince1970: timestamp)
        }
        let movieA = WatchTitle(id: "tt0032599", type: "movie", name: "His Girl Friday", releaseInfo: "1940")
        let movieB = WatchTitle(id: "tt0056923", type: "movie", name: "Charade", releaseInfo: "1963")

        library.setFavorite(true, for: movieA)
        library.setFavorite(true, for: movieB)
        #expect(library.favoriteEntries.map(\.id) == [movieB.id, movieA.id])

        library.recordPosition(300, duration: 1_200, for: movieA, streamMRL: "https://example.com/a.mp4", streamLabel: "1080p")
        library.recordPosition(400, duration: 1_200, for: movieB, streamMRL: "https://example.com/b.mp4", streamLabel: "720p")
        #expect(library.historyEntries.map(\.id) == [movieB.id, movieA.id])

        library.removeFromHistory(movieA.id)
        #expect(library.historyEntries.map(\.id) == [movieB.id])
        #expect(library.isFavorite(movieA.id))

        library.flush()

        let reloaded = MacLCWatchLibraryFile(fileURL: url)
        #expect(reloaded.isFavorite(movieA.id))
        #expect(reloaded.isFavorite(movieB.id))
        #expect(reloaded.historyEntries.map(\.id) == [movieB.id])
        #expect(reloaded.progress(for: movieB.id)?.position == 400)
        #expect(reloaded.streamInfo(forTitle: movieB.id, videoID: movieB.id)?.mrl == "https://example.com/b.mp4")
    }

    @Test func theEditRotatesEveryWeekAndComputesNextDate() {
        let calendar = Calendar(identifier: .gregorian)
        let firstDate = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12))!
        let weekLater = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 12))!

        let firstEdit = MacLCWatchDiscoveryData.edit(for: nil, date: firstDate)
        let secondEdit = MacLCWatchDiscoveryData.edit(for: nil, date: weekLater)

        #expect(firstEdit.count == 6)
        #expect(secondEdit.count == 6)
        #expect(Set(firstEdit.map(\.id)).isDisjoint(with: Set(secondEdit.map(\.id))))

        let nextDate = MacLCWatchDiscoveryData.nextEditDate(after: firstDate)
        let expectedNext = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 0, minute: 0, second: 0))!
        #expect(nextDate == expectedNext)
    }

    @Test func demoWatchBackendProvidesExpectedSamples() async throws {
        let demo = MacLCDemoWatchBackend()
        let store = WatchStore(backend: demo)

        let movieCatalogs = store.shelfCatalogs(for: "movie")
        let seriesCatalogs = store.shelfCatalogs(for: "series")
        #expect(movieCatalogs.count == 2)
        #expect(seriesCatalogs.count == 2)

        let movies = try await store.titles(in: movieCatalogs[0])
        let series = try await store.titles(in: seriesCatalogs[0])
        #expect(movies.count == 12)
        #expect(series.count == 12)
        #expect(movies.allSatisfy { $0.posterURL?.absoluteString.hasPrefix("https://images.metahub.space/poster/medium/tt") == true })

        let showMeta = try await store.meta(for: series[0])
        #expect(showMeta.seasons == [1, 2])
        #expect(showMeta.episodes.count == 12)

        var groups: [WatchStreamGroup] = []
        for await group in store.streams(for: movies[0], episode: nil) {
            groups.append(group)
        }
        #expect(groups.first?.streams.count == 3)

        #expect(!store.favorites.isEmpty)
        #expect(!store.history.isEmpty)
        #expect(store.edit(for: nil).count == 3)
        #expect(store.activeServices.count == 4)
    }
}
