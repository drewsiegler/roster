import AppKit
import RosterKit

/// Following links and changing them.
extension RecordsModel {
    // MARK: Moving between records

    /// Where Drew is now.
    var here: History.Place {
        History.Place(section: section, query: query, searchText: searchText, selection: selection)
    }

    /// Opens a record from a link or a search. It stays in this list if the record is showing in it. If not, it goes to
    /// the list for the record's kind, or to the Archive.
    func open(_ id: String) {
        guard !isClosed, detail?.id != id else { return }
        saveDrafts()
        var found: Record?
        attempt(Problem.reading) { found = try records.record(id: id) }
        guard let record = found else { return }
        history.leave(here)
        let isShowing = rowsSection == section && rowsQuery == query && searchText == query.searchText && rows.contains { $0.id == id }
        if !isShowing {
            section = record.row.archivedAt == nil ? .kind(record.kind) : .archive
            clearFilters()
        }
        selection = [id]
    }

    /// Opens the sheet that finds any record.
    func askToJump() {
        guard !isClosed else { return }
        saveDrafts()
        attempt(Problem.reading) {
            sheet = .jump(RecordSearch(try records.nameIndex(includingArchived: true), canCreate: false))
        }
    }

    func goBack() {
        let here = here
        go(to: history.goBack(from: here) { $0 != here && isThere($0) })
    }

    func goForward() {
        let here = here
        go(to: history.goForward(from: here) { $0 != here && isThere($0) })
    }

    private func go(to place: History.Place?) {
        guard !isClosed, let place else { return NSSound.beep() }
        saveDrafts()
        section = place.section
        searchText = place.searchText
        var query = place.query
        query.searchText = place.searchText
        // The list keeps the order it has now.
        query.sort = sort
        // The day may have changed since.
        self.query = upToDate(query)
        selection = place.selection
    }

    /// False if the place's tag or issue is gone, or everything that was selected there.
    private func isThere(_ place: History.Place) -> Bool {
        if case .spectrum(let id) = place.section, issue(id) == nil { return false }
        if case .tag(let id) = place.section, !tags.contains(where: { $0.id == id }) { return false }
        if let id = place.query.tagID, !tags.contains(where: { $0.id == id }) { return false }
        return place.selection.isEmpty || place.selection.contains { (try? records.record(id: $0)) != nil }
    }

    // MARK: Changing links

    /// Opens the Link sheet for the selected records.
    /// - Parameter other: What to link them to, if Drew has chosen it already.
    func askToLink(to other: RecordMatch? = nil) {
        // The name may have just been typed.
        saveDrafts()
        let targets = targets
        guard !targets.isEmpty else { return }
        attempt(Problem.reading) {
            let search = RecordSearch(
                try records.nameIndex(includingArchived: false), canCreate: true, excluding: targets.count == 1 ? [targets[0].id] : [])
            let linking = try Linking(targets, linkRepository, search: search)
            if let other { linking.choose(.record(other)) }
            sheet = .link(linking)
        }
    }

    /// - Returns: False if something has to be put right first. The sheet says what.
    func link(_ linking: Linking) -> Bool {
        guard let chosen = linking.target, let label = linking.label else { return false }
        let target: LinkTarget = switch chosen {
        case .record(let match): .record(match.id)
        case .new(let kind, let name): .new(kind, name: name)
        }
        linking.complaint = changeLinks("Link") { try linkRepository.link(linking.ids, to: target, as: label, try linking.draft.details) }
        return linking.complaint == nil
    }

    var canEditLinks: Bool { detail != nil && !links.isEmpty }

    func askToEditLinks() {
        if canEditLinks { sheet = .editLinks }
    }

    /// - Returns: What's wrong with the details, or nil if they're saved.
    func updateLink(_ id: String, to draft: LinkDraft) -> String? {
        changeLinks("Link Change") { try linkRepository.update(id, to: try draft.details) }
    }

    func removeLinks(_ ids: [String]) {
        change("Remove Link") { try linkRepository.remove(ids) }
    }

    private func changeLinks(_ name: String, _ work: () throws -> LinkChange) -> String? {
        var complaint: String?
        change(name) {
            do {
                return try work()
            } catch let error as LinkError {
                complaint = error.complaint
                return LinkChange.none
            }
        }
        return complaint
    }
}

extension LinkError {
    /// What to tell Drew.
    var complaint: String {
        switch self {
        case .labelDoesNotFit: "That kind of link doesn’t fit these records anymore. Choose another one."
        case .alreadyLinked: "These two already have a current link like this. Edit that one instead."
        case .invalidDate: "Type a date like \(TypedDate.text(.now, isDay: true))."
        case .endsBeforeItStarts: "The end date is before the start date. Change one of them."
        case .emptyName: "Type a name."
        case .nameTaken: "Another link type already reads like that. Choose different words."
        case .sameFromBothSides: "Use different words for each side."
        case .builtInType: "Roster needs this link type, so it can’t be deleted. You can hide it."
        case .typeInUse: "Some links use this. Hide it instead, or remove its links first."
        }
    }
}
