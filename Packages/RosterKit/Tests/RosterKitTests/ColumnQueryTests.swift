import Foundation
import Testing
@testable import RosterKit

/// Sorting and filtering by Drew's columns, and the layouts they're saved in.
struct ColumnQueryTests {
    private let test = try! TestDatabase()

    private func add(_ name: String, _ type: FieldType, choices: [String] = []) throws -> CustomField {
        try test.fields.save(CustomField(kind: .person, name: name, type: type, choices: choices.map { .init(name: $0) }))
    }

    /// One person for each value, named A, B, C…
    private func fill(_ field: CustomField, _ values: [String?]) throws {
        for (index, value) in values.enumerated() {
            let id = try test.records.create(.person, name: String(UnicodeScalar(UInt8(65 + index)))).id
            _ = try test.fields.set(value, of: field.id, for: [id])
        }
    }

    private func names(_ query: RecordQuery) throws -> String { try test.records.rows(query).map(\.name).joined() }

    private func sorted(by field: CustomField) throws -> [String] {
        try [true, false].map { try names(RecordQuery(kind: .person, sort: RecordSort(column: .custom(field.id), ascending: $0))) }
    }

    // MARK: Sorting

    /// Blanks come last both ways, and ties are in name order both ways.
    @Test func eachTypeSortsItsOwnWay() throws {
        for type in [FieldType.text, .longText] {
            let test = ColumnQueryTests()
            let field = try test.add("Sample", type)
            try test.fill(field, ["item 10", nil, "Item 9", "élan", "item 9", "zebra"])
            #expect(try test.sorted(by: field) == ["DECAFB", "FACEDB"], "\(type)")
        }
        let sites = ColumnQueryTests()
        let site = try sites.add("Site", .url)
        try sites.fill(site, ["https://b.example", nil, "https://A.example", "https://b.example"])
        #expect(try sites.sorted(by: site) == ["CADB", "ADCB"])

        let numbers = ColumnQueryTests()
        let hours = try numbers.add("Hours", .number)
        try numbers.fill(hours, ["10", nil, "9.5", "-3", "9.5", "0"])
        #expect(try numbers.sorted(by: hours) == ["DFCEAB", "ACEFDB"])

        let dates = ColumnQueryTests()
        let joined = try dates.add("Joined", .date)
        try dates.fill(joined, ["2026-12-19", nil, "2025-01-31", "2026-02-01"])
        #expect(try dates.sorted(by: joined) == ["CDAB", "ADCB"])
    }

    /// The first words are compared first, because comparing whole paragraphs is slow.
    @Test func longTextsThatStartTheSameSortByTheRest() throws {
        let story = try add("Story", .longText)
        let start = String(repeating: "Came to the same meeting. ", count: 8)
        try fill(story, [start + "Left at 10", start + "Left at 9", start, "A shorter one"])
        #expect(try sorted(by: story) == ["DCBA", "ABCD"])
    }

    @Test func tickedOnesComeFirst() throws {
        let van = try add("Van", .checkbox)
        try fill(van, [nil, "1", nil, "1"])
        #expect(try sorted(by: van) == ["BDAC", "ACBD"])
    }

    @Test func choicesSortInDrewsOrder() throws {
        var size = try add("Size", .choice, choices: ["Small", "Medium", "Large"])
        let id = size.choices.map(\.id)
        try fill(size, [id[2], nil, id[0], id[1], id[0]])
        #expect(try sorted(by: size) == ["CEDAB", "ADCEB"])
        size.choices.reverse()
        _ = try test.fields.save(size)
        #expect(try sorted(by: size) == ["ADCEB", "CEDAB"])
    }

    @Test func severalChoicesSortByTheFirst() throws {
        let skills = try add("Skills", .multiChoice, choices: ["Art", "Food", "Sound"])
        let id = skills.choices.map(\.id)
        try fill(skills, [[id[1]], [], [id[2], id[0]], [id[0]], [id[0], id[1]]].map { skills.value(choosing: $0) })
        // Art; Art, Food; Art, Sound; Food; blank.
        #expect(try sorted(by: skills) == ["DECAB", "ACEDB"])
    }

    @Test func aColumnThatIsGoneSortsByName() throws {
        let hours = try add("Hours", .number)
        try fill(hours, ["3", "1", "2"])
        try test.fields.delete(hours.id)
        #expect(try sorted(by: hours) == ["ABC", "ABC"])
    }

    // MARK: Filtering

    @Test func blankAndNotBlankWorkForEveryType() throws {
        let values: [FieldType: String] = [
            .text: "x", .longText: "x\ny", .number: "0", .date: "2026-12-19", .checkbox: "1", .url: "example.org",
        ]
        for type in FieldType.allCases {
            let test = ColumnQueryTests()
            let field = try test.add("Sample", type, choices: type.hasChoices ? ["One"] : [])
            try test.fill(field, [values[type] ?? field.value(choosing: field.choices.map(\.id)), nil])
            _ = try test.test.records.create(.org, name: "Z")
            #expect(try test.names(RecordQuery(kind: .person, fieldFilters: [.isNotBlank(field.id)])) == "A", "\(type)")
            #expect(try test.names(RecordQuery(kind: .person, fieldFilters: [.isBlank(field.id)])) == "B", "\(type)")
        }
    }

    @Test func choicesFilterByValue() throws {
        let size = try add("Size", .choice, choices: ["Small", "Medium", "Large"]), skills = try add("Skills", .multiChoice, choices: ["Art", "Food", "Sound"])
        let s = size.choices.map(\.id), k = skills.choices.map(\.id)
        try fill(size, [s[0], s[1], s[2], nil])
        let ids = try test.records.rows(RecordQuery(kind: .person)).map(\.id)
        for (id, chosen) in zip(ids, [[k[0], k[1]], [k[1]], [k[2]], [k[0]]]) {
            _ = try test.fields.set(skills.value(choosing: chosen), of: skills.id, for: [id])
        }
        func found(_ filters: FieldFilter...) throws -> String { try names(RecordQuery(kind: .person, fieldFilters: filters)) }
        #expect(try found(.isAny(size.id, of: [s[0], s[2]])) == "AC")
        #expect(try found(.isAny(skills.id, of: [k[0]])) == "AD")
        #expect(try found(.isAny(skills.id, of: [k[0], k[1]])) == "ABD")
        // Every filter has to fit.
        #expect(try found(.isAny(size.id, of: [s[0], s[1]]), .isAny(skills.id, of: [k[0]])) == "A")
        #expect(try found(.isAny(skills.id, of: [k[0]]), .isBlank(size.id)) == "D")
        #expect(try found(.isAny(size.id, of: [])) == "")
        #expect(try found(.isAny(size.id, of: ["gone"])) == "")
    }

    @Test func filtersWorkWithEverythingElse() throws {
        let van = try add("Van", .checkbox)
        try fill(van, ["1", "1", "1", nil])
        let ids = try test.records.rows(RecordQuery(kind: .person)).map(\.id)
        _ = try test.records.setEngagement(3, for: [ids[0], ids[1], ids[3]])
        try test.records.archive([ids[0]])
        var query = RecordQuery(kind: .person, engagement: .atLeast(2), fieldFilters: [.isNotBlank(van.id)])
        #expect(try names(query) == "B")
        query.scope = .includingArchived
        query.sort = RecordSort(column: .custom(van.id), ascending: false)
        #expect(try names(query) == "AB")
        query.searchText = "a"
        #expect(try names(query) == "A")
    }

    /// Columns and choices can be deleted while a list is filtered by them.
    @Test func aFilterKeepsOnlyWhatIsStillThere() throws {
        let size = try add("Size", .choice, choices: ["S", "M"])
        let hours = try add("Hours", .number)
        let (s, m) = (size.choices[0].id, size.choices[1].id)
        #expect(FieldFilter.isAny(size.id, of: [s, m, "gone"]).fitted(to: [hours, size]) == .isAny(size.id, of: [s, m]))
        #expect(FieldFilter.isAny(size.id, of: ["gone"]).fitted(to: [size]) == nil)
        for filter in [FieldFilter.isAny(size.id, of: [s]), .isBlank(size.id), .isNotBlank(size.id)] {
            #expect(filter.fitted(to: [size]) == filter)
            #expect(filter.fitted(to: [hours]) == nil)
        }
    }

    /// A choice that isn't stored as JSON in a column of text that looks like it.
    @Test func textThatLooksLikeAListIsOnlyText() throws {
        let note = try add("Note", .text)
        try fill(note, ["[not a list", nil])
        #expect(try names(RecordQuery(kind: .person, fieldFilters: [.isAny(note.id, of: ["x"])])) == "")
        #expect(try names(RecordQuery(kind: .person, fieldFilters: [.isNotBlank(note.id)])) == "A")
    }

    @Test func aFilteredListHearsAboutValues() async throws {
        let van = try add("Van", .checkbox)
        try fill(van, [nil, "1"])
        let id = try #require(try test.records.rows(RecordQuery(kind: .person)).first?.id)
        var seen = test.records.observeRows(RecordQuery(kind: .person, fieldFilters: [.isNotBlank(van.id)])).makeAsyncIterator()
        #expect(try await seen.next()?.map(\.name) == ["B"])
        _ = try test.fields.set("1", of: van.id, for: [id])
        #expect(try await seen.next()?.map(\.name) == ["A", "B"])
    }

    // MARK: Layouts

    @Test func columnsAreSavedAsText() throws {
        for (column, text) in [(ColumnID.field(.sortName), "sortName"), (.custom("a:b"), "field:a:b"), (.stance("x"), "stance:x")] {
            #expect(column.rawValue == text && ColumnID(rawValue: text) == column)
            #expect(String(decoding: try JSONEncoder().encode([column]), as: UTF8.self) == "[\"\(text)\"]")
        }
        for text in ["", "gone", "field", "field:", "stance:", "column:x"] { #expect(ColumnID(rawValue: text) == nil, "\(text)") }
    }

    /// Saved by the version before Drew could add columns.
    @Test func layoutsFromBeforeStillOpen() throws {
        try test.execute("""
            INSERT INTO tableLayout VALUES ('person', '{"columns":[{"id":"name","width":200,"isVisible":true},\
            {"id":"email","width":90.5,"isVisible":false}],"sort":{"field":"email","ascending":false}}')
            """)
        let layout = try #require(try LayoutRepository(test.database).layout(for: "person"))
        #expect(layout.columns == [.init(id: .field(.name), width: 200, isVisible: true), .init(id: .field(.email), width: 90.5, isVisible: false)])
        #expect(layout.sort == RecordSort(field: .email, ascending: false))
    }
}
