import Foundation
import Observation
import RosterKit

/// One import, from matching the columns or choosing how to link companies, to the end. It holds the file's rows or
/// cards, so it forgets them when it closes.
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
    /// Whether the file's first row says what the columns are. If not, it's imported like the others.
    var hasHeadings: Bool {
        didSet { if hasHeadings != oldValue { readFirstRow() } }
    }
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

    /// Contact cards, which need no matching: each card says what it is.
    let isCards: Bool
    private(set) var fileCount = 1
    /// Cards that can't be read, which are left out.
    private(set) var damaged = 0
    /// How people on the cards are linked to their companies. None if every way is hidden.
    var orgLabel: LinkLabel?
    let orgLabels: [LinkLabel]
    /// What was added, by kind, in the order of `RecordKind`.
    private(set) var addedByKind: [(kind: RecordKind, count: Int)] = []
    /// The kind most of the added look-alikes are, for Find Duplicates.
    private(set) var lookalikeKind = RecordKind.person

    /// Without the headings.
    @ObservationIgnored private var rows: [[String]]
    @ObservationIgnored private var firstRow: [String]
    @ObservationIgnored private var cards: [ImportedRecord] = []
    @ObservationIgnored private let imports: ImportRepository
    @ObservationIgnored private let fields: [CustomField]
    @ObservationIgnored private let types: [LinkType]
    /// A new one for every try at saving.
    @ObservationIgnored private var stop = StopFlag()
    /// Saving. Tests wait for it.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(kind: RecordKind, rows: [[String]], imports: ImportRepository, fields: [CustomField], types: [LinkType]) {
        self.kind = kind
        // One row is all there is to import, whatever's in it.
        let first = rows.first ?? [], isHeadings = rows.count > 1 && HeadingRow.isLikely(first, fields: fields.filter { $0.kind == kind })
        firstRow = first
        hasHeadings = isHeadings
        headings = isHeadings ? first : first.map { _ in "" }
        self.rows = isHeadings ? Array(rows.dropFirst()) : rows
        samples = []
        self.imports = imports
        self.fields = fields
        self.types = types
        isCards = false
        orgLabels = []
        readColumns()
    }

    /// - Parameter orgLabel: What the cards were read with.
    init(cards: ContactCards.Cards, files: Int, orgLabel: LinkLabel?, imports: ImportRepository, fields: [CustomField], types: [LinkType]) {
        kind = .person
        headings = []
        samples = []
        rows = []
        firstRow = []
        hasHeadings = false
        self.cards = cards.records
        damaged = cards.damaged
        fileCount = files
        self.orgLabel = orgLabel
        self.imports = imports
        self.fields = fields
        self.types = types
        isCards = true
        orgLabels = LinkType.labels(in: types, from: [.person], to: .org)
    }

    /// "Works at", or else the first way there is.
    static func orgLabel(in types: [LinkType]) -> LinkLabel? {
        let labels = LinkType.labels(in: types, from: [.person], to: .org)
        return labels.first { $0.typeID == BuiltInLinkType.worksAt.id && $0.isForward } ?? labels.first
    }

    /// Not counting the headings.
    var rowCount: Int { isCards ? cards.count : rows.count }

    private var file: String { fileCount == 1 ? "file" : "files" }

    /// What the first step says about the cards.
    var cardsText: String {
        var parts = ["The \(file) \(fileCount == 1 ? "has" : "have") \(rowCount.formatted()) \(rowCount == 1 ? "card" : "cards")."]
        if damaged > 0 {
            parts.append(damaged == 1 ? "1 card is damaged, so it’s left out." : "\(damaged.formatted()) cards are damaged, so they’re left out.")
        }
        parts.append("Nothing is saved until you import.")
        return parts.joined(separator: " ")
    }

    /// What each column can become, for this kind of record.
    var choices: [(value: ImportTarget, name: String)] { ImportTarget.choices(for: kind, fields: fields, types: types) }

    /// A column with no heading is called by its place.
    func columnName(_ index: Int) -> String {
        let heading = index < headings.count ? headings[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return heading.isEmpty ? "Column \(index + 1)" : heading
    }

    /// A file with one row has nothing but that row to import.
    var canHaveHeadings: Bool { hasHeadings || rows.count > 1 }

    /// Moves the first row to the headings or back to the rows.
    private func readFirstRow() {
        // Locking may have emptied everything already.
        guard step == .matching, !firstRow.isEmpty else { return }
        if hasHeadings {
            rows.removeFirst()
            headings = firstRow
        } else {
            rows.insert(firstRow, at: 0)
            headings = firstRow.map { _ in "" }
        }
        complaint = nil
        readColumns()
    }

    private func readColumns() {
        samples = headings.indices.map { index in rows.lazy.map { index < $0.count ? $0[index] : "" }.first { !$0.isEmpty } ?? "" }
        guess()
    }

    private func guess() {
        targets = (try? imports.guess(headings, rows: rows, for: kind)) ?? headings.map { _ in .ignore }
    }

    // MARK: The rows

    /// From matching the columns to the rows, which are compared with Roster's records off the main thread.
    func showPreview() async {
        guard step == .matching, !isWorking else { return }
        let names: Set<ImportTarget> = [.field(.name), .firstName, .lastName, .field(.email)]
        guard isCards || targets.contains(where: names.contains) else {
            complaint = "Choose which column has the names."
            return
        }
        complaint = nil
        isWorking = true
        defer { isWorking = false }
        let columns = ImportColumns(kind: kind, headings: headings, targets: targets), label = orgLabel
        let result = isCards ? await Self.preview(imports, cards, label) : await Self.preview(imports, columns, rows)
        // Locking forgets the rows while this waits. The rows shown have to follow the choices as they are now.
        let isCurrent = isCards ? !cards.isEmpty && orgLabel == label : !rows.isEmpty && ImportColumns(kind: kind, headings: headings, targets: targets) == columns
        guard isCurrent else { return }
        guard let preview = try? result.get() else {
            complaint = "Roster couldn’t compare the \(isCards ? "cards" : "rows") with your records. Close this and try again."
            return
        }
        guard !preview.rows.isEmpty else {
            complaint = isCards ? "None of the cards has a name or an email, so there’s nothing to import. Choose a different file." : "None of the rows has a name or an email. Choose which column has the names."
            return
        }
        self.preview = preview
        selection = preview.rows.first.map { [$0.id] } ?? []
        step = .previewing
    }

    @concurrent private static func preview(_ imports: ImportRepository, _ columns: ImportColumns, _ rows: [[String]]) async -> Result<ImportPreview, any Error> {
        Result { try imports.preview(columns.records(from: rows), newColumns: columns.newColumns) }
    }

    /// With every company linked the way Drew chose.
    @concurrent private static func preview(_ imports: ImportRepository, _ cards: [ImportedRecord], _ label: LinkLabel?) async -> Result<ImportPreview, any Error> {
        var cards = cards
        if let label {
            for index in cards.indices where !cards[index].links.isEmpty {
                for link in cards[index].links.indices { cards[index].links[link].label = label }
            }
        }
        return Result { try imports.preview(cards) }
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
        return like.isInFile ? "Looks like \(like.name), earlier in the \(file) (\(reason))" : "Looks like \(like.name) (\(reason))"
    }

    /// What the preview found, in a few sentences.
    var summary: String {
        let noun = isCards ? (preview.rows.count == 1 ? "card" : "cards") : (preview.rows.count == 1 ? "row" : "rows")
        var parts = ["\(preview.rows.count.formatted()) \(noun)."]
        if preview.lookalikes > 0 {
            let (verb, pronoun) = preview.lookalikes == 1 ? ("looks", "it’s") : ("look", "they’re")
            parts.append("\(preview.lookalikes.formatted()) \(verb) like someone in Roster or earlier in the \(file), and \(pronoun) listed first. Nothing is merged: you can merge them afterward.")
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
                let saved = preview.rows.filter { !$0.isSkipped }, alike = saved.filter { $0.looksLike != nil }
                addedLookalikes = alike.count
                addedByKind = RecordKind.allCases.map { kind in (kind, saved.count { $0.record.kind == kind }) }.filter { $0.count > 0 }
                let most = RecordKind.allCases.map { kind in alike.count { $0.record.kind == kind } }.max() ?? 0
                lookalikeKind = most == 0 ? kind : RecordKind.allCases.first { kind in alike.count { $0.record.kind == kind } == most } ?? kind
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

    /// What the Import button says.
    var importTitle: String {
        let count = preview.toCreate
        let noun = isCards ? (count == 1 ? "Card" : "Cards") : (count == 1 ? kind.singular : kind.plural)
        return "Import \(count.formatted()) \(noun)"
    }

    /// What was added, like "Added 2 people and 1 org."
    var addedText: String {
        let parts = addedByKind.map { "\($0.count.formatted()) \(($0.count == 1 ? $0.kind.singular : $0.kind.plural).lowercased())" }
        let list = parts.count < 3 ? parts.joined(separator: " and ") : parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "")
        return "Added \(list.isEmpty ? "nothing" : list)."
    }

    var unencryptedText: String {
        fileCount == 1 ? "The file you imported isn’t encrypted." : "The files you imported aren’t encrypted."
    }

    /// Stops saving, which saves nothing.
    func stopSaving() { stop.set() }

    /// Stops saving and lets go of the file's rows.
    func forget() {
        stop.set()
        rows = []
        firstRow = []
        cards = []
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
