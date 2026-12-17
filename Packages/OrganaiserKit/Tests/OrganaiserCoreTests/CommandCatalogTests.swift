import OrganaiserCore
import Testing

struct CommandCatalogTests {
    @Test func commandNamesAreUniqueSnakeCaseToolNames() {
        let names = CommandCatalog.all.map { $0.name }

        #expect(Set(names).count == names.count)
        for name in names {
            #expect(name.wholeMatch(of: /[a-z]+(_[a-z]+)*/) != nil, "\(name)")
        }
    }
}
