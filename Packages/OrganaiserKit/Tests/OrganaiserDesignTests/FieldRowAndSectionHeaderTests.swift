import OrganaiserDesign
import Testing

/// The prototype's detail layout. Mac: `.fld` rows (100 pt label column, secondary labels) and `.sec`
/// headers (uppercase semibold caption). iPhone: grouped `.grp .r` rows (label leading, value trailing in
/// secondary) and `.gh` headers (uppercase footnote).
struct FieldRowAndSectionHeaderTests {
    @Test func macSectionHeadersAreUppercaseSemiboldSecondaryCaptions() {
        let style = SectionHeaderStyle.for(.mac)

        #expect(style.text("Checklist items") == "CHECKLIST ITEMS")
        #expect(style.font == FontSpec(textStyle: .caption, weight: .semibold))
        #expect(style.color == .textSecondary)
    }

    @Test func iPhoneSectionHeadersAreUppercaseSecondaryFootnotes() {
        let style = SectionHeaderStyle.for(.iPhone)

        #expect(style.text("Checklist") == "CHECKLIST")
        #expect(style.font == FontSpec(textStyle: .footnote))
        #expect(style.color == .textSecondary)
    }

    @Test func macFieldRowsHaveALabelColumn() {
        let style = FieldRowStyle.for(.mac)

        #expect(style.labelWidth == 100)
        #expect(style.labelColor == .textSecondary)
        #expect(style.valueColor == .text)
        #expect(style.hintColor == .textSecondary)
    }

    @Test func iPhoneFieldRowsPutTheValueOnTheTrailingEdge() {
        let style = FieldRowStyle.for(.iPhone)

        #expect(style.labelWidth == nil)
        #expect(style.labelColor == .text)
        #expect(style.valueColor == .textSecondary)
        #expect(style.minHeight == 44)
    }
}
