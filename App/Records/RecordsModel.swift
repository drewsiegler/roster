import Foundation
import Observation
import RosterKit

/// What the main window shows and what Drew is typing in it. It exists only while Roster is unlocked.
@MainActor
@Observable
final class RecordsModel {
    /// One line of the sidebar.
    enum Section: Hashable {
        case kind(RecordKind), archive, tag(String)

        /// Lists that share a sort order and columns. Every tag shares one.
        var list: String {
            switch self {
            case .kind(let kind): kind.rawValue
            case .archive: "archive"
            case .tag: "tag"
            }
        }
    }

    var section: Section = .kind(.person) {
        didSet { if section != oldValue { sectionChanged() } }
    }
    var query = RecordQuery(kind: .person) {
        didSet { if query != oldValue { queryChanged() } }
    }
    /// Record IDs.
    var selection: Set<String> = [] {
        didSet { if selection != oldValue { selectionChanged() } }
    }

    private(set) var rows: [RecordRow] = []
    /// The section `rows` came from, which trails `section` while a new list loads. Nil until the first one has.
    private(set) var rowsSection: Section?
    private(set) var counts: [RecordKind: Int] = [:]
    private(set) var tags: [TagUse] = []
    private(set) var levels: [RecordKind: [EngagementLevel]] = [:]
    /// The selected record, if exactly one is selected.
    private(set) var detail: Record?
    /// Goes up when the detail column should put the cursor in the name.
    private(set) var nameFocusRequests = 0
    /// True while the window asks what kind of record to add.
    var isPickingKind = false
    /// Something that went wrong, in words for Drew.
    var problem: String?

    private struct DraftKey: Hashable {
        var recordID: String
        /// Nil for the notes.
        var field: RecordField?
    }

    /// What's been typed but not saved.
    private var drafts: [DraftKey: String] = [:]

    @ObservationIgnored private let database: AppDatabase
    @ObservationIgnored private let records: RecordRepository
    @ObservationIgnored private var sorts: [String: RecordSort] = [:]
    @ObservationIgnored private var newRecordID: String?
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var rowsTask: Task<Void, Never>?
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private var notesTask: Task<Void, Never>?
    @ObservationIgnored private var sidebarTasks: [Task<Void, Never>] = []

    init(database: AppDatabase) {
        self.database = database
        records = RecordRepository(database)
        attempt(Problem.reading) {
            for kind in [RecordKind.person, .org] { levels[kind] = try records.engagementLevels(for: kind) }
        }
        observeRows()
        sidebarTasks = [
            follow(records.observeCounts()) { $0.counts = $1 },
            follow(TagRepository(database).observeTags()) { $0.tags = $1 },
        ]
    }

    /// Saves what's being typed, then lets go of everything. Call this before the database closes.
    func close() {
        guard !isClosed else { return }
        saveDrafts()
        isClosed = true
        for task in [rowsTask, detailTask, notesTask].compactMap(\.self) + sidebarTasks { task.cancel() }
        drafts = [:]
        selection = []
        detail = nil
        query = RecordQuery()
        rows = []
        rowsSection = nil
        counts = [:]
        tags = []
        problem = nil
        isPickingKind = false
    }

    // MARK: Moving around

    var sort: RecordSort {
        get { query.sort }
        set { query.sort = newValue }
    }

    private func sectionChanged() {
        guard !isClosed else { return }
        selection = []
        let sort = sorts[section.list] ?? RecordSort()
        query = switch section {
        case .kind(let kind): RecordQuery(kind: kind, sort: sort)
        case .archive: RecordQuery(scope: .archivedOnly, sort: sort)
        case .tag(let id): RecordQuery(tagID: id, sort: sort)
        }
    }

    private func queryChanged() {
        guard !isClosed else { return }
        sorts[section.list] = query.sort
        observeRows()
    }

    private func observeRows() {
        rowsTask?.cancel()
        let section = section
        var isFirst = true
        rowsTask = follow(records.observeRows(query)) { model, rows in
            model.rows = rows
            model.rowsSection = section
            // Only a new list drops what it isn't showing. An edit that takes a record out of a search leaves it open.
            if isFirst { model.selection.formIntersection(Set(rows.map(\.id) + [model.newRecordID].compactMap(\.self))) }
            isFirst = false
        }
    }

    private func selectionChanged() {
        guard !isClosed else { return }
        saveDrafts()
        if let newRecordID, !selection.contains(newRecordID) { self.newRecordID = nil }
        detailTask?.cancel()
        reloadDetail()
        guard let detail else { return }
        // The stream only says that something changed. Reading again means an older value can't overwrite a newer one.
        detailTask = follow(records.observeRecord(id: detail.id)) { model, _ in model.reloadDetail() }
    }

    private func reloadDetail() {
        let id = selection.count == 1 ? selection.first : nil
        attempt(Problem.reading) {
            let record = try id.flatMap { try records.record(id: $0) }
            if record != detail { detail = record }
        }
    }

    // MARK: Changing records

    /// - Parameter kind: Nil for the kind the window is showing.
    func newRecord(_ kind: RecordKind? = nil) {
        guard !isClosed else { return }
        saveDrafts()
        let current: RecordKind? = if case .kind(let current) = section { current } else { nil }
        let kind = kind ?? current ?? .person
        attempt(Problem.saving) {
            let record = try records.create(kind, name: "New \(kind.singular)")
            section = .kind(kind)
            // Anything that filters the list would hide it.
            query = RecordQuery(kind: kind, sort: query.sort)
            newRecordID = record.id
            selection = [record.id]
            nameFocusRequests += 1
        }
    }

    /// True until something else is selected.
    func isNewRecord(_ id: String) -> Bool { id == newRecordID }

    func edit(_ field: RecordField, to value: String?, for ids: [String]) {
        guard !isClosed else { return }
        attempt(Problem.saving) { try records.setText(value, of: field, for: ids) }
        reloadDetail()
    }

    func setEngagement(_ rank: Int?, for ids: [String]) {
        guard !isClosed else { return }
        attempt(Problem.saving) { try records.setEngagement(rank, for: ids) }
        reloadDetail()
    }

    // MARK: Typing in the detail column

    func text(of field: RecordField) -> String {
        guard let detail else { return "" }
        return drafts[DraftKey(recordID: detail.id, field: field)] ?? detail.row[field] ?? ""
    }

    /// Keeps what's typed in a field until `saveDrafts()`.
    func type(_ text: String, in field: RecordField) {
        guard !isClosed, let detail else { return }
        drafts[DraftKey(recordID: detail.id, field: field)] = text == detail.row[field] ?? "" ? nil : text
    }

    var notes: String {
        guard let detail else { return "" }
        return drafts[DraftKey(recordID: detail.id)] ?? detail.notes
    }

    /// Saves the notes half a second after the last keystroke.
    func draftNotes(_ text: String) {
        guard !isClosed, let detail else { return }
        drafts[DraftKey(recordID: detail.id)] = text == detail.notes ? nil : text
        notesTask?.cancel()
        notesTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.save { $0.field == nil } }
        }
    }

    func saveDrafts() {
        save { _ in true }
    }

    private func save(where isIncluded: (DraftKey) -> Bool) {
        guard !isClosed else { return }
        let saving = drafts.filter { isIncluded($0.key) }
        guard !saving.isEmpty else { return }
        for (key, text) in saving {
            // If it can't be saved, it stays on screen and the next save tries again.
            attempt(Problem.saving) {
                do {
                    if let field = key.field {
                        try records.setText(text, of: field, for: [key.recordID])
                    } else {
                        try records.setNotes(text, for: key.recordID)
                    }
                } catch RecordError.emptyName {
                    // A record has to have a name, so it keeps the one it had.
                }
                drafts[key] = nil
            }
        }
        reloadDetail()
    }

    // MARK: Helpers

    private enum Problem {
        static let saving = "Roster couldn't save that change. Check that your Mac has free space, then try again."
        static let reading = "Roster couldn't read your records. Lock Roster, then unlock it and try again."
    }

    private func attempt(_ message: String, _ work: () throws -> Void) {
        do { try work() } catch { problem = message }
    }

    /// Passes on each value until the task is cancelled or the database closes. It doesn't keep the model alive.
    private func follow<Value: Sendable>(
        _ stream: AsyncThrowingStream<Value, any Error>, _ receive: @escaping (RecordsModel, Value) -> Void
    ) -> Task<Void, Never> {
        Task { [weak self] in
            do {
                for try await value in stream {
                    guard let self, !Task.isCancelled else { return }
                    receive(self, value)
                }
            } catch {
                self?.problem = Problem.reading
            }
        }
    }

    #if DEBUG
    /// Adds fake records without holding up the window.
    func generateSampleRecords(count: Int) async {
        let database = database
        do {
            try await Task.detached { try SampleData.generate(count: count, into: database) }.value
        } catch {
            problem = Problem.saving
        }
    }

    func rebuildSearchIndex() {
        attempt(Problem.saving) { try database.rebuildSearchIndex() }
    }
    #endif
}
