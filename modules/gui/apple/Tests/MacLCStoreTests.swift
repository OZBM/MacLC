// Store and demo-backend behaviour the shared screens rely on.
import Foundation
import Testing
@testable import MacLCUI

@MainActor @Suite struct MacLCStoreTests {
    @Test func youTubeLinks() {
        let id = { (s: String) in MacLCAppModel.youTubeVideoID(in: URL(string: s)!) }
        #expect(id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42") == "dQw4w9WgXcQ")
        #expect(id("https://youtu.be/dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        #expect(id("https://m.youtube.com/shorts/dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        #expect(id("https://www.youtube.com/@channel") == nil)
        #expect(id("https://example.com/watch?v=dQw4w9WgXcQ") == nil)
        let app = MacLCDemoBackend.makeApp()
        #expect(app.openYouTubeLink(URL(string: "https://youtu.be/dQw4w9WgXcQ")!))
        #expect(app.section == .youtubeHome && app.youtube.pendingVideo?.id == "dQw4w9WgXcQ")
    }

    @Test func playQueueAdvancesAndRepeats() {
        let app = MacLCDemoBackend.makeApp()
        app.play(Array(MacLCDemoBackend.songs.prefix(3)), startAt: 2)
        #expect(app.queue.currentIndex == 2)
        #expect(app.player.current?.id == "song-3")
        app.queue.next()                       // end of queue, repeat off: stays
        #expect(app.queue.currentIndex == 2)
        app.queue.cycleRepeat()                // off -> all
        app.queue.next()
        #expect(app.queue.currentIndex == 0)
    }

    @Test func removeKeepsCurrentItem() {
        let app = MacLCDemoBackend.makeApp()
        app.play(Array(MacLCDemoBackend.songs.prefix(4)), startAt: 2)
        app.queue.remove(at: [0])
        #expect(app.queue.current?.id == "song-3")
        #expect(app.queue.currentIndex == 1)
    }

    @Test func videoPresentsPlayer() {
        let app = MacLCDemoBackend.makeApp()
        app.play(MacLCDemoBackend.videos, startAt: 0)
        #expect(app.isPlayerPresented)
        #expect(app.player.isVideo)
    }

    @Test func sectionsKeepObjectiveCValues() {
        #expect(MacLCSection.browse.rawValue == 16)    // VLCLibraryBrowseSegmentType
        #expect(MacLCSection.watchAddons.rawValue == 29)
    }

    @Test func clockFormat() {
        #expect(Duration.seconds(3_723).clock == "1:02:03")
        #expect(Duration.seconds(65).clock == "1:05")
    }

    @Test func firstSubtitlePositionSurvivesRelaunchAndReadsOlderStyles() throws {
        let suite = "MacLCSubtitlePosition-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // An existing user with a raised primary track and a custom second track.
        let oldStyle = """
        {"textScale":120,"margin":40,"secondaryAlignment":10,"secondaryMargin":60,
         "color":16777215,"outline":2,"backgroundOpacity":0}
        """
        defaults.set(Data(oldStyle.utf8), forKey: "MacLCSubtitleStyle")
        let player = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        var style = player.subtitleStyle
        #expect(style.primaryAlignment == -1)
        #expect(style.primaryMargin == 40)
        style.primaryAtTop = true
        #expect(style.primaryMargin == 0)
        player.setSubtitleStyle(style)
        let atEdge = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        #expect(atEdge.subtitleStyle.primaryAtTop)
        #expect(atEdge.subtitleStyle.primaryMargin == 0)
        style.primaryMargin = 30
        player.setSubtitleStyle(style)

        let reloaded = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        #expect(reloaded.subtitleStyle.primaryAlignment == 4)
        #expect(reloaded.subtitleStyle.primaryMargin == 30)
        #expect(reloaded.subtitleStyle.secondaryAlignment == .bottomRight)
        #expect(reloaded.subtitleStyle.secondaryMargin == 60)
        #expect(reloaded.subtitleStyle.textScale == 120)

        // The native menu also needs to supersede a previously saved top style.
        style.primaryAtTop = false
        #expect(style.primaryMargin == 40)
        style.primaryMargin = 100
        reloaded.rememberSubtitleStyle(style)
        let bottom = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        #expect(bottom.subtitleStyle.primaryAlignment == -1)
        #expect(bottom.subtitleStyle.primaryMargin == 100)
    }

    @Test func subtitleStyleClampsAndPersistsAsJSON() {
        let suite = "MacLCSubtitleStyleTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        var style = SubtitleStyle()
        style.textScale = 999
        style.margin = -20
        style.secondaryAlignment = .bottomRight
        style.secondaryMargin = 750
        style.color = 0x2FFFFFF
        style.outline = 5
        style.backgroundOpacity = 400
        store.setSubtitleStyle(style)

        #expect(store.subtitleStyle.textScale == 500)
        #expect(store.subtitleStyle.margin == 0)
        #expect(store.subtitleStyle.secondaryAlignment == .bottomRight)
        #expect(store.subtitleStyle.secondaryMargin == 500)
        #expect(store.subtitleStyle.color == 0xFFFFFF)
        #expect([0, 2, 4, 6].contains(store.subtitleStyle.outline))
        #expect(store.subtitleStyle.outline == 6)
        #expect(store.subtitleStyle.backgroundOpacity == 255)

        style.textScale = 5
        style.margin = 120
        style.secondaryAlignment = .topLeft
        style.secondaryMargin = 80
        style.color = 0x00FFFF
        style.outline = -3
        style.backgroundOpacity = -10
        store.setSubtitleStyle(style)

        #expect(store.subtitleStyle.textScale == 10)
        #expect(store.subtitleStyle.margin == 120)
        #expect(store.subtitleStyle.secondaryAlignment == .topLeft)
        #expect(store.subtitleStyle.secondaryMargin == 80)
        #expect(store.subtitleStyle.color == 0x00FFFF)
        #expect(store.subtitleStyle.outline == 0)
        #expect(store.subtitleStyle.backgroundOpacity == 0)

        let data = defaults.data(forKey: "MacLCSubtitleStyle")
        #expect(data != nil)

        let reloaded = PlayerStore(backend: MacLCDemoBackend(), defaults: defaults)
        #expect(reloaded.subtitleStyle == store.subtitleStyle)
    }

    @Test func effectsStorePersistsPresetsAndProfiles() {
        let suite = "MacLCEffectsPersistenceTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = EffectsStore(backend: MacLCDemoBackend(), defaults: defaults)
        let customPreset = EqualizerPreset(id: "warm", title: "Warm", preamp: 8.5,
                                           bands: [2, 1.5, 1, 0, 0, -1, -1.5, 0, 1, 2])
        let audioProfile = EffectProfile(id: "night-talk", name: "Night Talk",
                                         options: ["compressor-ratio": .double(4.5), "sound-mode-enabled": .bool(true)],
                                         equalizer: Equalizer())
        let videoProfile = EffectProfile(id: "cinema-grade", name: "Cinema Grade",
                                         options: ["sharpen-sigma": .double(0.2)],
                                         videoAdjust: VideoAdjust())
        store.customEqualizerPresets = [customPreset]
        store.audioProfiles = [audioProfile]
        store.selectedAudioProfileID = audioProfile.id
        store.videoProfiles = [videoProfile]
        store.selectedVideoProfileID = videoProfile.id

        let reloaded = EffectsStore(backend: MacLCDemoBackend(), defaults: defaults)
        #expect(reloaded.customEqualizerPresets == [customPreset])
        #expect(reloaded.audioProfiles == [audioProfile])
        #expect(reloaded.selectedAudioProfileID == audioProfile.id)
        #expect(reloaded.videoProfiles == [videoProfile])
        #expect(reloaded.selectedVideoProfileID == videoProfile.id)
    }

    @Test func browseBookmarksKeepCustomNameAndNetworkURLs() {
        let suite = "MacLCBrowseBookmarkTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MacLCFileLibraryBackend(defaults: defaults, documents: URL(fileURLWithPath: "/tmp"))
        let libraryStore = LibraryStore(backend: backend)
        let browseStore = BrowseStore(backend: backend)

        let smbURL = URL(string: "smb://nas.local/Movies")!
        backend.addBookmark(smbURL, name: "Living Room NAS")
        let match = browseStore.locations.first { $0.kind == .bookmark && $0.url == smbURL }
        #expect(match != nil)
        #expect(match?.name == "Living Room NAS")
        #expect(!libraryStore.folders.contains(smbURL))

        if let match {
            backend.removeBookmark(match)
        }
        #expect(!browseStore.locations.contains { $0.kind == .bookmark && $0.url == smbURL })
    }

    @Test func libraryLocationCachesPathClassification() throws {
        let suite = "MacLCLibraryLocationCacheTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempRoot = FileManager.default.temporaryDirectory.appending(path: "maclc-loc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let location = MacLCLibraryLocation(defaults: defaults)
        try location.choose(tempRoot)

        let movieURL = tempRoot.appending(path: "Movies/Arrival (2016)/Arrival.mkv")
        let episodeURL = tempRoot.appending(path: "TV Shows/Severance/Season 01/S01E01.mkv")
        let otherURL = tempRoot.appending(path: "Downloads/clip.mp4")

        #expect(location.kind(of: movieURL) == .movie)
        #expect(location.kind(of: movieURL) == .movie)
        #expect(location.kind(of: episodeURL) == .episode(show: "Severance"))
        #expect(location.kind(of: otherURL) == nil)
    }
}

@MainActor @Suite struct MacLCSettingsArgumentTests {
    @Test func coreArgumentsFoldModuleListsAndSkipInterfaceKeys() {
        let defaults = UserDefaults(suiteName: "MacLCSettingsArgumentTests")!
        defaults.removePersistentDomain(forName: "MacLCSettingsArgumentTests")
        defer { defaults.removePersistentDomain(forName: "MacLCSettingsArgumentTests") }
        let backend = MacLCDefaultsSettingsBackend(sections: [], defaults: defaults)
        backend.setValue(.bool(true), for: "audio-filter-normvol")
        backend.setValue(.bool(true), for: "audio-filter-headphone")
        backend.setValue(.bool(false), for: "control-growl")
        backend.setValue(.bool(false), for: "sub-autodetect-file")
        backend.setValue(.int(5), for: "volume-step")
        backend.setValue(.bool(true), for: "VLCDisplayTrackNumberPlayQueueKey")
        backend.setValue(.bool(true), for: "macosx-fspanel")
        let args = backend.coreArguments()
        #expect(args == ["--no-sub-autodetect-file", "--volume-step=5", "--audio-filter=headphone:normvol"])
        #expect(backend.value(for: "missing") == nil)
    }

    /// Stored 1.0 and 100 come back as NSNumber, which also casts to Bool:
    /// the catalog's kind must decide, and percent options reach the core scaled.
    @Test func catalogKindsAndCoreScales() {
        let defaults = UserDefaults(suiteName: "MacLCSettingsKindTests")!
        defaults.removePersistentDomain(forName: "MacLCSettingsKindTests")
        defer { defaults.removePersistentDomain(forName: "MacLCSettingsKindTests") }
        let backend = MacLCDefaultsSettingsBackend(sections: MacLCSettingsCatalog.sections, defaults: defaults)
        backend.setValue(.double(1.0), for: "rate")
        backend.setValue(.int(100), for: "auhal-volume")
        backend.setValue(.string("auto"), for: "maclc-hdr-picture")
        #expect(backend.value(for: "rate") == .double(1.0))
        #expect(backend.value(for: "auhal-volume") == .int(100))
        let args = backend.coreArguments()
        #expect(args.contains("--rate=1.0"))
        #expect(args.contains("--auhal-volume=256"))
        #expect(!args.contains { $0.hasPrefix("--maclc-hdr") })
    }
}
