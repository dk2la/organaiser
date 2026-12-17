import OrganaiserCore
import Testing

/// The transcript shown while the user speaks: stable segments plus the current guess.
struct LiveTranscriptTests {
    @Test func committedSegmentsAreJoinedAndThePartialFollowsThem() {
        var live = LiveTranscript()
        live.apply(.partial("Купить"))
        live.apply(.partial("Купить молоко"))
        live.apply(.committed("Купить молоко."))
        live.apply(.partial("and call"))

        #expect(live.text == "Купить молоко. and call")
    }

    @Test func aCommittedSegmentReplacesThePartialItSettles() {
        var live = LiveTranscript()
        live.apply(.partial("call mum"))
        live.apply(.committed("Call mum."))

        #expect(live.text == "Call mum.")
        #expect(live.partial.isEmpty)
    }

    @Test func emptySegmentsAddNoSpaces() {
        var live = LiveTranscript()
        live.apply(.committed("  "))
        live.apply(.committed("Buy milk"))
        live.apply(.partial(""))

        #expect(live.text == "Buy milk")
        #expect(!live.isEmpty)
        #expect(LiveTranscript().isEmpty)
    }
}
