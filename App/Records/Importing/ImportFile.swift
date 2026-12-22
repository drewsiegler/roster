import Foundation
import RosterKit

/// Reads the files Drew chose to import: one spreadsheet, or any number of contact cards. Roster never keeps a copy of
/// them.
enum ImportFile {
    /// Something that went wrong, in words that say what to do.
    struct Problem: Error, Equatable {
        let message: String
    }

    enum Contents {
        /// One spreadsheet's rows, the headings first.
        case rows([[String]])
        case cards(ContactCards.Cards, files: Int)
    }

    /// - Parameter orgLabel: How a person on a card is linked to their company.
    static func contents(of urls: [URL], orgLabel: LinkLabel?) async -> Result<Contents, Problem> {
        // A link dropped on the window. Reading it would use the network.
        guard urls.allSatisfy(\.isFileURL) else {
            return .failure(Problem(message: "Roster only imports files on your Mac. Download it first, then import the file."))
        }
        let cards = urls.filter { ["vcf", "vcard"].contains($0.pathExtension.lowercased()) }
        guard cards.isEmpty else {
            guard cards.count == urls.count else { return .failure(Problem(message: "Import contact cards and spreadsheets separately.")) }
            return await readCards(urls, orgLabel: orgLabel)
        }
        guard urls.count == 1, let url = urls.first else {
            return .failure(Problem(message: "Roster imports one spreadsheet at a time. Import them one by one."))
        }
        if url.pathExtension.lowercased() == "numbers" { return .failure(numbers) }
        return await read(url).map(Contents.rows)
    }

    /// Off the main thread, because a file can be big or on a slow disk.
    @concurrent private static func read(_ url: URL) async -> Result<[[String]], Problem> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > DelimitedText.largestFile { return .failure(problem(.tooBig, url)) }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .failure(unopened) }
        do {
            let rows = try DelimitedText.rows(in: data)
            guard rows.count > 1 || !HeadingRow.isLikely(rows[0]) || !HeadingRow.hasKnownHeading(rows[0]) else { return .failure(Problem(message: "That file has headings but no rows under them. Check that it’s the right file.")) }
            return .success(rows)
        } catch {
            return .failure(problem(error, url))
        }
    }

    private static func problem(_ error: DelimitedText.ReadError, _ url: URL) -> Problem {
        switch error {
        case .empty:
            Problem(message: "That file is empty. Choose a spreadsheet with rows in it.")
        case .notText:
            Problem(message: "That file isn’t a spreadsheet saved as CSV. Save it as CSV in a spreadsheet app, then import it again.")
        case .isSpreadsheetFile:
            Problem(message: "That’s an Excel file. Save it as CSV first: in Excel, choose File → Save As, then CSV UTF-8.")
        case .tooBig:
            Problem(message: "That file is too big. Roster imports up to 50,000 rows or 50 MB at a time, so split it into smaller files.")
        case .unclosedQuote(let line):
            Problem(message: "A quote that opens on line \(line.formatted()) never closes, so Roster can’t tell where that cell ends. Fix that line in a spreadsheet app, then import it again.")
        }
    }

    private static let numbers = Problem(message: "That’s a Numbers file. Export it as CSV first: in Numbers, choose File → Export To → CSV….")
    private static let unopened = Problem(message: "Roster couldn’t open that file. Check that it’s still there, then try again.")

    // MARK: Contact cards

    /// Off the main thread, because photos can make cards big.
    @concurrent private static func readCards(_ urls: [URL], orgLabel: LinkLabel?) async -> Result<Contents, Problem> {
        let size = urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        if size > ContactCards.largestFiles { return .failure(problem(.tooBig, files: urls.count)) }
        var files: [Data] = []
        for url in urls {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .failure(unopened) }
            files.append(data)
        }
        do {
            let cards = try ContactCards.records(in: files, orgLabel: orgLabel)
            guard !cards.records.isEmpty else { return .failure(Problem(message: "None of the cards can be read. Export them again, then import the new file.")) }
            return .success(.cards(cards, files: urls.count))
        } catch {
            return .failure(problem(error, files: urls.count))
        }
    }

    private static func problem(_ error: ContactCards.ReadError, files: Int) -> Problem {
        let file = files == 1 ? "That file" : "One of those files"
        return switch error {
        case .empty:
            Problem(message: "\(file) is empty. Choose contact cards exported from Contacts or another app.")
        case .notCards:
            Problem(message: "\(file) isn’t contact cards. In Contacts, select the people, choose File → Export → Export vCard…, then import that file.")
        case .tooBig:
            Problem(message: "Those cards are too big to import at once. Roster imports up to 50,000 cards or 500 MB at a time. Export fewer people at a time, or export them without photos: in Contacts, choose Contacts → Settings → vCard, and turn off Export photos in vCards.")
        }
    }
}
