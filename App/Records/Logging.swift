import Foundation
import Observation
import RosterKit

/// What Quick Log is filled in with, just as it's typed. `RecordsModel` calls `forget()` when the sheet closes.
@MainActor
@Observable
final class Logging {
    /// Someone or something in the entry.
    struct Chip: Identifiable, Hashable {
        let id: Participant
        let kind: RecordKind
        let name: String
        var detail: String?
        /// The day of the follow-up they have now.
        var followUpOn: String?
        var isArchived = false
    }

    /// The entry being edited. Nil for a new one.
    let editing: String?
    /// True if Roster locked before this was saved, and has brought it back.
    let wasInterrupted: Bool
    /// True if this is about a follow-up that was just marked done.
    let isAboutFollowUp: Bool
    let search: RecordSearch
    /// What the email it was filled in from couldn't settle. Nil if it wasn't an email.
    private(set) var email: EmailQuestions?
    /// The records that have an address in common, by address.
    private var sharers: [String: [Chip]] = [:]

    var summary = ""
    var type = InteractionType.oneOnOne
    /// A date and a time.
    var when = ""
    var body = ""
    private(set) var chips: [Chip] = []
    var hasFollowUp = false
    var followUpDay = ""
    var followUpNote = ""
    /// Only who Drew ticked or unticked. The rest go by `startsTicked`.
    private var ticks: [Participant: Bool] = [:]
    var addsAttendees = true
    /// What's wrong with it, until Drew changes something.
    var complaint: String? {
        get { refused.flatMap { $0.draft == draft ? $0.complaint : nil } }
        set { refused = newValue.map { (draft, $0) } }
    }
    private var refused: (draft: LogDraft, complaint: String)?
    /// True while it's asking whether to throw away what's typed.
    var isAskingToDiscard = false

    /// What it started with.
    @ObservationIgnored private var start: LogDraft?
    /// The entry's own time, as it was shown. What's typed has no seconds, so an untouched one is left alone.
    @ObservationIgnored private var savedWhen: (text: String, at: String)?

    /// A new entry.
    init(_ chips: [Chip], summary: String = "", isAboutFollowUp: Bool = false, search: RecordSearch) {
        editing = nil
        wasInterrupted = false
        self.isAboutFollowUp = isAboutFollowUp
        self.search = search
        self.summary = summary
        self.chips = chips
        when = TypedDate.text(.now, isDay: false)
        followUpDay = FollowUpDay.inAWeek.text()
        started()
    }

    /// A new entry about an email.
    ///
    /// - Parameter chips: Everyone who's clearly in it.
    /// - Parameter sharers: Whoever has an address that more than one record has, by address.
    init(_ headers: EmailHeaders, _ chips: [Chip], _ questions: EmailQuestions, sharers: [String: [Chip]], search: RecordSearch) {
        editing = nil
        wasInterrupted = false
        isAboutFollowUp = false
        self.search = search
        summary = headers.subject
        type = .email
        when = TypedDate.text(headers.date ?? .now, isDay: false)
        savedWhen = headers.date.map { (when, Timestamp.string(from: $0)) }
        self.chips = chips
        email = questions
        self.sharers = sharers
        followUpDay = FollowUpDay.inAWeek.text()
        started()
    }

    /// An entry to edit.
    init(_ entry: Interaction, _ chips: [Chip], search: RecordSearch) {
        editing = entry.id
        wasInterrupted = false
        isAboutFollowUp = false
        self.search = search
        summary = entry.details.summary
        type = entry.details.type
        body = entry.details.body
        when = Timestamp.date(from: entry.details.occurredAt).map { TypedDate.text($0, isDay: false) } ?? ""
        savedWhen = (when, entry.details.occurredAt)
        self.chips = chips
        started()
    }

    /// One that was being written when Roster locked.
    ///
    /// - Parameter chips: The records in it. The new ones come from the draft.
    init(resuming draft: LogDraft, _ chips: [Chip], sharers: [String: [Chip]] = [:], search: RecordSearch) {
        editing = draft.editing
        wasInterrupted = true
        isAboutFollowUp = draft.isAboutFollowUp
        self.search = search
        email = draft.email
        self.sharers = sharers
        summary = draft.details.summary
        type = draft.details.type
        when = draft.details.occurredAt
        body = draft.details.body
        self.chips = draft.participants.compactMap { participant in
            if case .new(let kind, let name, _) = participant { return Chip(id: participant, kind: kind, name: name) }
            return chips.first { $0.id == participant }
        }
        hasFollowUp = draft.followUp != nil
        followUpDay = draft.followUp?.on ?? FollowUpDay.inAWeek.text()
        followUpNote = draft.followUp?.note ?? ""
        if hasFollowUp { for chip in self.chips { ticks[chip.id] = draft.followUpFor.contains(chip.id) } }
        addsAttendees = draft.addsAttendees
        search.text = draft.unfinishedName
        started()
    }

    private func started() {
        search.excluded = recordIDs
        start = draft
    }

    /// Lets go of every name and whatever was typed.
    func forget() {
        search.forget()
        (summary, when, body, followUpDay, followUpNote) = ("", "", "", "", "")
        chips = []
        email = nil
        sharers = [:]
        ticks = [:]
        start = nil
        savedWhen = nil
        refused = nil
    }

    // MARK: Who was there

    private var recordIDs: Set<String> { Set(chips.compactMap { if case .record(let id) = $0.id { id } else { nil } }) }

    /// Adds someone, without touching what's typed.
    func add(_ chip: Chip) {
        if !chips.contains(where: { $0.id == chip.id }) { chips.append(chip) }
        search.excluded = recordIDs
    }

    func remove(_ id: Participant) {
        chips.removeAll { $0.id == id }
        ticks[id] = nil
        search.excluded = recordIDs
    }

    func removeLast() {
        if let last = chips.last { remove(last.id) }
    }

    /// What tells it apart from another one with the same name.
    func detail(of chip: Chip) -> String? {
        chips.contains { $0.id != chip.id && $0.name.lowercased() == chip.name.lowercased() } ? chip.detail : nil
    }

    // MARK: Who an email was from and to

    var isMissingDate: Bool { email?.isMissingDate ?? false }

    /// Whoever isn't in Roster, and hasn't been added here either.
    var strangers: [EmailHeaders.Mailbox] { left(email?.strangers) }

    /// Whoever has the address of a record with another name, and hasn't been added here.
    var otherNames: [EmailHeaders.Mailbox] { left(email?.otherNames) }

    private func left(_ people: [EmailHeaders.Mailbox]?) -> [EmailHeaders.Mailbox] {
        (people ?? []).filter { person in !chips.contains { $0.id == Self.chip(for: person).id } }
    }

    /// Adds someone new, who's saved along with the entry.
    func add(_ stranger: EmailHeaders.Mailbox) { add(Self.chip(for: stranger)) }

    private static func chip(for stranger: EmailHeaders.Mailbox) -> Chip {
        Chip(id: .new(.person, name: stranger.fullName, email: stranger.address), kind: .person, name: stranger.fullName)
    }

    /// The addresses that more than one record has, or only ones in the Archive, with whoever hasn't been added.
    var sharing: [(address: String, chips: [Chip])] {
        (email?.shared ?? []).compactMap { shared in
            let left = (sharers[shared.address] ?? []).filter { !chips.map(\.id).contains($0.id) }
            return left.isEmpty ? nil : (shared.address, left)
        }
    }

    /// True while there's someone to choose or add.
    var hasEmailQuestions: Bool { !sharing.isEmpty || !otherNames.isEmpty || !strangers.isEmpty }

    // MARK: Follow-ups and attendees

    /// Everyone who's a person, or everyone if nobody is.
    private func startsTicked(_ chip: Chip) -> Bool { chip.kind == .person || !chips.contains { $0.kind == .person } }

    /// With one person and nothing to replace, the follow-up is for them.
    var asksWhoGetsFollowUp: Bool { chips.count > 1 || chips.contains { $0.followUpOn != nil } }

    func getsFollowUp(_ chip: Chip) -> Bool { !asksWhoGetsFollowUp || ticks[chip.id] ?? startsTicked(chip) }

    func setFollowUp(_ isOn: Bool, for chip: Chip) { ticks[chip.id] = isOn }

    /// Attending is something people do at events.
    var canAddAttendees: Bool { editing == nil && chips.contains { $0.kind == .event } && chips.contains { $0.kind == .person } }

    // MARK: Saving

    var title: String { editing == nil ? "Log Interaction" : "Edit Entry" }

    /// As it's typed, dates and all. This is what's kept if Roster locks.
    var draft: LogDraft {
        LogDraft(
            editing: editing, details: InteractionDetails(type: type, occurredAt: when, summary: summary, body: body),
            participants: chips.map(\.id), followUp: hasFollowUp ? FollowUp(on: followUpDay, note: followUpNote) : nil,
            followUpFor: hasFollowUp ? Set(chips.filter(getsFollowUp).map(\.id)) : [], addsAttendees: addsAttendees,
            unfinishedName: search.text, isAboutFollowUp: isAboutFollowUp, email: email)
    }

    /// True if closing the sheet would lose something Drew wrote. The type and the time are quick to choose again.
    var hasWriting: Bool {
        guard var start, !wasInterrupted else { return true }
        start.details.type = type
        start.details.occurredAt = when
        start.addsAttendees = addsAttendees
        return draft != start
    }

    /// True if locking would lose something. Drew didn't choose to lock, so this counts everything. After Done, the
    /// follow-up's note isn't anywhere else. An email would have to be found and dropped again.
    var isWorthKeeping: Bool { wasInterrupted || isAboutFollowUp || email != nil || draft != start }

    /// True once it's saved. A second ⌘Return can arrive before the sheet closes.
    @ObservationIgnored var isSaved = false

    struct Complaint: Error { let text: String }

    /// Ready to save, with its dates read.
    func entry() throws -> LogDraft {
        let left = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Otherwise a name that was typed but not chosen would be left out without a word.
        guard left.isEmpty else { throw Complaint(text: "Choose who “\(left)” is, or clear it.") }
        var draft = draft
        draft.addsAttendees = canAddAttendees && addsAttendees
        if let savedWhen, savedWhen.text == when {
            draft.details.occurredAt = savedWhen.at
        } else if let date = TypedDate.date(when.trimmingCharacters(in: .whitespaces), isDay: false) {
            draft.details.occurredAt = Timestamp.string(from: date)
        } else {
            throw Complaint(text: "Type when it was, like \(TypedDate.text(.now, isDay: false)).")
        }
        if hasFollowUp {
            draft.followUp?.on = try FollowUpDay.read(followUpDay)
            if draft.followUpFor.isEmpty { throw Complaint(text: "Choose who the follow-up is for.") }
        }
        return draft
    }
}

extension Logging: Equatable {
    nonisolated static func == (a: Logging, b: Logging) -> Bool { a === b }
}

/// Days that follow-ups are often set for.
enum FollowUpDay: String, CaseIterable {
    case tomorrow = "Tomorrow", inAWeek = "In a Week", inTwoWeeks = "In Two Weeks", inAMonth = "In a Month"

    /// The way Drew would type it.
    func text(from today: Date = .now, calendar: Calendar = .current) -> String {
        let date = switch self {
        case .tomorrow: calendar.date(byAdding: .day, value: 1, to: today)
        case .inAWeek: calendar.date(byAdding: .day, value: 7, to: today)
        case .inTwoWeeks: calendar.date(byAdding: .day, value: 14, to: today)
        case .inAMonth: calendar.date(byAdding: .month, value: 1, to: today)
        }
        return TypedDate.text(date ?? today, isDay: true)
    }

    /// The day that was typed, like `2026-12-19`.
    static func read(_ text: String) throws(Logging.Complaint) -> String {
        guard let date = TypedDate.date(text.trimmingCharacters(in: .whitespaces), isDay: true) else {
            throw Logging.Complaint(text: "Type a day for the follow-up, like \(Self.inAWeek.text()).")
        }
        return Timestamp.day(from: date)
    }
}
