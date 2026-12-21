import OrganaiserDesign
import Testing

/// The type picks that differ between Mac and iPhone, from the prototype: the 11 pt pill text, the Note
/// list snippet (12 pt Mac, 13 pt iPhone) and the 22 pt bold Note title with its paper margin.
struct PlatformTypeStyleTests {
    @Test func pillTextIsSubheadlineOnTheMacAndCaptionOnTheIPhone() {
        #expect(PillTextStyle.for(.mac).font == FontSpec(textStyle: .subheadline))
        #expect(PillTextStyle.for(.iPhone).font == FontSpec(textStyle: .caption))
    }

    @Test func noteSnippetIsCalloutOnTheMacAndFootnoteOnTheIPhone() {
        #expect(NoteStyle.for(.mac).snippetFont == FontSpec(textStyle: .callout))
        #expect(NoteStyle.for(.iPhone).snippetFont == FontSpec(textStyle: .footnote))
    }

    @Test func noteTitleIsABoldTitleOnTheMacAndABoldTitle2OnTheIPhone() {
        #expect(NoteStyle.for(.mac).titleFont == FontSpec(textStyle: .title, weight: .bold))
        #expect(NoteStyle.for(.iPhone).titleFont == FontSpec(textStyle: .title2, weight: .bold))
    }

    @Test func notePaperMarginIsWiderOnTheMac() {
        #expect(NoteStyle.for(.mac).horizontalPadding == 24)
        #expect(NoteStyle.for(.iPhone).horizontalPadding == 16)
    }
}
