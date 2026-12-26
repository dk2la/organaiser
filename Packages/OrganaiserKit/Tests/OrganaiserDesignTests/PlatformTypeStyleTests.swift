import OrganaiserDesign
import Testing

/// The type picks that differ between Mac and iPhone, from the prototypes: the 11 pt pill text, the Note
/// list snippet and how the text of an open Note is set.
struct PlatformTypeStyleTests {
    @Test func pillTextIsSubheadlineOnTheMacAndCaptionOnTheIPhone() {
        #expect(PillTextStyle.for(.mac).font == FontSpec(textStyle: .subheadline))
        #expect(PillTextStyle.for(.iPhone).font == FontSpec(textStyle: .caption))
    }

    @Test func noteSnippetIsCalloutOnTheMacAndFootnoteOnTheIPhone() {
        #expect(NoteStyle.for(.mac).snippetFont == FontSpec(textStyle: .callout))
        #expect(NoteStyle.for(.iPhone).snippetFont == FontSpec(textStyle: .footnote))
    }

    @Test func aNoteHasMoreRoomBesideItsTextOnTheMac() {
        #expect(NoteStyle.for(.mac).horizontalPadding == 36)
        #expect(NoteStyle.for(.iPhone).horizontalPadding == 16)
    }
}
