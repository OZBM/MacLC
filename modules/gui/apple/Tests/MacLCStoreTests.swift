// Store and demo-backend behaviour the shared screens rely on.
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
