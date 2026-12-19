import Foundation

/// A fresh directory that is deleted when the test is done with it.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "RosterKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var databaseURL: URL { url.appending(path: "test.sqlite") }

    /// The contents of every file in the directory, by file name.
    func files() throws -> [String: Data] {
        let urls = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).filter { !$0.hasDirectoryPath }
        return try Dictionary(uniqueKeysWithValues: urls.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
    }
}
