import Foundation
import RosterKit

/// Files dropped on the window, and logging an email that was saved as one.
extension RecordsModel {
    /// Logs an email, or imports a spreadsheet or contact cards.
    func open(_ urls: [URL]) async {
        guard urls.contains(where: EmailFile.isOne) else { return await startImport(urls) }
        await logEmail(urls)
    }

    /// True if an email was dropped while an entry is being logged.
    func isLogging(anotherEmailIn urls: [URL]) -> Bool {
        if case .log = sheet { urls.contains(where: EmailFile.isOne) } else { false }
    }

    /// Opens Log Interaction filled in from an email. Nothing is saved until Drew says so, and nobody is added unless Drew
    /// adds them.
    func logEmail(_ urls: [URL]) async {
        guard !isClosed else { return }
        if case .log(let logging) = sheet { logging.complaint = "Finish this entry first, then drop the email again." }
        guard sheet == nil else { return }
        guard urls.count == 1, let url = urls.first else {
            problem = "Roster logs one email at a time. Drop them one by one."
            return
        }
        saveDrafts()
        let result = await EmailFile.read(url)
        // Roster may have locked, or another sheet opened, while the file was read.
        guard !isClosed, sheet == nil else { return }
        switch result {
        case .failure(let problem): self.problem = problem.message
        case .success(let email):
            attempt(Problem.reading) {
                let found = try records.matches(withEmails: Set(email.people.map(\.address)))
                let (ids, questions) = EmailQuestions.sorting(email, found: found)
                sheet = .log(Logging(
                    email, try chips(for: ids), questions, sharers: try sharers(in: questions), search: try searchForParticipants()))
            }
        }
    }

    /// Whoever has an address that more than one record has, by address.
    func sharers(in questions: EmailQuestions) throws -> [String: [Logging.Chip]] {
        try Dictionary(uniqueKeysWithValues: questions.shared.map { ($0.address, try chips(for: $0.recordIDs)) })
    }
}
