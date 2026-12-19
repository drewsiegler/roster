import Testing
@testable import RosterKit

struct NameIndexTests {
    private let test: TestDatabase
    init() throws { test = try TestDatabase() }

    private func add(_ names: String..., kind: RecordKind = .person) throws {
        for name in names { _ = try test.records.create(kind, name: name) }
    }

    private func find(_ text: String, archived: Bool = true, limit: Int = 50) throws -> [String] {
        try test.records.nameIndex(includingArchived: archived).matches(text, limit: limit).map(\.name)
    }

    /// One name for each rule, from the best match to the worst.
    @Test func betterMatchesComeFirst() throws {
        try add("Zed Samuels", "Asamoah Reed", "Stella Ada Moss", "Sam", "Samuel Zed", "Sxaxm Reed")
        #expect(try find("sam") == ["Sam", "Samuel Zed", "Zed Samuels", "Stella Ada Moss", "Asamoah Reed", "Sxaxm Reed"])
    }

    @Test func wordsCanBeInAnyOrder() throws {
        try add("Sample Person Rivera", "Sample Rivers", "Rivera Other")
        #expect(try find("riv sam") == ["Sample Person Rivera", "Sample Rivers"])
        // Two typed words need two words in the name.
        #expect(try find("sample sample").isEmpty)
    }

    @Test func initialsFindAName() throws {
        try add("Tenants United", "Tanya Underhill-Reed", "Stuart", kind: .org)
        #expect(try find("tu") == ["Tanya Underhill-Reed", "Tenants United", "Stuart"])
        #expect(try find("tur") == ["Tanya Underhill-Reed", "Stuart"])
    }

    @Test func lettersInOrderNeedThreeLetters() throws {
        try add("Jordan Example")
        #expect(try find("jrdn") == ["Jordan Example"])
        #expect(try find("jrd ex") == ["Jordan Example"])
        #expect(try find("jd").isEmpty)
        #expect(try find("nadroj").isEmpty)
    }

    @Test func accentsAndCapitalsDoNotMatter() throws {
        try add("José Muñoz", "ZOË Example", "Łukasz Example")
        #expect(try find("jose munoz") == ["José Muñoz"])
        #expect(try find("MUÑ") == ["José Muñoz"])
        #expect(try find("zoe") == ["ZOË Example"])
        #expect(try find("lukasz") == ["Łukasz Example"])
    }

    @Test func punctuationDoesNotMatter() throws {
        try add("O’Brien-Lee, Sample", "Sample (Night) Crew")
        #expect(try find("obrien") == ["O’Brien-Lee, Sample"])
        #expect(try find("o'brien") == ["O’Brien-Lee, Sample"])
        #expect(try find("lee").first == "O’Brien-Lee, Sample")
        #expect(try find("night") == ["Sample (Night) Crew"])
    }

    @Test func namesInOtherScriptsAreFound() throws {
        try add("山田 太郎", "Мария Пример")
        #expect(try find("山田") == ["山田 太郎"])
        #expect(try find("太") == ["山田 太郎"])
        #expect(try find("мария") == ["Мария Пример"])
    }

    @Test func anEmailIsFoundByItsStart() throws {
        let person = try test.records.create(.person, name: "Sample Person")
        try test.records.setText("quinn.r@example.org", of: .email, for: [person.id])
        for text in ["qui", "Quinn.R@", "quinn.r@example.org"] { #expect(try find(text) == ["Sample Person"], "\(text)") }
        for text in ["example.org", "example", "@", "uinn"] { #expect(try find(text).isEmpty, "\(text)") }
    }

    @Test func tiesAreAlphabetical() throws {
        try add("Sample 10", "Sample 2", "sample 1")
        #expect(try find("sample") == ["sample 1", "Sample 2", "Sample 10"])
        #expect(try find("sample", limit: 2) == ["sample 1", "Sample 2"])
    }

    @Test func archivedRecordsComeLastOrNotAtAll() throws {
        let old = try test.records.create(.person, name: "Sam")
        try test.records.archive([old.id])
        try add("Reed Asamoah")
        #expect(try find("sam") == ["Reed Asamoah", "Sam"])
        #expect(try test.records.nameIndex(includingArchived: true).matches("sam", limit: 9).map(\.isArchived) == [false, true])
        #expect(try find("sam", archived: false) == ["Reed Asamoah"])
    }

    @Test func emptyTextFindsNothing() throws {
        try add("Sample")
        for text in ["", "  ", "\n", "-", "’"] { #expect(try find(text).isEmpty) }
    }

    @Test func sameNamesHaveDifferentDetails() throws {
        try add("Sample", "Sample", "Sample", "Sample")
        try add("Sample", "Sample", kind: .org)
        let people = try test.records.rows(RecordQuery(kind: .person)).map(\.id)
        let orgs = try test.records.rows(RecordQuery(kind: .org)).map(\.id)
        try test.records.setText("sample@example.org", of: .email, for: [people[0], orgs[0]])
        try test.tags.add(["Neighbor"], to: [people[1], orgs[0], orgs[1]])
        try test.records.setText("Union", of: .category, for: orgs)
        try test.records.setText("555-0100", of: .phone, for: [people[0], people[1], people[2]])
        let matches = try test.records.nameIndex(includingArchived: false).matches("sample", limit: 9)
        let details = Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0.detail) })
        #expect(details == [people[0]: "sample@example.org", people[1]: "Neighbor", people[2]: "555-0100", people[3]: nil, orgs[0]: "sample@example.org", orgs[1]: "Union"])
    }
}
