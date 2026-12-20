import Testing
@testable import RosterKit

struct LayoutRepositoryTests {
    private let test: TestDatabase
    private var layouts: LayoutRepository { LayoutRepository(test.database) }
    private let layout = TableLayout(
        columns: [.init(id: .field(.email), width: 240.5, isVisible: true), .init(id: .field(.name), width: 90, isVisible: false)],
        sort: RecordSort(column: .custom("hours"), ascending: false))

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

    /// Say, a column that a later version renamed.
    @Test func whatCannotBeReadIsLeftOut() throws {
        try test.execute("""
            INSERT INTO tableLayout VALUES ('person', '{"columns":[{"id":"gone","width":100,"isVisible":true},{"id":"email","width":100,"isVisible":true}],\
            "sort":{"field":"gone","ascending":false}}')
            """)
        #expect(try layouts.layout(for: "person") == TableLayout(columns: [.init(id: .field(.email), width: 100, isVisible: true)]))
        try test.execute("UPDATE tableLayout SET layout = '{}'")
        #expect(try layouts.layout(for: "person") == nil)
    }
}
