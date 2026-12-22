import Foundation
import RosterKit
@testable import Roster

/// A real encrypted database in a temporary directory.
@MainActor
final class TestVault {
    let folder = FileManager.default.temporaryDirectory.appending(path: "RosterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let database: AppDatabase
    private let key = DatabaseKey.random()
    private var url: URL { folder.appending(path: "roster.sqlite") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        database = try AppDatabase(url: folder.appending(path: "roster.sqlite"), key: key)
    }

    /// Closes the database too. The records' observations keep it open otherwise, with 13 files each, until macOS lets the
    /// tests open no more. On the main thread, like locking, so it can't close in the middle of a read there.
    isolated deinit {
        try? database.close()
        try? FileManager.default.removeItem(at: folder)
    }

    var records: RecordRepository { RecordRepository(database) }
    var tags: TagRepository { TagRepository(database) }
    var links: LinkRepository { LinkRepository(database) }
    var fields: FieldRepository { FieldRepository(database) }
    var stances: StanceRepository { StanceRepository(database) }

    var interactions: InteractionRepository { InteractionRepository(database) }
    var drafts: DraftRepository { DraftRepository(database) }

    /// Links records to another one, reading from the records to it.
    func link(_ ids: [String], _ type: BuiltInLinkType, _ other: String, _ details: LinkDetails = LinkDetails()) throws {
        let label = try links.types().first { $0.id == type.id }!.label(isForward: true)
        _ = try links.link(ids, to: .record(other), as: label, details)
    }

    /// Adds a column. Nobody has anything in it yet.
    func addColumn(_ name: String, _ type: FieldType = .text, _ kind: RecordKind = .person, choices: [String] = []) throws -> CustomField {
        try fields.add(CustomField(kind: kind, name: name, type: type, choices: choices.map { .init(name: $0) }))
    }

    /// Makes records last changed on another day.
    func age(_ ids: [String], to date: Date) throws {
        _ = try RecordRepository(database, now: { date }).setText("sample-\(UUID().uuidString)@example.org", of: .email, for: ids)
    }

    func hideLinkType(_ id: String) throws { try links.setHidden(true, type: id) }

    /// Closes the database and opens it again, the way locking and unlocking do.
    func reopened() throws -> RecordRepository { RecordRepository(try reopenedDatabase()) }

    func reopenedDatabase() throws -> AppDatabase {
        try database.close()
        return try AppDatabase(url: url, key: key)
    }
}

/// Typing in the record that's open, which is all most tests need.
extension RecordsModel {
    var notes: String { detail.map { notes(of: $0) } ?? "" }
    func text(of field: RecordField) -> String { detail.map { text(of: field, in: $0) } ?? "" }
    func type(_ text: String, in field: RecordField) { if let detail { type(text, in: field, of: detail.id) } }
    func text(of field: CustomField) -> String { detail.map { text(of: .custom(field.id), in: $0) } ?? "" }
    func type(_ text: String, in field: CustomField) { if let detail { type(text, in: .custom(field.id), of: detail.id) } }
    /// What a cell of one of Drew's columns shows.
    func cellText(_ field: CustomField, _ recordID: String) -> String {
        fields.first { $0.id == field.id }?.text(values[field.id]?[recordID]) ?? "no column"
    }
    func draftNotes(_ text: String) { if let detail { draftNotes(text, of: detail.id) } }
    func discardDraft(of field: RecordField) { if let detail { discardDraft(of: field, in: detail.id) } }
}

/// A key store that never touches the Keychain.
final class FakeKeyStore: KeyStore {
    func hasKey() throws -> Bool { true }
    func loadKey(reason: String) async throws -> DatabaseKey { throw KeyStoreError.notFound }
    func saveKey(_ key: DatabaseKey) throws {}
    func deleteKey() throws {}
}

/// Waits for something that happens after a short delay. Gives up after 5 seconds.
@MainActor
func eventually(_ condition: () throws -> Bool) async throws -> Bool {
    for _ in 0..<250 {
        if try condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
    }
    return false
}
