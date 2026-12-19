import Testing
@testable import RosterKit

struct LayoutRepositoryTests {
    private let test: TestDatabase
    private var layouts: LayoutRepository { LayoutRepository(test.database) }
    private let layout = TableLayout(
        columns: [.init(id: "email", width: 240.5, isVisible: true), .init(id: "name", width: 90, isVisible: false)],
        sort: RecordSort(field: .email, ascending: false))

    init() throws {
        test = try TestDatabase()
    }

    @Test func eachListKeepsItsOwnLayout() throws {
        #expect(try layouts.layout(for: "person") == nil)
        try layouts.save(layout, for: "person")
        #expect(try layouts.layout(for: "person") == layout)
        #expect(try layouts.layout(for: "org") == nil)
        var changed = layout
        changed.columns.reverse()
        try layouts.save(changed, for: "person")
        #expect(try layouts.layout(for: "person") == changed)
        #expect(try test.count("tableLayout") == 1)
    }

    /// Say, a sort field that a later version renamed. The list goes back to how it started.
    @Test func aLayoutThatCannotBeReadCountsAsNone() throws {
        try test.execute("INSERT INTO tableLayout VALUES ('person', '{\"columns\":[],\"sort\":{\"field\":\"gone\",\"ascending\":true}}')")
        #expect(try layouts.layout(for: "person") == nil)
    }
}
