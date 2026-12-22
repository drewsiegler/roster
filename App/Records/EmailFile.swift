import Foundation
import RosterKit

/// Reads the top of an email Drew saved as a file. Roster never reads the message, and never keeps a copy.
enum EmailFile {
    /// Something that went wrong, in words that say what to do.
    struct Problem: Error, Equatable {
        let message: String
    }

    /// The kinds of email files that Roster can't read.
    private static let others = ["msg", "emlx", "mbox"]

    /// True for an email, and for what some email apps give when a message is dragged straight out of them.
    static func isOne(_ url: URL) -> Bool {
        url.isFileURL ? (["eml"] + others).contains(url.pathExtension.lowercased()) : ["message", "mid"].contains(url.scheme?.lowercased())
    }

    /// Off the main thread, because a file can be on a slow disk.
    @concurrent static func read(_ url: URL) async -> Result<EmailHeaders, Problem> {
        guard url.isFileURL else {
            return .failure(Problem(message: "Roster can’t read a message straight from your email app. Save the email as a file that ends in .eml, then drop the file."))
        }
        if others.contains(url.pathExtension.lowercased()) {
            return .failure(Problem(message: "Roster can’t read that kind of email file. Save the email as a file that ends in .eml, then drop that."))
        }
        do {
            return .success(try EmailHeaders.read(url))
        } catch EmailHeaders.ReadError.notAnEmail {
            return .failure(Problem(message: "That file isn’t an email Roster can read. Save the email again as a file that ends in .eml, then drop that."))
        } catch {
            return .failure(Problem(message: "Roster couldn’t open that file. Check that it’s still there, then try again."))
        }
    }
}
