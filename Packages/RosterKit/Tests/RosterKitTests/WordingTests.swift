import Foundation
import Testing

/// Reads the source, because the lines Roster shows are spread over all of it. The app's own tests can't: they're sandboxed.
struct WordingTests {
    @Test func everyApostropheIsCurly() throws {
        let repo = URL(filePath: #filePath).appending(path: "../../../../..").standardizedFileURL
        var straight: [String] = []
        var filesRead = 0
        for folder in ["App", "Packages/RosterKit/Sources"] {
            let files = try #require(FileManager.default.enumerator(at: repo.appending(path: folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                filesRead += 1
                for (index, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    // Only what's outside comments, in Swift or SQL. "https://" isn't one.
                    let code = line.replacing(/(^|\s)(\/\/|-- ).*/, with: "")
                    if code.contains(/[A-Za-z]'(s|t|re|ll|ve|d|m)\b/) {
                        straight.append("\(file.lastPathComponent):\(index + 1): \(code.trimmingCharacters(in: .whitespaces))")
                    }
                }
            }
        }
        #expect(filesRead > 100)
        #expect(straight.isEmpty, "\(straight.joined(separator: "\n"))")
    }
}
