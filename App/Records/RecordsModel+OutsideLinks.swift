import Foundation
import RosterKit

/// Writing to someone in Drew's email app, and finding an address in Apple Maps. Both are for one record at a time.
extension RecordsModel {
    var canWriteEmail: Bool { emailLink != nil }
    var canOpenMap: Bool { mapLink != nil }

    /// Starts an email that's empty but for who it's to.
    func writeEmail() {
        saveDrafts()
        if let emailLink, !openURL(emailLink) { problem = Problem.email }
    }

    func openMap() {
        saveDrafts()
        if let mapLink, !openURL(mapLink) { problem = Problem.maps }
    }

    private var emailLink: URL? { OutsideLink.email(to: shown(.email)) }
    private var mapLink: URL? { OutsideLink.map(of: shown(.address)) }

    /// What the open record's field shows, saved or not. Blank if one record isn't open.
    private func shown(_ field: RecordField) -> String { detail.map { text(of: field, in: $0) } ?? "" }
}

extension RecordsModel.Problem {
    static let email = "Roster couldn’t open your email app. Check that your Mac has one chosen for email links, then try again."
    static let maps = "Roster couldn’t open Maps. Check that it’s in your Applications folder, then try again."
}
