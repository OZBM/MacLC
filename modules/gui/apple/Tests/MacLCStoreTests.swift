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

    @Test func showArtworkPrefersThePosterThenTheFirstAvailableSeasonOrEpisode() {
        var show = MediaGroup(id: "show", kind: .show, title: "Show")
        let poster = URL(fileURLWithPath: "/show.jpg")
        let seasonArt = URL(fileURLWithPath: "/season.jpg")
        let episodeArt = URL(fileURLWithPath: "/episode.jpg")
        let seasons = [MediaGroup(id: "1", kind: .season, title: "One"),
                       MediaGroup(id: "2", kind: .season, title: "Two", artworkURL: seasonArt)]
        let episodes = [MediaItem(id: "a", title: "A"), MediaItem(id: "b", title: "B", artworkURL: episodeArt)]
        #expect(show.showArtwork(seasons: []) == nil)
        #expect(show.showArtwork(seasons: [], episodes: episodes) == episodeArt)
        #expect(show.showArtwork(seasons: seasons, episodes: episodes) == seasonArt)
        show.artworkURL = poster
        #expect(show.showArtwork(seasons: seasons, episodes: episodes) == poster)
    }

    @Test func seasonPlaybackKeepsOnlyTheSelectedSeasonInLibraryOrder() {
        let show = MediaGroup(id: "show:1", kind: .show, title: "Example")
        let items = ["special", "3", "4", "5", "later"].map { MediaItem(id: $0, title: $0, kind: .video) }
        let numbers = ["3": 2, "4": 2, "5": 2, "later": 4]
        func episodes(_ number: Int) -> [MediaItem] {
            let season = MediaGroup(id: "\(show.id)-season-\(number)", kind: .season, title: "Season")
            return season.seasonEpisodes(of: show, from: items) { numbers[$0.id] }
        }
        #expect(episodes(0).map(\.id) == ["special"])
        #expect(episodes(1).isEmpty)
        #expect(episodes(2).map(\.id) == ["3", "4", "5"])
        #expect(episodes(4).map(\.id) == ["later"])

        let app = MacLCDemoBackend.makeApp()
        app.play(episodes(2), startAt: 1)
        #expect(app.player.current?.id == "4")
        app.queue.next()
        #expect(app.player.current?.id == "5")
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
}

@MainActor @Suite struct MacLCSettingsArgumentTests {
    @Test func hardwareDecodingUsesTheCoreSwitch() {
        let suite = "MacLCHardwareDecodingTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let sections = MacLCSettingsCatalog.sections
        let ids = sections.flatMap(\.groups).flatMap(\.settings).map(\.id)
        #expect(ids.contains("hw-dec"))
        #expect(!ids.contains("videotoolbox"))
        let backend = MacLCDefaultsSettingsBackend(sections: sections,
                                                   defaultValues: MacLCSettingsCatalog.defaultValues,
                                                   defaults: defaults)
        #expect(backend.value(for: "hw-dec") == .bool(true))
        backend.setValue(.bool(false), for: "hw-dec")
        let reopened = MacLCDefaultsSettingsBackend(sections: sections, defaults: defaults)
        #expect(reopened.value(for: "hw-dec") == .bool(false))
        #expect(reopened.coreArguments() == ["--no-hw-dec"])
    }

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
