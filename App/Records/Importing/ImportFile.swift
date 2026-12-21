import Foundation
import RosterKit

/// Reads the file Drew chose to import. Roster never keeps a copy of it.
enum ImportFile {
    /// Something that went wrong, in words that say what to do.
    struct Problem: Error, Equatable {
        let message: String
    }

    /// One spreadsheet's rows, the headings first.
    static func rows(of urls: [URL]) async -> Result<[[String]], Problem> {
        guard urls.count == 1, let url = urls.first else {
            return .failure(Problem(message: "Roster imports one spreadsheet at a time. Import them one by one."))
        }
        switch url.pathExtension.lowercased() {
        case "numbers": return .failure(numbers)
        case "vcf": return .failure(cards)
        default: break
        }
        return await read(url)
    }

    /// Off the main thread, because a file can be big or on a slow disk.
    @concurrent private static func read(_ url: URL) async -> Result<[[String]], Problem> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > DelimitedText.largestFile { return .failure(problem(.tooBig, url)) }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return .failure(Problem(message: "Roster couldn’t open that file. Check that it’s still there, then try again."))
        }
        do {
            let rows = try DelimitedText.rows(in: data)
            guard rows.count > 1 else { return .failure(Problem(message: "That file has headings but no rows under them.")) }
            return .success(rows)
        } catch {
            return .failure(problem(error, url))
        }
    }

    private static func problem(_ error: DelimitedText.ReadError, _ url: URL) -> Problem {
        switch error {
        case .empty:
            Problem(message: "That file is empty. Choose a spreadsheet with a row of headings and rows under them.")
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
    private static let cards = Problem(message: "Roster can’t import contact cards yet. Export them as a CSV file, then import that.")
}
