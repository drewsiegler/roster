import Foundation
import Testing

/// Reads the source, because the lines Roster shows are spread over all of it. The app's own tests can't: they're sandboxed.
struct WordingTests {
    /// SwiftUI doesn't tell VoiceOver a text field's title. `NamedTextField` does.
    @Test func everyTextFieldTellsVoiceOverItsName() throws {
        let repo = URL(filePath: #filePath).appending(path: "../../../../..").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: repo.appending(path: "App"), includingPropertiesForKeys: nil))
        var plain: [String] = []
        var named = 0
        for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "NamedTextField.swift" {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let code = line.replacing(/(^|\s)\/\/.*/, with: "")
                if code.contains(/\bNamedTextField\(/) { named += 1 }
                if code.contains(/\b(TextField|SecureField)\(/) { plain.append("\(file.lastPathComponent):\(index + 1)") }
            }
        }
        #expect(named > 15)
        #expect(plain.isEmpty, "\(plain.joined(separator: "\n"))")
    }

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
