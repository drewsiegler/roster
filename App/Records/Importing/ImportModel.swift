import Foundation
import Observation
import RosterKit

/// One import, from matching the columns to the end. It holds the file's rows, so it forgets them when it closes.
@MainActor
@Observable
final class ImportModel {
    enum Step: Equatable {
        case matching, previewing, importing, done
    }

    private(set) var step = Step.matching
    var kind: RecordKind {
        didSet { if kind != oldValue { guess() } }
    }
    private(set) var headings: [String]
    /// The first value in each column, to show what's in it.
    private(set) var samples: [String]
    var targets: [ImportTarget] = []
    var preview = ImportPreview()
    /// Given to every record it makes.
    var tag = ""
    /// The rows of the preview that are selected, by their place in the file.
    var selection: Set<Int> = []
    private(set) var progress = 0.0
    private(set) var added = 0
    /// How many of those look like someone.
    private(set) var addedLookalikes = 0
    var complaint: String?
    private(set) var isWorking = false

    /// Without the headings.
    @ObservationIgnored private var rows: [[String]]
    @ObservationIgnored private let imports: ImportRepository
    @ObservationIgnored private let fields: [CustomField]
    @ObservationIgnored private let types: [LinkType]
    /// A new one for every try at saving.
    @ObservationIgnored private var stop = StopFlag()
    /// Saving. Tests wait for it.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(kind: RecordKind, rows: [[String]], imports: ImportRepository, fields: [CustomField], types: [LinkType]) {
        let headings = rows.first ?? [], body = Array(rows.dropFirst())
        self.kind = kind
        self.headings = headings
        self.rows = body
        samples = headings.indices.map { index in body.lazy.map { index < $0.count ? $0[index] : "" }.first { !$0.isEmpty } ?? "" }
        self.imports = imports
        self.fields = fields
        self.types = types
        guess()
    }

    /// Not counting the headings.
    var rowCount: Int { rows.count }

    /// What each column can become, for this kind of record.
    var choices: [(value: ImportTarget, name: String)] { ImportTarget.choices(for: kind, fields: fields, types: types) }

    /// A column with no heading is called by its place.
    func columnName(_ index: Int) -> String {
        let heading = index < headings.count ? headings[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return heading.isEmpty ? "Column \(index + 1)" : heading
    }

    private func guess() {
        targets = (try? imports.guess(headings, rows: rows, for: kind)) ?? headings.map { _ in .ignore }
    }

    // MARK: The rows

    /// From matching the columns to the rows, which are compared with Roster's records off the main thread.
    func showPreview() async {
        guard step == .matching, !isWorking else { return }
        let names: Set<ImportTarget> = [.field(.name), .firstName, .lastName, .field(.email)]
        guard targets.contains(where: names.contains) else {
            complaint = "Choose which column has the names."
            return
        }
        complaint = nil
        isWorking = true
        defer { isWorking = false }
        let columns = ImportColumns(kind: kind, headings: headings, targets: targets)
        let result = await Self.preview(imports, columns, rows)
        // Locking forgets the rows while this waits. The rows shown have to follow the columns as they are now.
        guard !rows.isEmpty, ImportColumns(kind: kind, headings: headings, targets: targets) == columns else { return }
        guard let preview = try? result.get() else {
            complaint = "Roster couldn’t compare the rows with your records. Close this and try again."
            return
        }
        guard !preview.rows.isEmpty else {
            complaint = "None of the rows has a name or an email. Choose which column has the names."
            return
        }
        self.preview = preview
        selection = preview.rows.first.map { [$0.id] } ?? []
        step = .previewing
    }

    @concurrent private static func preview(_ imports: ImportRepository, _ columns: ImportColumns, _ rows: [[String]]) async -> Result<ImportPreview, any Error> {
        Result { try imports.preview(columns.records(from: rows), newColumns: columns.newColumns) }
    }

    func back() {
        guard step == .previewing else { return }
        complaint = nil
        step = .matching
    }

    /// Turns the selected rows from Create to Skip, or back if they're all skipped.
    func toggleSelected() {
        guard step == .previewing else { return }
        let indices = preview.rows.indices.filter { selection.contains(preview.rows[$0].id) }
        let skip = !indices.allSatisfy { preview.rows[$0].isSkipped }
        for index in indices { preview.rows[index].isSkipped = skip }
    }

    func skipLookalikes() {
        guard step == .previewing else { return }
        preview.skipLookalikes()
    }

    /// Linked names that more than one record has, so Drew chooses which.
    var ambiguousNames: [ImportPreview.LinkedName] {
        preview.ambiguous.keys.sorted { ($0.name, $0.kind.rawValue) < ($1.name, $1.kind.rawValue) }
    }

    func lookalikeText(of row: ImportPreview.Row) -> String? {
        guard let like = row.looksLike else { return nil }
        let reason = like.reason.title.lowercased()
        return like.isInFile ? "Looks like \(like.name), earlier in the file (\(reason))" : "Looks like \(like.name) (\(reason))"
    }

    /// What the preview found, in a few sentences.
    var summary: String {
        var parts = ["\(preview.rows.count.formatted()) \(preview.rows.count == 1 ? "row" : "rows")."]
        if preview.lookalikes > 0 {
            let (verb, pronoun) = preview.lookalikes == 1 ? ("looks", "it’s") : ("look", "they’re")
            parts.append("\(preview.lookalikes.formatted()) \(verb) like someone in Roster or earlier in the file, and \(pronoun) listed first. Nothing is merged: you can merge them afterwards.")
        }
        if preview.skipped > 0 { parts.append("\(preview.skipped.formatted()) with no name or email \(preview.skipped == 1 ? "is" : "are") left out.") }
        if preview.unfitting > 0 {
            parts.append("\(preview.unfitting.formatted()) \(preview.unfitting == 1 ? "value doesn’t" : "values don’t") fit their column, so they go in the notes.")
        }
        if !preview.newColumns.isEmpty {
            parts.append("New columns: \(preview.newColumns.map(\.name).formatted()).")
        }
        return parts.joined(separator: " ")
    }

    // MARK: Saving

    /// Saves off the main thread and follows how far along it is.
    ///
    /// - Parameter finish: Gets what undoes it, once it's saved.
    func save(then finish: @escaping @MainActor (RowsChange) -> Void) {
        guard step == .previewing else { return }
        complaint = nil
        step = .importing
        progress = 0
        stop = StopFlag()
        let (stream, continuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        let (imports, preview, tag, stop) = (imports, preview, tag, stop)
        work = Task {
            let following = Task { for await part in stream { progress = part } }
            defer { following.cancel() }
            let result = await Self.save(imports, preview, tag: tag, stop: stop, progress: continuation)
            continuation.finish()
            switch result {
            case .success(let undo):
                added = preview.toCreate
                addedLookalikes = preview.rows.count { !$0.isSkipped && $0.looksLike != nil }
                step = .done
                finish(undo)
            case .failure(let error):
                step = .previewing
                if !(error is CancellationError) { complaint = "Roster couldn’t import the rows, so nothing was saved. Check that your Mac has free space, then try again." }
            }
        }
    }

    @concurrent private static func save(
        _ imports: ImportRepository, _ preview: ImportPreview, tag: String, stop: StopFlag, progress: AsyncStream<Double>.Continuation
    ) async -> Result<RowsChange, any Error> {
        Result {
            try imports.run(preview, tag: tag.isEmpty ? nil : tag) { part in
                if stop.isSet { throw CancellationError() }
                progress.yield(part)
            }
        }
    }

    /// Stops saving, which saves nothing.
    func stopSaving() { stop.set() }

    /// Stops saving and lets go of the file's rows.
    func forget() {
        stop.set()
        rows = []
        headings = []
        samples = []
        targets = []
        preview = ImportPreview()
        selection = []
        tag = ""
    }
}

extension ImportModel: Equatable {
    nonisolated static func == (a: ImportModel, b: ImportModel) -> Bool { a === b }
}
