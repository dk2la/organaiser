import OrganaiserDesign
import Testing

/// The one custom motion in the app (ADR 0004): the live transcript and the Proposal cards appearing.
struct CaptureMotionTests {
    @Test func reduceMotionTurnsTheMotionOff() {
        #expect(CaptureMotion.spec(reduceMotion: true) == nil)
        #expect(CaptureMotion.delay(ofCard: 3, reduceMotion: true) == 0)
    }

    @Test func cardsRiseInOneAfterAnother() throws {
        let spec = try #require(CaptureMotion.spec(reduceMotion: false))
        #expect(spec.duration > 0)
        #expect(spec.offsetY > 0)
        #expect(spec.scale < 1)
        #expect(CaptureMotion.delay(ofCard: 0, reduceMotion: false) == 0)
        #expect(CaptureMotion.delay(ofCard: 2, reduceMotion: false) == 2 * spec.stagger)
    }

    @Test func laterCardsDoNotWaitForever() throws {
        let spec = try #require(CaptureMotion.spec(reduceMotion: false))
        // A Capture with many Proposals: the stagger stops growing after a few cards.
        #expect(CaptureMotion.delay(ofCard: 40, reduceMotion: false) <= spec.maxDelay)
    }
}
