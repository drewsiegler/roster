import Foundation

public struct Backup: Identifiable, Equatable, Sendable {
    public let url: URL
    /// When it was made.
    public let date: Date
    public let size: Int
    /// True for the copy Roster makes of what a restore is about to replace.
    public let isBeforeRestore: Bool

    public var id: URL { url }
}

/// The folder where Roster keeps its backups: one for each day it was used, and copies from before a restore.
public struct BackupStore: Sendable {
    static let fileExtension = "rosterbackup"
    private static let copiesFromRestoresToKeep = 3

    public let folder: URL

    func dailyURL(for date: Date) -> URL { url("roster-\(Timestamp.day(from: date))") }

    func beforeRestoreURL(at date: Date) -> URL {
        var date = date
        while true {
            let time = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).time(includingFractionalSeconds: false)).filter(\.isNumber)
            let url = url("before-restore-\(Timestamp.day(from: date))-\(time.prefix(6))")
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return url }
            date += 1
        }
    }

    /// Newest first, with the copies from before a restore after the rest.
    public func list() -> [Backup] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // The names sort by date. A file's own date changes when it's copied.
        return urls.sorted { $0.lastPathComponent > $1.lastPathComponent }.compactMap { url in
            let name = url.lastPathComponent
            let isBeforeRestore = name.wholeMatch(of: /before-restore-\d{4}-\d{2}-\d{2}-\d{6}\.rosterbackup/) != nil
            guard isBeforeRestore || name.wholeMatch(of: /roster-\d{4}-\d{2}-\d{2}\.rosterbackup/) != nil else { return nil }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
            return Backup(
                url: url, date: attributes?[.modificationDate] as? Date ?? .distantPast, size: attributes?[.size] as? Int ?? 0,
                isBeforeRestore: isBeforeRestore)
        }
    }

    /// Deletes the oldest backups past `count`. Their age doesn't matter, so time away from Roster costs nothing.
    func prune(keeping count: Int) {
        let backups = list()
        let extra = backups.filter { !$0.isBeforeRestore }.dropFirst(max(count, 1))
            + backups.filter(\.isBeforeRestore).dropFirst(Self.copiesFromRestoresToKeep)
        for backup in extra { try? FileManager.default.removeItem(at: backup.url) }
    }

    private func url(_ name: String) -> URL { folder.appending(path: "\(name).\(Self.fileExtension)") }
}
