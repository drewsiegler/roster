import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Write Email… and Open in Maps, for one record at a time.
@MainActor
struct OutsideLinkTests {
    private let vault: TestVault
    private let records: RecordsModel
    /// Every link it opened.
    private let opened = Opened()

    @MainActor private final class Opened { var links: [String] = [], works = true }

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
        records.openURL = { [opened] in
            opened.links.append($0.absoluteString)
            return opened.works
        }
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            DetailView(records: records).frame(width: 380, height: 800).showsProblems(of: records, if: records.sheet == nil)
        }
    }

    @discardableResult
    private func add(_ kind: RecordKind, _ name: String, email: String? = nil, address: String? = nil) throws -> String {
        let id = try vault.records.create(kind, name: name).id
        if let email { try vault.records.setText(email, of: .email, for: [id]) }
        if let address { try vault.records.setText(address, of: .address, for: [id]) }
        return id
    }

    private func select(_ ids: String..., in kind: RecordKind = .person) async throws {
        records.section = .kind(kind)
        #expect(try await eventually { records.rowsSection == .kind(kind) && Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
        #expect(try await eventually { records.detail?.id == (ids.count == 1 ? ids[0] : nil) && records.targets.count == ids.count })
    }

    // MARK: Which records

    @Test func itsOnlyForOneRecordWithAnAddress() async throws {
        let both = try add(.person, "Test Jordan", email: "jordan@example.org", address: "1 Example Way")
        let other = try add(.person, "Test Sam", email: "sam@example.org", address: "2 Example Way"), neither = try add(.person, "Test Riley")
        let two = try add(.person, "Test Casey", email: "casey@example.org, c@example.org")
        #expect(!records.canWriteEmail && !records.canOpenMap)
        try await select(both)
        #expect(records.canWriteEmail && records.canOpenMap)
        // Roster never emails a list.
        try await select(both, other)
        #expect(!records.canWriteEmail && !records.canOpenMap)
        records.writeEmail()
        records.openMap()
        try await select(neither)
        #expect(!records.canWriteEmail && !records.canOpenMap)
        try await select(two)
        #expect(!records.canWriteEmail)
        records.writeEmail()
        #expect(opened.links.isEmpty)
    }

    @Test(arguments: [RecordKind.person, .org, .event, .place])
    func everythingWithAnAddressOpensInMaps(kind: RecordKind) async throws {
        try await select(try add(kind, "Test", address: "1 Example Way"), in: kind)
        #expect(records.canOpenMap)
        records.openMap()
        #expect(opened.links == ["maps://?q=1%20Example%20Way"])
    }

    // MARK: Opening

    @Test func nothingOpensUnlessDrewClicks() async throws {
        let jordan = try add(.person, "Test Jordan", email: "jordan@example.org", address: "1 Example Way")
        try await select(jordan)
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.isEnabled("Write Email") && window.isEnabled("Open in Maps") }, "\(window.texts)")
        #expect(opened.links.isEmpty)
        try window.click("Write Email")
        #expect(opened.links == ["mailto:jordan@example.org"])
        try window.click("Open in Maps")
        #expect(opened.links == ["mailto:jordan@example.org", "maps://?q=1%20Example%20Way"])
        // It isn't logged, because Drew may not send it.
        #expect(try vault.interactions.interactions(of: jordan).isEmpty)
    }

    @Test func theButtonsAreOnlyThereWithAnAddress() async throws {
        try await select(try add(.person, "Test Jordan"))
        let window = TestWindow(Host(records: records))
        #expect(try await eventually { window.texts.contains("Test Jordan") || window.shows("Never contacted") }, "\(window.texts)")
        #expect(!window.isEnabled("Write Email") && !window.isEnabled("Open in Maps"))
        // What's typed counts before it's saved.
        records.type("jordan@example.org", in: .email)
        #expect(records.canWriteEmail)
        #expect(try await eventually { window.isEnabled("Write Email") })
        try window.click("Write Email")
        #expect(opened.links == ["mailto:jordan@example.org"])
        #expect(try await eventually { try vault.records.record(id: records.detail?.id ?? "")?.email == "jordan@example.org" })
    }

    @Test func itSaysWhenTheOtherAppCantBeOpened() async throws {
        try await select(try add(.person, "Test Jordan", email: "jordan@example.org", address: "1 Example Way"))
        opened.works = false
        records.writeEmail()
        #expect(records.problem?.contains("couldn’t open your email app") == true)
        records.problem = nil
        records.openMap()
        #expect(records.problem?.contains("couldn’t open Maps") == true)
        #expect(records.problem?.contains("Example") == false)
    }

    @Test func nothingOpensOnceRosterIsLocked() async throws {
        try await select(try add(.person, "Test Jordan", email: "jordan@example.org", address: "1 Example Way"))
        records.close()
        records.writeEmail()
        records.openMap()
        #expect(opened.links.isEmpty && !records.canWriteEmail && !records.canOpenMap)
    }
}
