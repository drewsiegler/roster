import Foundation
import Observation
import RosterKit

/// What Drew is choosing in Set Stance…. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class StanceEntry {
    let ids: [String]
    /// True if Roster locked before it was set.
    let wasInterrupted: Bool
    /// The issues to choose from, in name order.
    private(set) var issues: [RecordMatch]
    var issueID: String? {
        didSet { if issueID != oldValue { load() } }
    }
    /// True if it's on an issue that isn't in Roster yet.
    private(set) var isNewIssue = false
    /// What the new issue is called.
    var newIssue = "" {
        didSet { if newIssue != oldValue { complaint = nil } }
    }
    var level: StanceLevel? {
        didSet { if level != oldValue { complaint = nil } }
    }
    /// Blank is today.
    var day: String {
        didSet { if day != oldValue { complaint = nil } }
    }
    var note = "" {
        didSet { if note != oldValue { complaint = nil } }
    }
    /// Where they stand now, like "Now: 2 allies". Nil until there's an issue.
    private(set) var now: String?
    /// What the Issue pop-up can say.
    enum Choice: Hashable {
        case none, issue(String), new
    }

    var choice: Choice {
        get { isNewIssue ? .new : issueID.map(Choice.issue) ?? .none }
        set {
            isNewIssue = newValue == .new
            if case .issue(let id) = newValue { issueID = id } else { issueID = nil }
        }
    }

    /// Nil until one is chosen, or until the new one has a name.
    var issue: IssueChoice? {
        guard isNewIssue else { return issueID.map(IssueChoice.existing) }
        return newIssue.contains { !$0.isWhitespace } ? .new(name: newIssue) : nil
    }

    var canSet: Bool { issue != nil && level != nil }

    /// What has to be put right, until something changes.
    var complaint: String?
    @ObservationIgnored private let lookUp: (String) -> [String: StanceLevel]
    /// What it opened with.
    @ObservationIgnored private var start: StanceDraft?

    /// - Parameter lookUp: Where everyone stands on an issue, by record ID.
    init(_ ids: [String], issues: [RecordMatch], issueID: String?, today: String, lookUp: @escaping (String) -> [String: StanceLevel]) {
        self.ids = ids
        self.issues = issues
        self.issueID = issueID
        self.lookUp = lookUp
        wasInterrupted = false
        // With none to choose from, there's only one thing to do.
        isNewIssue = issues.isEmpty
        day = LinkDetails.typed(today)
        load()
        start = draft
    }

    /// - Parameter draft: What was typed before Roster locked.
    init(resuming draft: StanceDraft, issues: [RecordMatch], lookUp: @escaping (String) -> [String: StanceLevel]) {
        ids = draft.ids
        self.issues = issues
        issueID = draft.issueID
        self.lookUp = lookUp
        wasInterrupted = true
        isNewIssue = draft.newIssue != nil || issues.isEmpty
        newIssue = draft.newIssue ?? ""
        day = draft.day
        load()
        level = draft.level
        note = draft.note
    }

    var draft: StanceDraft { StanceDraft(ids: ids, issueID: issueID, newIssue: isNewIssue ? newIssue : nil, level: level, day: day, note: note) }

    /// True once it's saved. Roster can lock before the sheet closes, and a draft of it would be saved twice.
    @ObservationIgnored var isSaved = false

    /// Whether locking keeps it.
    var isWorthKeeping: Bool { wasInterrupted || draft != start }

    private func load() {
        complaint = nil
        guard let issueID else { return (level, now) = (nil, nil) }
        let levels = lookUp(issueID), counts = Dictionary(grouping: ids) { levels[$0] }.mapValues(\.count)
        level = counts.count == 1 ? counts.keys.first.flatMap(\.self) : nil
        let parts = (StanceLevel.menuOrder.map(Optional.some) + [nil]).compactMap { level in
            counts[level].map { (count: $0, name: level?.title ?? "Unknown") }
        }
        now = "Now: " + (parts.count == 1 ? parts[0].name : parts.map { "\($0.count.formatted()) \($0.name.lowercased())" }.joined(separator: ", "))
    }

    /// The day the way it's stored.
    func recordedOn() throws(StanceError) -> String? {
        let text = day.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        guard let date = TypedDate.date(text, isDay: true) else { throw .invalidDate }
        return Timestamp.day(from: date)
    }

    func forget() {
        choice = .none
        newIssue = ""
        issues = []
        day = ""
        note = ""
        start = nil
    }
}

extension StanceEntry: Equatable {
    nonisolated static func == (a: StanceEntry, b: StanceEntry) -> Bool { a === b }
}
