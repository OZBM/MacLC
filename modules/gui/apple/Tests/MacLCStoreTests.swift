// Store and demo-backend behaviour the shared screens rely on.
import Foundation
import Testing
@testable import MacLCUI

@MainActor @Suite struct MacLCStoreTests {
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
