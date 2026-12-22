import RosterKit

/// Logging what happened, and changing what was logged.
extension RecordsModel {
    /// Opens Quick Log with the selected records filled in.
    func askToLog() {
        guard !isClosed else { return }
        // A name may have just been typed.
        saveDrafts()
        log(with: targets.map(\.id))
    }

    /// - Parameter summary: What a follow-up that was just done was about.
    func log(with ids: [String], summary: String? = nil) {
        attempt(Problem.reading) {
            sheet = .log(Logging(try chips(for: ids), summary: summary ?? "", isAboutFollowUp: summary != nil, search: try searchForParticipants()))
        }
    }

    func askToEdit(_ entry: Interaction) {
        saveDrafts()
        attempt(Problem.reading) {
            sheet = .log(Logging(entry, try chips(for: entry.participants.map(\.id)), search: try searchForParticipants()))
        }
    }

    /// Adds what Drew chose in the sheet.
    func add(_ choice: RecordSearch.Choice, to logging: Logging) {
        switch choice {
        case .record(let match):
            attempt(Problem.reading) {
                for chip in try chips(for: [match.id]) { logging.add(chip) }
                logging.search.text = ""
            }
        case .new(let kind):
            if let name = logging.search.newName {
                logging.add(.init(id: .new(kind, name: name), kind: kind, name: name))
                logging.search.text = ""
            }
        }
    }

    /// - Returns: False if something has to be put right first. The sheet says what.
    func save(_ logging: Logging) -> Bool {
        guard !logging.isSaved else { return true }
        var complaint: String?
        change(logging.editing == nil ? "Log" : "Entry Change") {
            do {
                let change = try interactions.save(try logging.entry())
                logging.isSaved = true
                return change
            } catch let error as Logging.Complaint {
                complaint = error.text
            } catch let error as LogError {
                complaint = error.complaint
            }
            return LogChange.none
        }
        logging.complaint = complaint
        return logging.isSaved
    }

    var canEditActivity: Bool { detail != nil && !activity.isEmpty }

    func askToEditActivity() {
        if canEditActivity { sheet = .editActivity }
    }

    func askToDelete(_ entry: Interaction) { sheet = .deleteEntry(entry) }

    func delete(_ entry: Interaction) {
        change("Delete Entry") { try interactions.delete(entry.id) }
    }

    /// Opens Quick Log again if Roster locked before an entry was saved.
    func resume(_ draft: LogDraft) throws {
        let ids = draft.participants.compactMap { if case .record(let id) = $0 { id } else { nil } }
        let sharers = try draft.email.map(self.sharers) ?? [:]
        sheet = .log(Logging(resuming: draft, try chips(for: ids), sharers: sharers, search: try searchForParticipants()))
    }

    // MARK: Helpers

    func searchForParticipants() throws -> RecordSearch {
        RecordSearch(try records.nameIndex(includingArchived: false), canCreate: true)
    }

    func chips(for ids: [String]) throws -> [Logging.Chip] {
        let found = try records.matches(ids)
        return ids.compactMap { id in
            guard let (match, followUp) = found[id] else { return nil }
            return .init(id: .record(id), kind: match.kind, name: match.name, detail: match.detail, followUpOn: followUp?.on, isArchived: match.isArchived)
        }
    }
}

extension LogError {
    /// What to tell Drew.
    var complaint: String {
        switch self {
        case .noParticipants: "Add who was there."
        case .inTheFuture: "That hasn’t happened yet. Log it afterward, or set a follow-up."
        case .invalidDate: "Type when it was, like \(TypedDate.text(.now, isDay: false))."
        case .emptyName: "Everyone new needs a name."
        case .gone: "This entry was deleted, so it can’t be changed. Close this, and log it again if you need it."
        }
    }
}
