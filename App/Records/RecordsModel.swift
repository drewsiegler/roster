import AppKit
import Observation
import RosterKit
import UniformTypeIdentifiers

/// What the main window shows and what Drew is typing in it. It exists only while Roster is unlocked.
@MainActor
@Observable
final class RecordsModel {
    /// One line of the sidebar, or an issue's Spectrum, which is opened from the issue.
    enum Section: Hashable {
        case kind(RecordKind), followUps, goingCold, recent, archive, tag(String), spectrum(String)

        /// Lists that share a sort order and columns. Every tag shares one.
        var list: String {
            switch self {
            case .kind(let kind): kind.rawValue
            case .followUps: "followUps"
            case .goingCold: "goingCold"
            case .recent: "recent"
            case .archive: "archive"
            case .tag: "tag"
            case .spectrum: "spectrum"
            }
        }
    }

    var section: Section = .kind(.person) {
        didSet { if section != oldValue { sectionChanged() } }
    }
    var query = RecordQuery(kind: .person) {
        didSet { if query != oldValue { queryChanged() } }
    }
    /// What's in the search field. `query` gets it once Drew stops typing for a moment.
    var searchText = "" {
        didSet { if searchText != oldValue { searchTextChanged() } }
    }
    /// Goes up each time Drew asks for the search field.
    var searchRequests = 0
    /// Record IDs.
    var selection: Set<String> = [] {
        didSet { if selection != oldValue { selectionChanged() } }
    }

    private(set) var rows: [RecordRow] = []
    /// The section `rows` came from, which trails `section` while a new list loads. Nil until the first one has.
    private(set) var rowsSection: Section?
    /// What the rows were found with.
    private(set) var rowsQuery = RecordQuery()
    private(set) var counts: [RecordKind: Int] = [:]
    private(set) var overdueCount = 0
    private(set) var tags: [TagUse] = []
    private(set) var levels: [RecordKind: [EngagementLevel]] = [:]
    /// The columns Drew added, for every kind.
    private(set) var fields: [CustomField] = []
    /// What's in the ones that show, by column ID and then by record ID.
    private(set) var values: [String: [String: String]] = [:]
    /// What the open record has in all of them, by column ID.
    private(set) var detailValues: [String: String] = [:]
    /// Every issue in name order, with the ones in the Archive.
    private(set) var issues: [RecordMatch] = []
    /// What's in the stance columns that show, by issue ID and then by record ID.
    private(set) var stanceLevels: [String: [String: StanceLevel]] = [:]
    /// The open record's, newest first.
    private(set) var stances: [Stance] = []
    /// How many people and orgs stand where on the open issue. Nil is Unknown. Nothing until they've been counted.
    private(set) var stanceCounts: [StanceLevel?: Int]?
    /// The issue a stance was last set on.
    @ObservationIgnored var lastIssueID: String?
    /// The current list's columns and sort order.
    private(set) var layout = TableLayout(columns: [])
    /// Goes up when another list's layout changes.
    private var otherLayoutChanges = 0
    /// The selected record, if exactly one is selected.
    private(set) var detail: Record?
    /// The open record's links.
    private(set) var links: [RecordLink] = []
    /// The open record's notes in Drew's wiki.
    private(set) var linkedNotes: [LinkedNote] = []
    /// Notes that were linked and aren't in the vault anymore. Nil if the vault can't be looked in.
    var missingNotes: Set<WikiNote>?
    var isCheckingNotes = false
    @ObservationIgnored var noteCheck: Task<Void, Never>?
    /// What's logged about the open record, newest first.
    private(set) var activity: [Interaction] = []
    /// The day it is here, like `2026-12-19`.
    private(set) var today: String
    /// Who shows up in Going Cold, from Settings.
    var goingCold: GoingCold {
        didSet { if goingCold != oldValue { query = upToDate(query) } }
    }
    var history = History()
    /// A record that was just added, until the table starts editing its name.
    var recordToName: String?
    /// A column that was just added, until the table has scrolled to it.
    var columnToReveal: ColumnID?
    /// What the window is asking.
    var sheet: Sheet? {
        didSet { if let oldValue, sheet != oldValue { sheetClosed(oldValue) } }
    }
    /// Something that went wrong, in words for Drew.
    var problem: String?

    private struct DraftKey: Hashable {
        var recordID: String
        /// Nil for the notes.
        var column: ColumnID?
    }

    /// What's been typed but not saved.
    private var drafts: [DraftKey: String] = [:]

    /// The window's, so record changes and typing in the notes undo in the order Drew made them. It holds names and
    /// numbers, and the recovery key was typed in the same window, so it starts empty and `close()` empties it.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet {
            guard undoManager !== oldValue else { return }
            oldValue?.removeAllActions()
            undoManager?.removeAllActions()
        }
    }

    @ObservationIgnored private let database: AppDatabase
    /// Different for every unlock and every restore.
    @ObservationIgnored let id = UUID()
    @ObservationIgnored let records: RecordRepository
    @ObservationIgnored let linkRepository: LinkRepository
    @ObservationIgnored let wikiRepository: WikiRepository
    @ObservationIgnored let interactions: InteractionRepository
    @ObservationIgnored let logDrafts: DraftRepository
    @ObservationIgnored let fieldRepository: FieldRepository
    @ObservationIgnored let stanceRepository: StanceRepository
    @ObservationIgnored let merges: MergeRepository
    @ObservationIgnored let imports: ImportRepository
    @ObservationIgnored let exports: ExportRepository
    /// Makes today's backup before an import. `AppModel` sets it.
    @ObservationIgnored var backUp: () throws -> Void = {}
    /// Asks for Touch ID before an export, with what macOS shows as the reason. `AppModel` sets it.
    @ObservationIgnored var confirmPresence: (String) async -> Bool = { _ in false }
    /// Asks where to save an export, with a name for the file. `AppModel` sets it.
    @ObservationIgnored var chooseExportFile: (String, UTType) async -> URL? = { _, _ in nil }
    /// Drew's Obsidian vault. `AppModel` sets it.
    @ObservationIgnored var wiki: WikiVault? {
        didSet {
            wiki?.onChange = { [weak self] in self?.checkNotes() }
            checkNotes()
        }
    }
    /// Asks for the vault's folder. `AppModel` sets it.
    @ObservationIgnored var chooseWiki: () async -> URL? = { nil }
    /// Opens a note's address, and says whether anything could. `AppModel` sets it, so tests never open Obsidian.
    @ObservationIgnored var openURL: (URL) -> Bool = { _ in false }
    /// For Settings.
    @ObservationIgnored let columnSettings = ColumnsModel()
    @ObservationIgnored let linkTypes: LinkTypesModel
    @ObservationIgnored let ladders: LaddersModel
    /// Saves a Going Cold level that moved along with its ladder.
    @ObservationIgnored var onGoingColdChange: (GoingCold) -> Void = { _ in }
    @ObservationIgnored private let tagRepository: TagRepository
    @ObservationIgnored private let layouts: LayoutRepository
    @ObservationIgnored private var unsavedLayout: (list: String, layout: TableLayout)?
    @ObservationIgnored private var layoutTask: Task<Void, Never>?
    @ObservationIgnored private var newRecord: Record?
    /// Records that undo brought back, until the table has their rows.
    @ObservationIgnored private var undone: Set<String> = []
    /// The selected record and its notes, as they were when it was selected or last undone.
    @ObservationIgnored private var notesToUndo: (id: String, notes: String)?
    @ObservationIgnored private(set) var isClosed = false
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var rowsTask: Task<Void, Never>?
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private var linksTask: Task<Void, Never>?
    @ObservationIgnored private var linkedNotesTask: Task<Void, Never>?
    /// For the open record's stances.
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    /// For the open issue's counts.
    @ObservationIgnored private var countsTask: Task<Void, Never>?
    @ObservationIgnored private var notesTask: Task<Void, Never>?
    @ObservationIgnored private var valuesTask: Task<Void, Never>?
    /// The IDs of Drew's columns that `values` has.
    @ObservationIgnored private var shownFields: Set<String> = []
    @ObservationIgnored private var stancesTask: Task<Void, Never>?
    /// The issues that `stanceLevels` has.
    @ObservationIgnored private var shownIssues: Set<String> = []
    @ObservationIgnored private var overdueTask: Task<Void, Never>?
    /// For the sidebar's tags and counts, and for a new day.
    @ObservationIgnored private var otherTasks: [Task<Void, Never>] = []
    @ObservationIgnored private let now: () -> Date

    /// - Parameters:
    ///   - goingCold: From Settings.
    ///   - center: Says when a new day starts. Tests pass their own.
    ///   - now: Tests pass their own.
    init(
        database: AppDatabase, goingCold: GoingCold = GoingCold(), center: NotificationCenter = .default,
        now: @escaping () -> Date = { .now }
    ) {
        self.database = database
        self.goingCold = goingCold
        self.now = now
        today = Timestamp.day(from: now())
        records = RecordRepository(database)
        linkRepository = LinkRepository(database)
        wikiRepository = WikiRepository(database)
        interactions = InteractionRepository(database)
        logDrafts = DraftRepository(database)
        fieldRepository = FieldRepository(database)
        stanceRepository = StanceRepository(database)
        merges = MergeRepository(database)
        imports = ImportRepository(database)
        exports = ExportRepository(database)
        linkTypes = LinkTypesModel(linkRepository)
        ladders = LaddersModel(LadderRepository(database))
        tagRepository = TagRepository(database)
        layouts = LayoutRepository(database)
        loadFields()
        attempt(Problem.reading) { issues = try stanceRepository.issues() }
        loadLayout()
        loadLevels()
        ladders.onChange = { [weak self] in self?.laddersChanged($0) }
        query = plainQuery
        observeRows()
        countOverdue()
        otherTasks = [
            follow(records.observeCounts()) { $0.counts = $1 },
            follow(tagRepository.observeTags()) { $0.tagsChanged($1) },
            follow(stanceRepository.observeIssues()) { $0.issuesChanged($1) },
        ]
        // If the Mac was asleep at midnight, the first comes when it wakes.
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            let changes = center.notifications(named: name).map { _ in }
            otherTasks.append(Task { [weak self] in for await _ in changes { self?.checkDay() } })
        }
        // Drew may have renamed a note in Obsidian just now.
        let returns = center.notifications(named: NSApplication.didBecomeActiveNotification).map { _ in }
        otherTasks.append(Task { [weak self] in for await _ in returns { self?.checkNotes() } })
        resumeLog()
    }

    /// Saves what's being typed, then lets go of everything. Call this before the database closes.
    func close() {
        guard !isClosed else { return }
        saveDrafts()
        saveLayout()
        keepLogDraft()
        ladders.close()
        isClosed = true
        for task in [searchTask, rowsTask, detailTask, linksTask, linkedNotesTask, noteCheck, historyTask, countsTask, notesTask, valuesTask, stancesTask, layoutTask, overdueTask].compactMap(\.self) + otherTasks { task.cancel() }
        undoManager = nil
        drafts = [:]
        newRecord = nil
        recordToName = nil
        notesToUndo = nil
        selection = []
        detail = nil
        links = []
        linkedNotes = []
        missingNotes = nil
        isCheckingNotes = false
        activity = []
        history = History()
        linkTypes.close()
        searchText = ""
        query = RecordQuery()
        rows = []
        rowsSection = nil
        rowsQuery = RecordQuery()
        counts = [:]
        overdueCount = 0
        tags = []
        levels = [:]
        fields = []
        values = [:]
        detailValues = [:]
        issues = []
        stances = []
        stanceLevels = [:]
        stanceCounts = nil
        lastIssueID = nil
        columnSettings.forget()
        problem = nil
        sheet = nil
    }

    /// Not every sheet hears that it closed, so this is what empties them. It waits until the sheet is out of sight, unless
    /// Roster is locking.
    private func sheetClosed(_ sheet: Sheet) {
        guard !isClosed else {
            sheet.list?.forget()
            return sheet.forget()
        }
        // Saved or thrown away, so it doesn't come back.
        if case .log(let logging) = sheet, logging.wasInterrupted { attempt(Problem.saving) { try logDrafts.clear() } }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            // Find Duplicates… comes back after a merge, so its list stays until both are closed.
            if self.sheet?.list !== sheet.list { sheet.list?.forget() }
            if case .duplicates = sheet { return }
            if self.sheet != sheet { sheet.forget() }
        }
    }

    // MARK: Moving around

    var sort: RecordSort {
        get { query.sort }
        set { query.sort = newValue }
    }

    private func sectionChanged() {
        guard !isClosed else { return }
        selection = []
        saveLayout()
        loadLayout()
        clearFilters()
    }

    /// The section's list with nothing filtered.
    private var plainQuery: RecordQuery {
        var plain = switch section {
        case .kind(let kind): RecordQuery(kind: kind)
        case .followUps, .goingCold, .recent, .spectrum: RecordQuery()
        case .archive: RecordQuery(scope: .archivedOnly)
        case .tag(let id): RecordQuery(tagID: id)
        }
        plain.sort = layout.sort
        return upToDate(plain)
    }

    /// The same list and filters, for today and the columns that show now.
    func upToDate(_ query: RecordQuery) -> RecordQuery {
        var query = query
        query.smartList = smartList
        if query.overdueOn != nil { query.overdueOn = today }
        query.needsLastContact = layout.columns.contains { $0.id == .field(.lastContact) && $0.isVisible }
        return query
    }

    private var smartList: SmartList? {
        func start(_ days: Int) -> String { Timestamp.startOfDay(days, daysBefore: Timestamp.date(fromDay: today) ?? now()) }
        return switch section {
        case .followUps: .followUps(today: today)
        case .goingCold: .goingCold(minimumRank: coldLevel?.rank ?? goingCold.minimumRank, since: start(goingCold.days))
        case .recent: .recent(since: start(Self.recentDays))
        case .spectrum(let id): .spectrum(issueID: id, today: today)
        case .kind, .archive, .tag: nil
        }
    }

    /// How far back Recently Touched goes.
    static let recentDays = 14

    /// The lowest level that can go cold. If the one in Settings is gone, it's the next one up, or the top one.
    var coldLevel: EngagementLevel? {
        let levels = levels[.person] ?? []
        return levels.first { $0.rank >= goingCold.minimumRank } ?? levels.last
    }

    private func loadLevels() {
        attempt(Problem.reading) {
            for kind in [RecordKind.person, .org] { levels[kind] = try records.engagementLevels(for: kind) }
        }
    }

    /// Catches up with a ladder that Drew changed in Settings.
    ///
    /// - Parameter change: Nil for a new name. Otherwise levels have new numbers, and so does everything that points to one.
    private func laddersChanged(_ change: LadderChange?) {
        guard !isClosed else { return }
        let coldRank = coldLevel?.rank
        loadLevels()
        guard let change else { return }
        // Their steps hold the old numbers, and so do the lists in these sheets.
        undoManager?.removeAllActions()
        switch sheet {
        case .setEngagement, .filter: sheet = nil
        default: break
        }
        // The list catches up by itself in a moment, but until then it would show the wrong levels.
        rows = rows.map { row in
            var row = row
            if row.kind == change.kind { row.engagementRank = change.rank(after: row.engagementRank) }
            return row
        }
        reloadDetail()
        func updated(_ query: RecordQuery) -> RecordQuery {
            var query = query
            if query.kind == change.kind { query.engagement = query.engagement.flatMap(change.filter) }
            return query
        }
        history.updateQueries(updated)
        if change.kind == .person, let coldRank {
            // If the level is gone, the next one up has its number now, unless it was the top one.
            goingCold.minimumRank = coldRank == change.removed
                ? min(coldRank, levels[.person]?.last?.rank ?? coldRank) : change.rank(after: coldRank) ?? coldRank
            onGoingColdChange(goingCold)
        }
        query = upToDate(updated(query))
    }

    /// Catches up with a new day, or with a new time zone, where a day starts at another time.
    private func checkDay() {
        guard !isClosed else { return }
        let day = Timestamp.day(from: now())
        if day != today {
            today = day
            countOverdue()
            countStances()
        }
        query = upToDate(query)
    }

    private func countOverdue() {
        overdueTask?.cancel()
        overdueTask = follow(records.observeOverdueCount(today: today)) { $0.overdueCount = $1 }
    }

    var hasFilters: Bool { !searchText.isEmpty || query != plainQuery }

    /// How many filters are on, not counting the search.
    var filterCount: Int {
        [query.kind != plainQuery.kind, query.tagID != plainQuery.tagID, query.engagement != nil, isOnlyOverdue, query.scope != plainQuery.scope].count(where: \.self)
            + query.fieldFilters.count + query.stanceFilters.count
    }

    /// True if a filter may be why nothing is showing.
    var hidesMatches: Bool {
        !query.searchText.isEmpty || query.kind != plainQuery.kind || query.tagID != plainQuery.tagID || query.engagement != nil || isOnlyOverdue
            || !query.fieldFilters.isEmpty || !query.stanceFilters.isEmpty
    }

    func clearFilters() {
        searchText = ""
        searchTask?.cancel()
        query = plainQuery
    }

    private func searchTextChanged() {
        searchTask?.cancel()
        guard !isClosed else { return }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if let self, !Task.isCancelled { query.searchText = searchText }
        }
    }

    private func queryChanged() {
        guard !isClosed else { return }
        // The table closes the open cell when a new list arrives.
        saveDrafts()
        if layout.sort != query.sort {
            layout.sort = query.sort
            layoutChanged()
        }
        observeRows()
    }

    private func observeRows() {
        rowsTask?.cancel()
        let section = section
        let query = query
        var isFirst = true
        rowsTask = follow(records.observeRows(query)) { model, rows in
            model.rows = rows
            model.rowsSection = section
            model.rowsQuery = query
            // Only a new list drops what it isn't showing. An edit that takes a record out of a search leaves it open.
            if isFirst { model.selection.formIntersection(Set(rows.map(\.id) + [model.newRecord?.id].compactMap(\.self))) }
            isFirst = false
            let undone = model.undone.intersection(rows.map(\.id))
            if !undone.isEmpty { model.selection = undone }
        }
    }

    private func selectionChanged() {
        guard !isClosed else { return }
        undone = []
        saveDrafts()
        registerUndoForNotes()
        if let newRecord, !selection.contains(newRecord.id) { self.newRecord = nil }
        detailTask?.cancel()
        linksTask?.cancel()
        linkedNotesTask?.cancel()
        historyTask?.cancel()
        reloadDetail()
        notesToUndo = detail.map { ($0.id, $0.notes) }
        countStances()
        guard let detail else { return }
        // The stream only says that something changed. Reading again means an older value can't overwrite a newer one.
        // This one also hears about the log.
        detailTask = follow(records.observeRecord(id: detail.id)) { model, _ in model.reloadDetail() }
        linksTask = follow(linkRepository.observeLinks(of: detail.id)) { model, _ in model.reloadDetail() }
        linkedNotesTask = follow(wikiRepository.observeLinks(of: detail.id)) { model, _ in model.reloadDetail() }
        historyTask = follow(stanceRepository.observeHistory(of: detail.id)) { model, _ in model.reloadDetail() }
    }

    private func countStances() {
        countsTask?.cancel()
        stanceCounts = nil
        guard let detail, detail.kind == .issue else { return }
        countsTask = follow(records.observeStanceCounts(on: detail.id, today: today)) { $0.stanceCounts = $1 }
    }

    private func reloadDetail() {
        let id = selection.count == 1 ? selection.first : nil
        attempt(Problem.reading) {
            let record = try id.flatMap { try records.record(id: $0) }
            if record != detail { detail = record }
            let links = try record.map { try linkRepository.links(of: $0.id) } ?? []
            if links != self.links { self.links = links }
            let notes = try record.map { try wikiRepository.links(of: $0.id) } ?? []
            if notes != linkedNotes {
                linkedNotes = notes
                checkNotes()
            }
            let activity = try record.map { try interactions.interactions(of: $0.id) } ?? []
            if activity != self.activity { self.activity = activity }
            let values = try record.map { try fieldRepository.values(ofRecord: $0.id) } ?? [:]
            if values != detailValues { detailValues = values }
            let stances = try record.map { try stanceRepository.history(of: $0.id) } ?? []
            if stances != self.stances { self.stances = stances }
            // The table's own values come a moment later, and until then a cell would show what it had before.
            guard let record else { return }
            for id in shownIssues where stanceLevels[id] != nil {
                let level = stances.first { $0.issue.id == id }?.level
                if stanceLevels[id]?[record.id] != level { stanceLevels[id]?[record.id] = level }
            }
            for id in shownFields where self.values[id] != nil && self.values[id]?[record.id] != values[id] { self.values[id]?[record.id] = values[id] }
        }
    }

    // MARK: Columns

    func setColumn(_ column: ColumnID, isVisible: Bool) {
        guard column != .field(.name) else { return }
        setShown(isVisible, column, in: &layout, of: section)
        layoutChanged()
        observeValues()
        var query = query
        query.sort = layout.sort
        self.query = upToDate(query)
    }

    /// Stance columns are in the layout only while they show. There would be one for every issue.
    private func setShown(_ isShown: Bool, _ column: ColumnID, in layout: inout TableLayout, of list: Section) {
        let index = layout.columns.firstIndex { $0.id == column }
        if let id = column.issueID {
            if !isShown, let index { layout.columns.remove(at: index) }
            guard isShown, index == nil, case .kind(let kind) = list, kind.hasStances, issue(id) != nil else {
                // There's no header left to sort it by another column.
                if !isShown, layout.sort.column == column { layout.sort = RecordSort() }
                return
            }
            layout.columns.append(.init(id: column, width: Section.stanceWidth, isVisible: true))
        } else if let index {
            layout.columns[index].isVisible = isShown
        }
    }

    /// - Parameter columns: The current list's columns, moved or resized. Which ones show doesn't change here.
    func arrange(_ columns: [TableLayout.Column]) {
        let hidden = Set(layout.columns.filter { !$0.isVisible }.map(\.id))
        let columns = columns.map { TableLayout.Column(id: $0.id, width: $0.width, isVisible: !hidden.contains($0.id)) }
        guard columns != layout.columns else { return }
        layout.columns = columns
        layoutChanged()
    }

    private func loadLayout() {
        var saved: TableLayout?
        attempt(Problem.reading) { saved = try layouts.layout(for: section.list) }
        layout = section.layout(saved: saved, fields: fields, issues: issues)
        observeValues()
    }

    /// Whether a column shows in the list of a kind, which may not be the one that's open.
    func isShown(_ column: ColumnID, in kind: RecordKind) -> Bool {
        let list = Section.kind(kind)
        // Read so that a view notices the next one.
        _ = otherLayoutChanges
        let layout = section == list ? layout : try? layouts.layout(for: list.list)
        return layout?.columns.contains { $0.id == column && $0.isVisible } ?? false
    }

    func setShown(_ isShown: Bool, _ column: ColumnID, in kind: RecordKind) {
        let list = Section.kind(kind)
        guard section != list else {
            setColumn(column, isVisible: isShown)
            // It goes last, which may be out of sight.
            if isShown, column.issueID != nil { columnToReveal = column }
            return
        }
        guard !isClosed else { return }
        attempt(Problem.saving) {
            var layout = list.layout(saved: try layouts.layout(for: list.list), fields: fields, issues: issues)
            setShown(isShown, column, in: &layout, of: list)
            try layouts.save(layout, for: list.list)
            otherLayoutChanges += 1
        }
    }

    private func loadFields() {
        attempt(Problem.reading) { fields = try fieldRepository.fields() }
    }

    /// Catches up with columns that were added, changed or deleted. Whatever points to a column or a choice that's gone
    /// lets go of it.
    func fieldsChanged() {
        guard !isClosed else { return }
        loadFields()
        columnsChanged()
        reloadDetail()
    }

    /// The same for issues, which have columns and filters too.
    private func issuesChanged(_ issues: [RecordMatch]) {
        let ids = Set(issues.map(\.id)), isOneGone = self.issues.contains { !ids.contains($0.id) }
        self.issues = issues
        if let id = spectrumIssueID, !ids.contains(id) { section = .kind(.issue) }
        if isOneGone { columnsChanged() }
    }

    /// After issues are merged, the columns, sorts and filters that used one of the others use the kept one. Layouts
    /// can't be undone, so undoing the merge leaves them this way.
    func issuesMerged(_ others: Set<String>, into kept: String) {
        guard !isClosed else { return }
        func replaced(_ column: ColumnID) -> ColumnID { column.issueID.map(others.contains) == true ? .stance(kept) : column }
        func fitted(_ layout: TableLayout) -> TableLayout {
            var layout = layout, seen: Set<ColumnID> = []
            layout.columns = layout.columns.compactMap { column in
                var column = column
                column.id = replaced(column.id)
                return seen.insert(column.id).inserted ? column : nil
            }
            layout.sort.column = replaced(layout.sort.column)
            return layout
        }
        for kind in RecordKind.allCases where kind.hasStances {
            let list = Section.kind(kind)
            if section == list {
                layout = fitted(layout)
                layoutChanged()
            } else {
                attempt(Problem.saving) {
                    guard let saved = try layouts.layout(for: list.list) else { return }
                    try layouts.save(fitted(saved), for: list.list)
                    otherLayoutChanges += 1
                }
            }
        }
        func updated(_ query: RecordQuery) -> RecordQuery {
            var query = query, seen: Set<String> = []
            query.stanceFilters = query.stanceFilters.compactMap { filter in
                var filter = filter
                if others.contains(filter.issueID) { filter.issueID = kept }
                return seen.insert(filter.issueID).inserted ? filter : nil
            }
            query.sort.column = replaced(query.sort.column)
            return query
        }
        history.updateQueries(updated)
        query = upToDate(updated(query))
        if let id = lastIssueID, others.contains(id) { lastIssueID = kept }
        observeValues()
    }

    private func columnsChanged() {
        drafts = drafts.filter { key, _ in key.column?.customID.map { field($0) != nil } ?? true }
        layout = section.layout(saved: layout, fields: fields, issues: issues)
        observeValues()
        // It may offer what's gone.
        if case .filter = sheet { sheet = nil }
        history.updateQueries(fitted)
        var query = fitted(query)
        query.sort = layout.sort
        self.query = upToDate(query)
    }

    private func fitted(_ query: RecordQuery) -> RecordQuery {
        var query = query
        query.fieldFilters = query.fieldFilters.compactMap { $0.fitted(to: fields) }
        query.stanceFilters.removeAll { issue($0.issueID) == nil }
        return query
    }

    /// Follows what's in the columns that show.
    private func observeValues() {
        observeStances()
        let shown = layout.columns.filter(\.isVisible).compactMap(\.id.customID)
        guard !isClosed, Set(shown) != shownFields else { return }
        shownFields = Set(shown)
        valuesTask?.cancel()
        values = values.filter { shownFields.contains($0.key) }
        valuesTask = shown.isEmpty ? nil : follow(fieldRepository.observeValues(of: shown)) { $0.values = $1 }
    }

    private func observeStances() {
        let shown = layout.columns.compactMap(\.id.issueID)
        guard !isClosed, Set(shown) != shownIssues else { return }
        shownIssues = Set(shown)
        stancesTask?.cancel()
        stanceLevels = stanceLevels.filter { shownIssues.contains($0.key) }
        stancesTask = shown.isEmpty ? nil : follow(stanceRepository.observeCurrent(on: shown)) { $0.stanceLevels = $1 }
    }

    /// Waits a moment before saving, because dragging a column's edge changes its width many times.
    private func layoutChanged() {
        guard !isClosed else { return }
        unsavedLayout = (section.list, layout)
        layoutTask?.cancel()
        layoutTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.saveLayout() }
        }
    }

    private func saveLayout() {
        guard !isClosed, let (list, layout) = unsavedLayout else { return }
        unsavedLayout = nil
        attempt(Problem.saving) { try layouts.save(layout, for: list) }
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
            // They would hide it.
            clearFilters()
            newRecord = record
            selection = [record.id]
            recordToName = record.id
        }
    }

    /// Takes back the record that was just added, unless something has been saved in it.
    func removeNewRecord() {
        guard !isClosed, let newRecord else { return }
        attempt(Problem.saving) {
            if try records.removeUntouched(newRecord) { selection.remove(newRecord.id) }
        }
    }

    func edit(_ field: RecordField, to value: String?, for ids: [String]) {
        change(field.changeName) {
            guard field == .followUpOn else { return try records.setText(value, of: field, for: ids) }
            // The note goes only when the day does.
            return if let value { try records.moveFollowUp(to: value, for: ids) } else { try records.setFollowUp(nil, for: ids) }
        }
    }

    func setEngagement(_ rank: Int?, for ids: [String]) {
        change("Engagement Change") { try records.setEngagement(rank, for: ids) }
    }


    // MARK: Tags

    /// - Parameter names: Separated by commas.
    func addTags(_ names: String, to ids: [String]) {
        let names = Tag.names(in: names)
        guard !names.isEmpty else { return }
        change("Add Tag") { try tagRepository.add(names, to: ids) }
    }

    /// - Returns: What's wrong with the name, or nil if the tag has it now.
    func renameTag(_ id: String, to name: String) -> String? {
        var complaint: String?
        change("Rename Tag") {
            do {
                return try tagRepository.rename(id, to: name)
            } catch TagError.nameTaken {
                complaint = "Another tag already has that name."
            } catch TagError.emptyName {
                complaint = "A tag needs a name."
            }
            return TagNameChange.none
        }
        return complaint
    }

    func deleteTag(_ id: String) {
        if section == .tag(id) { section = .kind(.person) }
        change("Delete Tag") { try tagRepository.delete(id) }
    }

    private func tagsChanged(_ tags: [TagUse]) {
        self.tags = tags
        guard let id = query.tagID, !tags.contains(where: { $0.id == id }) else { return }
        if section == .tag(id) { section = .kind(.person) } else { query.tagID = nil }
    }

    // MARK: Undo

    /// - Parameter name: What the Edit menu says after "Undo". The menu bar can't be hidden from a screen share, so this
    ///   never has anything from a record in it.
    /// - Parameter writesNotes: Whether it can change the notes that are open, like a merge does.
    func change(_ name: String, writesNotes: Bool = false, _ work: () throws -> any UndoableChange) {
        guard !isClosed else { return }
        undone = []
        // What's typed came first, so it has to be undone last.
        saveDrafts()
        if writesNotes { registerUndoForNotes() }
        attempt(Problem.saving) {
            let opposite = try work()
            registerUndo(name, for: opposite)
            if opposite is StanceChange { reloadSpectrum() }
        }
        reloadDetail()
        // Or what the change wrote would look like Drew's typing.
        if writesNotes { notesToUndo = detail.map { ($0.id, $0.notes) } }
    }

    /// What `change` does after its work, for a change that was made off the main thread.
    func registerChange(_ name: String, _ change: any UndoableChange) {
        guard !isClosed else { return }
        undone = []
        registerUndo(name, for: change)
        reloadDetail()
    }

    /// The list is read again a moment later, and until then a chip would jump back to where it was dragged from.
    private func reloadSpectrum() {
        guard let id = spectrumIssueID, rowsSection == section else { return }
        attempt(Problem.reading) {
            let current = try stanceRepository.current(on: id)
            rows = rows.map { row in
                var row = row
                row.stance = current[row.id]
                return row
            }
        }
    }

    private func registerUndo(_ name: String, for change: any UndoableChange) {
        guard !change.isEmpty else { return }
        registerUndo(name) { try change.applied(to: $0) }
    }

    private func registerUndo(_ name: String, _ work: @escaping (AppDatabase) throws -> any UndoableChange) {
        guard let undoManager else { return }
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { $0.undo(name, work) }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    /// Undoes or redoes. Whatever is registered while this runs becomes the opposite of it.
    private func undo(_ name: String, _ work: (AppDatabase) throws -> any UndoableChange) {
        guard !isClosed else { return }
        attempt(Problem.saving) {
            let opposite = try work(database)
            registerUndo(name, for: opposite)
            if opposite is StanceChange { reloadSpectrum() }
            // An import makes columns.
            if let rows = opposite as? RowsChange { catchUp(withColumns: rows.fieldIDs) }
            reloadDetail()
            notesToUndo = detail.map { ($0.id, $0.notes) }
            // These change several records at once, and Drew may be looking at one of them.
            if opposite is LinkChange || opposite is LogChange || opposite is StanceChange, !selection.isDisjoint(with: opposite.recordIDs) { return }
            let showing = opposite.recordIDs.intersection(rows.map(\.id))
            if !showing.isEmpty, section == rowsSection { selection = showing }
            // The rest are selected as soon as the list has them. Set last, because changing the selection clears it.
            if showing != opposite.recordIDs || section != rowsSection { undone = opposite.recordIDs }
        }
    }

    /// Runs a change that can't be undone. Nothing from before it can be undone either, because that could need what's gone.
    func changeForever(_ work: () throws -> Void) {
        guard !isClosed else { return }
        saveDrafts()
        attempt(Problem.saving) {
            try work()
            undoManager?.removeAllActions()
        }
        reloadDetail()
    }

    /// The notes undo their own typing while they're open. This makes all of it one step once they aren't.
    private func registerUndoForNotes() {
        // `detail` may already be the next record.
        guard let (id, notes) = notesToUndo, let saved = try? records.record(id: id), saved.notes != notes else { return }
        registerUndo("Notes Change") { try RecordRepository($0).setNotes(notes, for: id) }
    }

    // MARK: Typing in a record

    // Whatever Drew types in says which record it belongs to. A view can outlast its record for a moment, and what it
    // has must never end up in the record that's open now.

    /// What a field shows, saved or not.
    func text(of column: ColumnID, in record: Record) -> String {
        drafts[DraftKey(recordID: record.id, column: column)] ?? saved(column, of: newest(record))
    }

    /// A view may still have the record from before the last change.
    private func newest(_ record: Record) -> Record {
        if let detail, detail.id == record.id { detail } else { record }
    }

    private func saved(_ column: ColumnID, of record: Record) -> String {
        switch column {
        case .field(.tags): record.tags.map(\.name).joined(separator: ", ")
        case .field(let field): record.row[field] ?? ""
        case .custom(let id): record.id == detail?.id ? field(id)?.typed(detailValues[id]) ?? "" : ""
        case .stance: ""
        }
    }

    /// Keeps what's typed in a field until `saveDrafts()`. Tags are separated by commas.
    func type(_ text: String, in column: ColumnID, of id: String) {
        guard !isClosed, let detail, detail.id == id else { return }
        drafts[DraftKey(recordID: detail.id, column: column)] = text == saved(column, of: detail) ? nil : text
    }

    func notes(of record: Record) -> String {
        drafts[DraftKey(recordID: record.id)] ?? newest(record).notes
    }

    /// Saves the notes half a second after the last keystroke.
    func draftNotes(_ text: String, of id: String) {
        guard !isClosed, let detail, detail.id == id else { return }
        drafts[DraftKey(recordID: detail.id)] = text == detail.notes ? nil : text
        notesTask?.cancel()
        notesTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.save { $0.column == nil } }
        }
    }

    /// Forgets what's typed in a field.
    func discardDraft(of column: ColumnID, in id: String) {
        drafts[DraftKey(recordID: id, column: column)] = nil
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
                    switch key.column {
                    case .field(.tags): registerUndo("Tags Change", for: try tagRepository.setTags(Tag.names(in: text), of: key.recordID))
                    case .field(let field): registerUndo(field.changeName, for: try records.setText(text, of: field, for: [key.recordID]))
                    case .custom(let id):
                        guard let field = field(id) else { break }
                        registerUndo(Self.columnChange, for: try fieldRepository.set(field.stored(text), of: id, for: [key.recordID]))
                    case .stance: break
                    case nil: try records.setNotes(text, for: key.recordID)
                    }
                } catch RecordError.emptyName {
                    // A record has to have a name, so it keeps the one it had.
                } catch let error as FieldError {
                    // The old value comes back. This never repeats what was typed, because an alert can show up in a
                    // screen share for a moment.
                    problem = error.text
                }
                drafts[key] = nil
            }
        }
        reloadDetail()
    }

    // MARK: Helpers

    enum Problem {
        static let saving = "Roster couldn't save that change. Check that your Mac has free space, then try again."
        static let reading = "Roster couldn't read your records. Lock Roster, then unlock it and try again. If this keeps happening, restore a backup in Roster → Settings → Backups."
    }

    func attempt(_ message: String, _ work: () throws -> Void) {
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

    /// Adds a column of each type to people and orgs, filled in.
    func addSampleColumns() async {
        let database = database
        do {
            try await Task.detached { try SampleData.addColumns(to: database) }.value
            fieldsChanged()
            for field in fields(of: .person) { setShown(true, .custom(field.id), in: .person) }
        } catch {
            problem = Problem.saving
        }
    }

    /// Gives every person and org a few stances on ten issues.
    func addSampleStances() async {
        let database = database
        do {
            try await Task.detached { try SampleData.addStances(to: database) }.value
        } catch {
            problem = Problem.saving
        }
    }

    func rebuildSearchIndex() {
        attempt(Problem.saving) { try database.rebuildSearchIndex() }
    }
    #endif
}
