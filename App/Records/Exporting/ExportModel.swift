import Foundation
import Observation
import os
import RosterKit
import UniformTypeIdentifiers

/// One export, from the warning to the end. A list's export holds its rows, and the cards' holds who they're for, so it
/// forgets them when it closes.
@MainActor
@Observable
final class ExportModel {
    enum Content: Equatable {
        case list, cards, everything
    }

    enum Step: Equatable {
        case asking, exporting, done
    }

    /// What macOS says Roster is trying to do when it asks for Touch ID.
    static let reason = "export a file that isn’t encrypted"
    private static let logger = Logger(subsystem: "io.github.drewsiegler.roster", category: "export")

    let content: Content
    /// The rows in the list, or the people.
    let count: Int
    /// How many of the selected records aren't people, so they get no card.
    let leftOut: Int
    /// Notes can be private, so this starts off every time.
    var includesNotes = false
    private(set) var step = Step.asking
    /// Touch ID or the save panel is asking, or the file is being written.
    private(set) var isWorking = false
    private(set) var exported = 0
    var complaint: String?

    @ObservationIgnored private(set) var list: ListExport?
    /// Whose cards, in order.
    @ObservationIgnored private(set) var people: [String]?
    /// Asking, building and writing. Tests wait for it.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(list: ListExport) {
        content = .list
        count = list.rows.count
        leftOut = 0
        self.list = list
    }

    init(people: [String], leftOut: Int) {
        content = .cards
        count = people.count
        self.leftOut = leftOut
        self.people = people
    }

    init() {
        content = .everything
        count = 0
        leftOut = 0
    }

    var holdsRecords: Bool { list != nil || people != nil }

    var title: String {
        switch content {
        case .list: "Export This List as CSV"
        case .cards: "Export Contact Cards"
        case .everything: "Export Everything as JSON"
        }
    }

    var type: UTType {
        switch content {
        case .list: .commaSeparatedText
        case .cards: .vCard
        case .everything: .json
        }
    }

    /// Never anything Drew typed: the panel's window can show up in a screen share.
    func fileName(on day: String) -> String {
        switch content {
        case .list: "Roster List \(day).csv"
        case .cards: "Roster Contacts \(day).vcf"
        case .everything: "Roster \(day).json"
        }
    }

    var contentsText: String {
        switch content {
        case .list:
            "The file will have the \(count.formatted()) \(count == 1 ? "record" : "records") in this list, with the columns that show, in their order."
        case .cards:
            "The file will have \(count == 1 ? "a contact card for 1 person" : "contact cards for \(count.formatted()) people"), with the name, email, phone, website, address, and current org and role. Tags, engagement, stances, follow-ups, your columns and the log are never in a card." + leftOutText
        case .everything:
            "The file will have every record, the Archive too, with their links, log, stances, tags and your columns. Roster can’t read it back in. To move Roster to another Mac, use File → Export Encrypted Backup… instead."
        }
    }

    private var leftOutText: String {
        switch leftOut {
        case 0: ""
        case 1: " 1 selected record isn’t a person, so it’s left out."
        default: " \(leftOut.formatted()) selected records aren’t people, so they’re left out."
        }
    }

    var doneText: String {
        switch content {
        case .list: "Exported \(exported.formatted()) \(exported == 1 ? "record" : "records")."
        case .cards: "Exported \(exported.formatted()) contact \(exported == 1 ? "card" : "cards")."
        case .everything: "Exported everything in Roster."
        }
    }

    /// What Roster's log says. Never who, or how many.
    private var logName: String {
        switch content {
        case .list: "a list"
        case .cards: "contact cards"
        case .everything: "everything"
        }
    }

    /// Runs `steps` unless an export is already going.
    func start(_ steps: @escaping @MainActor () async -> Void) {
        guard step == .asking, !isWorking else { return }
        complaint = nil
        isWorking = true
        work = Task {
            await steps()
            isWorking = false
        }
    }

    func beginWriting() { step = .exporting }

    /// - Parameter write: Not `.atomic`, which would write a temporary file first.
    func finish(writing data: Data, to url: URL, by write: (Data, URL) throws -> Void = { try $0.write(to: $1) }) {
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        do {
            try write(data, url)
            exported = count
            step = .done
            Self.logger.notice("Exported \(self.logName, privacy: .public).")
        } catch {
            // Part of it may be there, and it isn't encrypted. A file Drew had before stays, whatever is in it now.
            if isNew { try? FileManager.default.removeItem(at: url) }
            fail()
        }
    }

    func fail() {
        step = .asking
        complaint = "Roster couldn’t write the file. Check that there’s room on the disk and that you can save in that folder, then try again."
    }

    /// Lets go of the list's rows, or who the cards are for.
    func forget() {
        list = nil
        people = nil
    }

    /// What goes in the file. Each kind of export can only build its own.
    enum Source: Sendable {
        case list(ListExport)
        case cards(of: [String], includingNotes: Bool)
        case everything
    }

    /// Nil once it's let go of what it held.
    var source: Source? {
        switch content {
        case .list: list.map(Source.list)
        case .cards: people.map { .cards(of: $0, includingNotes: includesNotes) }
        case .everything: .everything
        }
    }

    /// Builds the file off the main thread.
    @concurrent static func data(
        _ source: Source, fields: FieldRepository, stances: StanceRepository, exports: ExportRepository
    ) async -> Result<Data, any Error> {
        do {
            switch source {
            case .list(let list): return .success(try await ListExport.data(list, fields: fields, stances: stances))
            case .cards(let people, let includingNotes): return .success(try exports.cards(of: people, includingNotes: includingNotes))
            case .everything: return .success(try exports.everything())
            }
        } catch {
            return .failure(error)
        }
    }
}

extension ExportModel: Equatable {
    nonisolated static func == (a: ExportModel, b: ExportModel) -> Bool { a === b }
}
