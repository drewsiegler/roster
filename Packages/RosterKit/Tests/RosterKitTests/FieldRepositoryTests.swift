import Foundation
import Testing
@testable import RosterKit

struct FieldRepositoryTests {
    private let test = try! TestDatabase()
    private var fields: FieldRepository { test.fields }

    private func add(_ name: String, _ type: FieldType = .text, _ kind: RecordKind = .person, choices: [String] = []) throws -> CustomField {
        try fields.add(CustomField(kind: kind, name: name, type: type, choices: choices.map { .init(name: $0) }))
    }

    private func person(_ name: String = "Sample", _ kind: RecordKind = .person) throws -> String { try test.records.create(kind, name: name).id }

    private func value(_ field: CustomField, _ id: String) throws -> String? { try fields.values(ofRecord: id)[field.id] }

    private func indexHolds(_ word: String) throws -> Bool {
        // A word's start can be shared with the one before it.
        try !test.strings("SELECT id FROM searchIndex_data WHERE instr(block, CAST('\(word.dropFirst(3))' AS BLOB))").isEmpty
    }

    // MARK: The columns

    @Test func columnsAreKeptInOrder() throws {
        #expect(try fields.fields() == [])
        let first = try add("  Shirt   size "), second = try add("Hours", .number), org = try add("Hours", .number, .org)
        #expect(first.name == "Shirt size")
        #expect(try fields.fields() == [first, second, org])
        try fields.move(second.id, by: -1)
        #expect(try fields.fields() == [second, first, org])
        // There's nowhere further to go.
        try fields.move(second.id, by: -1)
        try fields.move(org.id, by: 1)
        #expect(try fields.fields() == [second, first, org])
        try fields.move(second.id, by: 1)
        #expect(try fields.fields() == [first, second, org])
        // A new one goes last.
        let third = try add("Van", .checkbox)
        #expect(try fields.fields() == [first, second, third, org])
    }

    @Test func aNameIsNeededAndCannotRepeat() throws {
        let size = try add("Size")
        #expect(throws: FieldError.emptyName) { try add(" \n ") }
        for name in ["Size", "size", " SIZE ", "Sizé", "Pronouns", "engagement", "Notes", "Name"] {
            #expect(throws: FieldError.nameTaken, "\(name)") { try add(name) }
        }
        // Other kinds have their own columns, and people have no status.
        _ = try add("Size", .text, .org)
        _ = try add("Status")
        _ = try add("Pronouns", .text, .org)
        var renamed = size
        renamed.name = "SIZE"
        #expect(try fields.save(renamed).name == "SIZE")
        renamed.name = "Status"
        #expect(throws: FieldError.nameTaken) { try fields.save(renamed) }
        #expect(try fields.fields().filter { $0.kind == .person }.map(\.name) == ["SIZE", "Status"])
    }

    @Test func onlyTextCanChangeItsType() throws {
        for type in FieldType.allCases {
            let field = try add("Was \(type)", type, choices: type.hasChoices ? ["One"] : [])
            for other in FieldType.allCases where other != type {
                var changed = field
                changed.type = other
                if other.hasChoices { changed.choices = [.init(name: "One")] }
                if type.canBecome(other) {
                    #expect(try fields.save(changed).type == other)
                    #expect(try fields.save(field).type == type)
                } else {
                    #expect(throws: FieldError.typeCannotChange, "\(type) to \(other)") { try fields.save(changed) }
                }
            }
        }
        #expect(FieldType.text.canBecome(.longText) && FieldType.longText.canBecome(.text) && !FieldType.text.canBecome(.url))
        // Nor can its kind.
        var field = try add("Moving")
        field.kind = .org
        #expect(throws: FieldError.doesNotApply) { try fields.save(field) }
        // Nor does changing one that was deleted in the meantime bring it back.
        field.kind = .person
        try fields.delete(field.id)
        #expect(throws: FieldError.doesNotApply) { try fields.save(field) }
        #expect(try !fields.fields().contains { $0.id == field.id })
    }

    @Test func longTextThatBecomesTextLosesNothing() throws {
        var field = try add("Story", .longText)
        let id = try person()
        _ = try fields.set("two\nzeppelins", of: field.id, for: [id])
        field.type = .text
        _ = try fields.save(field)
        #expect(try value(field, id) == "two\nzeppelins")
        #expect(try test.records.rows(RecordQuery(searchText: "zeppelins")).count == 1)
    }

    @Test func choicesAreTidied() throws {
        for type in [FieldType.choice, .multiChoice] {
            #expect(throws: FieldError.noChoices) { try add("None", type) }
            #expect(throws: FieldError.noChoices) { try add("None", type, choices: [" ", ""]) }
            #expect(throws: FieldError.choiceTaken) { try add("Twice", type, choices: ["Red", " red"]) }
            #expect(try add("Color \(type)", type, choices: [" Red ", "", "Dark   blue"]).choices.map(\.name) == ["Red", "Dark blue"])
        }
        // Only these have any.
        #expect(try add("Plain", .text, choices: ["Red"]).choices == [])
    }

    @Test func renamingAndReorderingChoicesTouchesNoRecord() throws {
        var color = try add("Color", .choice, choices: ["Red", "Blue"])
        let id = try person()
        _ = try fields.set(color.choices[1].id, of: color.id, for: [id])
        let before = try test.records.record(id: id)
        test.advanceClock()
        color.choices[1].name = "Navy"
        color.choices.reverse()
        #expect(try fields.save(color) == color)
        #expect(try color.text(value(color, id)) == "Navy")
        #expect(try test.records.record(id: id) == before)
    }

    @Test func removingAChoiceTakesItOffItsRecords() throws {
        var one = try add("Color", .choice, choices: ["Red", "Blue"]), many = try add("Skills", .multiChoice, choices: ["Art", "Sound", "Food"])
        let a = try person("A"), b = try person("B"), c = try person("C")
        _ = try fields.set(one.choices[0].id, of: one.id, for: [a, b])
        _ = try fields.set(one.choices[1].id, of: one.id, for: [c])
        _ = try fields.set(many.value(choosing: many.choices.prefix(2).map(\.id)), of: many.id, for: [a])
        _ = try fields.set(many.value(choosing: [many.choices[0].id]), of: many.id, for: [b])
        #expect(try fields.countUsing(many.id) == 2)

        let before = try test.records.record(id: a)
        test.advanceClock()
        one.choices.removeFirst()
        many.choices.removeFirst()
        // Not until Drew says so.
        #expect(throws: FieldError.losesChoices(["Red"], count: 2)) { try fields.save(one) }
        #expect(throws: FieldError.losesChoices(["Art"], count: 2)) { try fields.save(many) }
        #expect(try fields.fields().map(\.choices.count) == [2, 3])
        one = try fields.save(one, losingChoices: true)
        many = try fields.save(many, losingChoices: true)
        #expect(try [a, b, c].map { try one.text(value(one, $0)) } == ["", "", "Blue"])
        #expect(try [a, b].map { try value(one, $0) } == [nil, nil])
        #expect(try many.text(value(many, a)) == "Sound")
        // Nothing left is the same as blank.
        #expect(try value(many, b) == nil)
        // Nobody edited those records.
        #expect(try test.records.record(id: a) == before)

        // One record with two that go counts once, and one that nobody has goes without asking.
        _ = try fields.set(many.value(choosing: many.choices.map(\.id)), of: many.id, for: [a])
        many.choices = [.init(name: "New")]
        #expect(throws: FieldError.losesChoices(["Sound", "Food"], count: 1)) { try fields.save(many) }
        _ = try fields.set(nil, of: many.id, for: [a])
        #expect(try fields.save(many).choices.map(\.name) == ["New"])
    }

    @Test func deletingAColumnLeavesNothingBehind() throws {
        let text = try add("Notes to self", .longText), number = try add("Hours", .number)
        let ids = try (1...20).map { try person("Sample \($0)") }
        for id in ids { _ = try fields.set("xylophonist quizmaster", of: text.id, for: [id]) }
        _ = try fields.set("4", of: number.id, for: ids)
        #expect(try fields.countUsing(text.id) == 20)
        #expect(try indexHolds("xylophonist"))
        try fields.delete(text.id)
        #expect(try fields.fields() == [number])
        #expect(try !indexHolds("xylophonist") && !indexHolds("quizmaster"))
        #expect(try test.records.rows(RecordQuery(searchText: "xylophonist")).isEmpty)
        #expect(try test.count("fieldValue") == 20)
        #expect(try test.records.rows(RecordQuery(searchText: "sample")).count == 20)
        try fields.delete(number.id)
        #expect(try test.count("fieldValue") == 0)
        #expect(try test.count("searchEntry") == 20)
        // Deleting it again does nothing.
        try fields.delete(number.id)
    }

    // MARK: Values

    @Test func aValueIsSetChangedAndCleared() throws {
        let hours = try add("Hours", .number)
        let a = try person("A"), b = try person("B")
        let made = try test.records.record(id: a)!.updatedAt
        test.advanceClock()
        let first = try fields.set("3", of: hours.id, for: [a, b])
        #expect(first.recordIDs == [a, b])
        #expect(try value(hours, a) == "3")
        #expect(try fields.values(of: [hours.id]) == [hours.id: [a: "3", b: "3"]])
        let touched = try test.records.record(id: a)!.updatedAt
        #expect(touched > made)

        // The same value again isn't a change.
        test.advanceClock()
        #expect(try fields.set("3", of: hours.id, for: [a, b]).isEmpty)
        #expect(try test.records.record(id: a)!.updatedAt == touched)

        let cleared = try fields.set(nil, of: hours.id, for: [a])
        #expect(cleared.recordIDs == [a])
        #expect(try value(hours, a) == nil && value(hours, b) == "3")
        #expect(try test.count("fieldValue") == 1)
    }

    @Test func undoPutsEveryValueBack() throws {
        let hours = try add("Hours", .number)
        let a = try person("A"), b = try person("B"), c = try person("C")
        _ = try fields.set("1", of: hours.id, for: [a])
        _ = try fields.set("2", of: hours.id, for: [b])
        let change = try fields.set("9", of: hours.id, for: [a, b, c])
        let redo = try change.applied(to: test.database)
        #expect(try fields.values(of: [hours.id]) == [hours.id: [a: "1", b: "2"]])
        _ = try redo.applied(to: test.database)
        #expect(try fields.values(of: [hours.id]) == [hours.id: [a: "9", b: "9", c: "9"]])
    }

    @Test func undoSkipsWhatIsGone() throws {
        let hours = try add("Hours", .number)
        var skills = try add("Skills", .multiChoice, choices: ["Art", "Sound"])
        var color = try add("Color", .choice, choices: ["Red", "Blue"])
        let a = try person("A"), b = try person("B")
        _ = try fields.set("1", of: hours.id, for: [a, b])
        let clearedHours = try fields.set(nil, of: hours.id, for: [a, b])
        _ = try fields.set(skills.value(choosing: skills.choices.map(\.id)), of: skills.id, for: [a])
        let clearedSkills = try fields.set(nil, of: skills.id, for: [a])
        _ = try fields.set(color.choices[0].id, of: color.id, for: [a])
        let clearedColor = try fields.set(nil, of: color.id, for: [a])

        try test.records.archive([b])
        try test.records.deleteForever([b])
        #expect(try clearedHours.applied(to: test.database).recordIDs == [a])
        #expect(try fields.values(of: [hours.id]) == [hours.id: [a: "1"]])

        skills.choices.removeFirst()
        skills = try fields.save(skills, losingChoices: true)
        _ = try clearedSkills.applied(to: test.database)
        #expect(try skills.text(value(skills, a)) == "Sound")

        color.choices.removeFirst()
        color = try fields.save(color, losingChoices: true)
        #expect(try clearedColor.applied(to: test.database).isEmpty)
        #expect(try value(color, a) == nil)

        let again = try fields.set(nil, of: hours.id, for: [a])
        try fields.delete(hours.id)
        #expect(try again.applied(to: test.database).isEmpty)
    }

    @Test func aValueHasToFit() throws {
        let hours = try add("Hours", .number), color = try add("Color", .choice, choices: ["Red"])
        let sam = try person(), org = try person("Example Org", .org)
        #expect(throws: FieldError.doesNotApply) { try fields.set("1", of: hours.id, for: [sam, org]) }
        #expect(throws: FieldError.doesNotApply) { try fields.set("1", of: "gone", for: [sam]) }
        #expect(throws: FieldError.notANumber) { try fields.set("many", of: hours.id, for: [sam]) }
        #expect(throws: FieldError.invalidValue) { try fields.set("Red", of: color.id, for: [sam]) }
        #expect(try test.count("fieldValue") == 0)
        // Stored numbers have a point everywhere, so 1,234 isn't one.
        #expect(throws: FieldError.invalidValue) { try fields.set("1,234", of: hours.id, for: [sam]) }
    }

    @Test func textColumnsAreSearched() throws {
        let story = try add("Story", .longText), site = try add("Site", .url)
        let id = try person()
        let change = try fields.set("plays the xylophone", of: story.id, for: [id])
        _ = try fields.set("trombone.example.org", of: site.id, for: [id])
        #expect(try test.records.rows(RecordQuery(searchText: "xylo")).map(\.id) == [id])
        // Only text and long text are.
        #expect(try test.records.rows(RecordQuery(searchText: "trombone")).isEmpty)
        _ = try change.applied(to: test.database)
        #expect(try test.records.rows(RecordQuery(searchText: "xylo")).isEmpty)
    }

    @Test func valuesAreObserved() async throws {
        let hours = try add("Hours", .number), van = try add("Van", .checkbox)
        let id = try person()
        var seen = fields.observeValues(of: [hours.id]).makeAsyncIterator()
        #expect(try await seen.next() == [hours.id: [:]])
        // Columns nobody asked for don't count.
        _ = try fields.set("1", of: van.id, for: [id])
        _ = try fields.set("5", of: hours.id, for: [id])
        #expect(try await seen.next() == [hours.id: [id: "5"]])
        try fields.delete(hours.id)
        #expect(try await seen.next() == [hours.id: [:]])
    }
}
