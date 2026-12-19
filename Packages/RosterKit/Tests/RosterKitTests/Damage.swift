import Foundation

/// Which page of a database file to ruin. SQLCipher's pages are 4,096 bytes.
enum DamagedPage: CaseIterable {
    case first, middle, last

    /// Overwrites part of the page, the way a failing disk might.
    func ruin(_ url: URL) throws {
        let pages = try Data(contentsOf: url, options: .alwaysMapped).count / 4096
        let page = switch self {
        case .first: 0
        case .middle: pages / 2
        case .last: pages - 1
        }
        try Self.ruin(url, page: page)
    }

    static func ruin(_ url: URL, page: Int) throws {
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(page * 4096 + 50))
        try file.write(contentsOf: Data(repeating: 7, count: 64))
    }
}
