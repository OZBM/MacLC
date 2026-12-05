// Portable add-ons backend, manifest parsing and demo backend tests.
import Foundation
import Testing
@testable import MacLCUI

@MainActor @Suite struct MacLCAddonsTests {
    private static func makeDefaults() -> (suite: String, defaults: UserDefaults) {
        let suite = "MacLCAddonsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    @Test func transportURLNormalisesAndRejectsInvalidAddresses() {
        #expect(
            MacLCPortableAddonsBackend.transportURL(for: "stremio://torrentio.strem.fun/providers=yts/manifest.json")
                == "https://torrentio.strem.fun/providers=yts/manifest.json"
        )
        #expect(
            MacLCPortableAddonsBackend.transportURL(for: "https://x.com/configure")
                == "https://x.com/manifest.json"
        )
        #expect(
            MacLCPortableAddonsBackend.transportURL(for: "https://x.com/configure/")
                == "https://x.com/manifest.json"
        )
        #expect(
            MacLCPortableAddonsBackend.transportURL(for: "https://x.com/")
                == "https://x.com/manifest.json"
        )
        #expect(
            MacLCPortableAddonsBackend.transportURL(for: "  https://x.com/manifest.json ")
                == "https://x.com/manifest.json"
        )
        #expect(MacLCPortableAddonsBackend.transportURL(for: "ftp://x") == nil)
        #expect(MacLCPortableAddonsBackend.transportURL(for: "not a url") == nil)
        #expect(MacLCPortableAddonsBackend.transportURL(for: "https://") == nil)
        #expect(MacLCPortableAddonsBackend.transportURL(for: "   ") == nil)
    }

    @Test func addonParsesTorrentioManifestAndRejectsInvalidJSON() throws {
        let torrentioData = Data(MacLCPortableAddonsBackend.torrentioManifestJSON.utf8)
        let torrentio = try MacLCPortableAddonsBackend.addon(
            transportURL: MacLCPortableAddonsBackend.torrentioTransportURL,
            manifest: torrentioData
        )
        #expect(torrentio.id == MacLCPortableAddonsBackend.torrentioID)
        #expect(torrentio.name == "Torrentio")
        #expect(torrentio.providesStreams)
        #expect(torrentio.configureURL?.absoluteString == "https://torrentio.strem.fun/configure")
        #expect(!torrentio.requiresConfiguration)
        #expect(torrentio.isRemovable)
        #expect(torrentio.logoURL?.absoluteString == "https://torrentio.strem.fun/images/logo_v1.png")
        #expect(torrentio.backgroundURL?.absoluteString == "https://torrentio.strem.fun/images/background_v1.jpg")

        let missingResources = Data(#"{"id":"test","name":"Test","version":"1.0.0"}"#.utf8)
        #expect(throws: AddonError.self) {
            try MacLCPortableAddonsBackend.addon(
                transportURL: "https://example.com/manifest.json",
                manifest: missingResources
            )
        }

        let notJSON = Data("not json".utf8)
        do {
            _ = try MacLCPortableAddonsBackend.addon(
                transportURL: "https://example.com/manifest.json",
                manifest: notJSON
            )
            Issue.record("Expected non-JSON to throw")
        } catch let error as AddonError {
            #expect(error.title == "Not a valid response")
        }
    }

    @Test func defaultsInstallCinemetaTorrentioAndOpenSubtitles() {
        let (suite, defaults) = Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MacLCPortableAddonsBackend(defaults: defaults)
        let store = AddonsStore(backend: backend)

        #expect(store.installed.map(\.id) == [
            MacLCPortableAddonsBackend.cinemetaID,
            MacLCPortableAddonsBackend.torrentioID,
            MacLCPortableAddonsBackend.openSubtitlesID,
        ])
        #expect(!store.installed[0].isRemovable)
        #expect(store.installed[1].isRemovable)
        #expect(store.installed[2].providesSubtitles)
    }

    @Test func openSubtitlesIsAddedOnceAndRemovalSticks() {
        let (suite, defaults) = Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([[
            "transportUrl": MacLCPortableAddonsBackend.cinemetaTransportURL,
            "manifest": Data(MacLCPortableAddonsBackend.cinemetaManifestJSON.utf8),
        ]], forKey: MacLCPortableAddonsBackend.defaultsKey)
        defaults.set(true, forKey: MacLCPortableAddonsBackend.torrentioDefaultedKey)

        let store = AddonsStore(backend: MacLCPortableAddonsBackend(defaults: defaults))
        #expect(store.installed.map(\.id) == [MacLCPortableAddonsBackend.cinemetaID, MacLCPortableAddonsBackend.openSubtitlesID])
        store.remove(store.installed[1])
        let reloaded = AddonsStore(backend: MacLCPortableAddonsBackend(defaults: defaults))
        #expect(reloaded.installed.map(\.id) == [MacLCPortableAddonsBackend.cinemetaID])
    }

    @Test func removingTorrentioPersistsAndSurvivesReload() {
        let (suite, defaults) = Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MacLCPortableAddonsBackend(defaults: defaults)
        let store = AddonsStore(backend: backend)
        let torrentio = store.installed[1]

        store.remove(torrentio)
        #expect(store.installed.map(\.id) == [MacLCPortableAddonsBackend.cinemetaID, MacLCPortableAddonsBackend.openSubtitlesID])

        let reloadedBackend = MacLCPortableAddonsBackend(defaults: defaults)
        let reloadedStore = AddonsStore(backend: reloadedBackend)
        #expect(reloadedStore.installed.map(\.id) == [MacLCPortableAddonsBackend.cinemetaID, MacLCPortableAddonsBackend.openSubtitlesID])
    }

    @Test func cinemetaCannotBeRemoved() {
        let (suite, defaults) = Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MacLCPortableAddonsBackend(defaults: defaults)
        let store = AddonsStore(backend: backend)
        let cinemeta = store.installed[0]

        store.remove(cinemeta)
        #expect(store.installed.map(\.id) == [
            MacLCPortableAddonsBackend.cinemetaID,
            MacLCPortableAddonsBackend.torrentioID,
            MacLCPortableAddonsBackend.openSubtitlesID,
        ])
    }

    @Test func migrationAppendsTorrentioOnceToExistingCinemetaList() {
        let (suite, defaults) = Self.makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let storedCinemeta: [[String: Any]] = [[
            "transportUrl": MacLCPortableAddonsBackend.cinemetaTransportURL,
            "manifest": Data(MacLCPortableAddonsBackend.cinemetaManifestJSON.utf8),
        ]]
        defaults.set(storedCinemeta, forKey: MacLCPortableAddonsBackend.defaultsKey)

        let backend = MacLCPortableAddonsBackend(defaults: defaults)
        let store = AddonsStore(backend: backend)
        #expect(store.installed.map(\.id) == [
            MacLCPortableAddonsBackend.cinemetaID,
            MacLCPortableAddonsBackend.torrentioID,
            MacLCPortableAddonsBackend.openSubtitlesID,
        ])
        #expect(defaults.bool(forKey: MacLCPortableAddonsBackend.torrentioDefaultedKey))

        // Removing Torrentio afterwards keeps it removed on subsequent loads.
        store.remove(store.installed[1])
        let reloadedStore = AddonsStore(backend: MacLCPortableAddonsBackend(defaults: defaults))
        #expect(reloadedStore.installed.map(\.id) == [MacLCPortableAddonsBackend.cinemetaID, MacLCPortableAddonsBackend.openSubtitlesID])
    }

    @Test func demoBackendProvidesExpectedSamplesAndOperations() async throws {
        let demo = MacLCDemoAddonsBackend()
        let store = AddonsStore(backend: demo)
        #expect(store.installed.map(\.id) == ["com.linvo.cinemeta", "com.stremio.torrentio.addon"])

        let fetched = try await store.fetchAddon(at: "https://example.com/manifest.json")
        #expect(fetched.name == "Public Domain Movies")
        #expect(fetched.transportURL == "https://caching.stremio.net/publicdomainmovies.now.sh/manifest.json")
        #expect(fetched.resources == ["catalog", "meta", "stream"])
        #expect(fetched.types == ["movie"])

        store.install(fetched)
        #expect(store.isInstalled(fetched))

        store.remove(store.installed[0]) // Cinemeta stays
        #expect(store.installed.contains { $0.id == "com.linvo.cinemeta" })

        store.remove(fetched)
        #expect(!store.isInstalled(fetched))

        await store.loadCatalogs()
        #expect(store.catalogs.count == 2)
        #expect(store.catalogs[0].addons.count >= 4)
        #expect(store.catalogs[1].addons.count >= 4)
    }
}
