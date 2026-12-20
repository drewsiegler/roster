import Foundation
import RosterKit
import Testing
@testable import Roster

/// The rules behind the mouse and the arrow keys, without a window.
@MainActor
struct SpectrumBoardTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let board: SpectrumBoard
    /// Ten people nobody has asked yet, in name order.
    private let unknown: [String]
    private let ada: String, rent: String
    private let ally = CGPoint(x: 350, y: 100), neutral = CGPoint(x: 250, y: 100)

    init() async throws {
        vault = try TestVault()
        let vault = vault
        ada = try vault.records.create(.person, name: "Ada").id
        rent = try vault.records.create(.issue, name: "Rent").id
        unknown = try (0..<10).map { try vault.records.create(.person, name: "P\($0)").id }
        try vault.stances.set(.ally, on: rent, for: [ada])
        try vault.link(unknown, .relatedTo, rent)
        records = RecordsModel(database: vault.database)
        records.section = .spectrum(rent)
        board = SpectrumBoard(records)
        for (index, level) in StanceLevel.allCases.enumerated() { board.frames[level] = CGRect(x: 100 * index, y: 0, width: 100, height: 400) }
        board.area = CGRect(x: 0, y: 0, width: 500, height: 400)
        // Three chips fit beside each other.
        board.trayWidth = SpectrumBoard.chipWidth * 3 + SpectrumBoard.gap * 2
        let records = records
        #expect(try await eventually { records.rowsSection == records.section && records.rows.count == 11 })
    }

    @Test func onlyAColumnThatWouldChangeSomethingLightsUp() {
        board.drag(ada, to: ally)
        #expect(board.dragged == [ada] && board.target == nil)
        board.drag(ada, to: neutral)
        #expect(board.target == .neutral)
        board.drag(ada, to: CGPoint(x: 250, y: 500))
        #expect(board.target == nil)
        board.stopDragging()
        // One of the two is there already, and the other isn't.
        records.selection = [ada, unknown[0]]
        board.drag(ada, to: ally)
        #expect(board.dragged == [ada, unknown[0]] && board.target == .ally)
    }

    /// The mouse still moves before the button is let go.
    @Test func escStopsItUntilTheButtonIsUp() throws {
        #expect(!board.cancelDrag())
        board.drag(ada, to: neutral)
        #expect(board.cancelDrag())
        board.drag(ada, to: neutral)
        #expect(board.dragged.isEmpty && board.target == nil)
        board.drop()
        #expect(try vault.stances.current(on: rent) == [ada: .ally])
        board.drag(ada, to: neutral)
        board.drop()
        #expect(try vault.stances.current(on: rent) == [ada: .neutral])
    }

    @Test func arrowsFollowTheRowsInUnknown() {
        records.selection = [ada]
        func move(_ moves: SpectrumBoard.Move..., isExtending: Bool = false) -> Set<String> {
            for next in moves { board.move(next, isExtending: isExtending) }
            return records.selection
        }
        #expect(move(.down) == [unknown[0]])
        #expect(move(.right, .down) == [unknown[4]])
        #expect(move(.left, .down) == [unknown[6]])
        #expect(move(.down, .down) == [unknown[9]])
        #expect(move(.up, .up) == [unknown[3]])
        #expect(move(.down, .right, isExtending: true) == Set(unknown[3...7]))
        #expect(move(.up, isExtending: true) == Set(unknown[3...4]))
        // It goes on from where ⇧ left off.
        #expect(move(.left, .up) == [unknown[0]])
        #expect(move(.up) == [ada])
    }

    @Test func aClickWithShiftStaysInOneColumn() {
        board.click(unknown[2], .choose)
        board.click(unknown[4], .extend)
        #expect(records.selection == Set(unknown[2...4]))
        board.click(unknown[1], .extend)
        #expect(records.selection == Set(unknown[1...2]))
        board.click(ada, .extend)
        #expect(records.selection == [ada])
        board.click(unknown[5], .toggle)
        #expect(records.selection == [ada, unknown[5]])
        board.click(ada, .toggle)
        #expect(records.selection == [unknown[5]])
    }

    /// ⌘K, a link or Back can choose someone else in between.
    @Test func shiftGoesOnFromWhoeverIsChosenNow() {
        board.click(unknown[0], .choose)
        records.selection = [unknown[6]]
        board.move(.right, isExtending: true)
        #expect(records.selection == Set(unknown[6...7]))
        board.move(.right, isExtending: true)
        #expect(records.selection == Set(unknown[6...8]))
        records.selection = [unknown[3]]
        board.click(unknown[5], .extend)
        #expect(records.selection == Set(unknown[3...5]))
    }

    /// The model keeps the last list's rows until the new ones have been read.
    @Test func nothingShowsUntilItsOwnRowsAreRead() {
        #expect(board.groups.keys.count == 2)
        records.section = .kind(.person)
        #expect(board.groups.isEmpty)
        board.move(.down, isExtending: false)
        #expect(records.selection.isEmpty)
    }
}
