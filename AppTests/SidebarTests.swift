import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// The sidebar with real clicks. Every line has to lead somewhere, and the one that's open has to be marked.
@MainActor
struct SidebarTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        let ada = try vault.records.create(.person, name: "Ada").id
        records = RecordsModel(database: vault.database)
        records.addTags("example", to: [ada])
    }

    /// From top to bottom. Nil is a heading.
    private var lines: [RecordsModel.Section?] {
        [nil] + RecordKind.allCases.map { .kind($0) } + [nil, .followUps, .goingCold, .recent, .archive, nil] + records.tags.map { .tag($0.id) }
    }

    private func sidebar() async throws -> (window: TestWindow, table: NSTableView) {
        #expect(try await eventually { records.tags.count == 1 })
        let window = TestWindow(SidebarView(records: records).frame(width: 220, height: 600))
        #expect(try await eventually { window.views(NSTableView.self).first?.numberOfRows == lines.count })
        let table = try #require(window.views(NSTableView.self).first)
        // The lines move until the list has been laid out, and a click would miss.
        var last = CGRect.zero
        #expect(try await eventually {
            defer { last = table.convert(table.rect(ofRow: lines.count - 1), to: nil) }
            return table.rowView(atRow: lines.count - 1, makeIfNecessary: false) != nil && last == table.convert(table.rect(ofRow: lines.count - 1), to: nil)
        })
        return (window, table)
    }

    @Test func clickingALineOpensIt() async throws {
        let (window, table) = try await sidebar()
        // From the bottom up, so that the first click isn't on the line that's open already.
        for (row, section) in Array(lines.enumerated()).reversed() {
            guard let section else { continue }
            let line = table.convert(table.rect(ofRow: row), to: nil)
            try window.clickRow(at: CGPoint(x: line.minX + 60, y: line.midY))
            #expect(try await eventually { records.section == section }, "\(section)")
        }
        window.close()
    }

    @Test func theOpenOneIsMarked() async throws {
        let (window, table) = try await sidebar()
        for (row, section) in lines.enumerated() {
            guard let section else { continue }
            records.section = section
            #expect(try await eventually { table.selectedRowIndexes == [row] }, "\(section)")
        }
        window.close()
    }
}
