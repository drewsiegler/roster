import Foundation
import Observation
import os
import RosterKit
import UniformTypeIdentifiers

/// One export, from the warning to the end. A list's export holds its rows, so it forgets them when it closes.
@MainActor
@Observable
final class ExportModel {
    enum Content: Equatable {
        case list, everything
    }

    enum Step: Equatable {
        case asking, exporting, done
    }

    /// What macOS says Roster is trying to do when it asks for Touch ID.
    static let reason = "export a file that isn’t encrypted"
    private static let logger = Logger(subsystem: "io.github.drewsiegler.roster", category: "export")

    let content: Content
    /// The rows in the list, when it's a list.
    let count: Int
    private(set) var step = Step.asking
    /// Touch ID or the save panel is asking, or the file is being written.
    private(set) var isWorking = false
    private(set) var exported = 0
    var complaint: String?

    @ObservationIgnored private(set) var list: ListExport?
    /// Asking, building and writing. Tests wait for it.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(list: ListExport) {
        content = .list
        count = list.rows.count
        self.list = list
    }

    init() {
        content = .everything
        count = 0
    }

    var holdsRecords: Bool { list != nil }

    var title: String { content == .list ? "Export This List as CSV" : "Export Everything as JSON" }

    var type: UTType { content == .list ? .commaSeparatedText : .json }

    /// Never anything Drew typed: the panel's window can show up in a screen share.
    func fileName(on day: String) -> String { content == .list ? "Roster List \(day).csv" : "Roster \(day).json" }

    var contentsText: String {
        switch content {
        case .list:
            "The file will have the \(count.formatted()) \(count == 1 ? "record" : "records") in this list, with the columns that show, in their order."
        case .everything:
            "The file will have every record, the Archive too, with their links, log, stances, tags and your columns. Roster can’t read it back in. To move Roster to another Mac, use File → Export Encrypted Backup… instead."
        }
    }

    var doneText: String {
        content == .list ? "Exported \(exported.formatted()) \(exported == 1 ? "record" : "records")." : "Exported everything in Roster."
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
            Self.logger.notice("Exported \(self.content == .list ? "a list" : "everything", privacy: .public).")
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

    /// Lets go of the list's rows.
    func forget() { list = nil }

    /// Builds the file off the main thread.
    @concurrent static func data(
        _ list: ListExport?, fields: FieldRepository, stances: StanceRepository, exports: ExportRepository
    ) async -> Result<Data, any Error> {
        do {
            guard let list else { return .success(try exports.everything()) }
            return .success(try await ListExport.data(list, fields: fields, stances: stances))
        } catch {
            return .failure(error)
        }
    }
}

extension ExportModel: Equatable {
    nonisolated static func == (a: ExportModel, b: ExportModel) -> Bool { a === b }
}
