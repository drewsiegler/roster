import Foundation
import GRDB

/// Brings in records from a spreadsheet or contact cards. It only adds records: it never merges or changes one that's
/// there, and never merges two rows. Drew merges them afterwards, if he wants to.
public struct ImportRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date
    private let locale: Locale
    private let zone: TimeZone

    /// - Parameters:
    ///   - locale: How numbers and dates are written.
    ///   - zone: Where a date with no time zone is.
    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }, locale: Locale = .current, zone: TimeZone = .current) {
        self.database = database
        self.now = now
        self.locale = locale
        self.zone = zone
    }

    /// What each column most likely is, from its heading or else from what's in it.
    ///
    /// - Parameter rows: Without the headings.
    public func guess(_ headings: [String], rows: [[String]], for kind: RecordKind) throws -> [ImportTarget] {
        let (fields, types) = try database.read { (try FieldRepository.fetchFields($0), try LinkRepository.fetchTypes($0)) }
        let guess = ImportGuess(kind: kind, fields: fields, types: types, headings: headings, locale: locale, dates: dates)
        func values(_ index: Int) -> [String] { rows.map { index < $0.count ? $0[index] : "" } }
        var targets = headings.indices.map { guess.target($0, values: values($0)) }
        // With no headings at all, the first column of words is most likely the names.
        if headings.allSatisfy({ RecordRepository.cleaned($0) == nil }),
           let names = targets.indices.first(where: { [.newColumn(.text), .newColumn(.choice)].contains(targets[$0]) && ImportGuess.areWords(values($0)) }) {
            targets[names] = .field(.name)
        }
        return targets
    }

    /// - Parameter newColumns: From `ImportColumns.newColumns`. The preview finds their choices and makes their names unique.
    public func preview(_ records: [ImportedRecord], newColumns: [ImportPreview.NewColumn] = []) throws -> ImportPreview {
        try database.read { try ImportWork(locale: locale, dates: dates).preview(records, newColumns: newColumns, check: database.checkIsOpen, $0) }
    }

    /// Makes the records that aren't skipped, all in one transaction.
    ///
    /// - Parameters:
    ///   - tag: Given to every record it makes.
    ///   - progress: Called with the part that's done. Throw from it to stop, and nothing is saved.
    /// - Returns: What undoes it, which deletes what it made for good.
    @discardableResult
    public func run(_ preview: ImportPreview, tag: String? = nil, progress: (Double) throws -> Void = { _ in }) throws -> RowsChange {
        let timestamp = Timestamp.string(from: now())
        return try database.pool.write { db in
            try ImportWork(locale: locale, dates: dates).run(preview, tag: tag, at: timestamp, progress: progress, db)
        }
    }

    private var dates: ImportedDate { ImportedDate(locale: locale, zone: zone) }
}
