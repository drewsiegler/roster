import Foundation
import Observation
import RosterKit

/// What a sheet finds as Drew types a name. It holds every record's name, so it's made for one sheet, and `RecordsModel`
/// calls `forget()` when that closes.
@MainActor
@Observable
final class RecordSearch {
    enum Choice: Hashable {
        case record(RecordMatch)
        /// A record that doesn't exist yet, named with what's typed.
        case new(RecordKind)
    }

    var text = "" {
        didSet { if text != oldValue { find() } }
    }
    private(set) var matches: [RecordMatch] = []
    /// The highlighted one. It starts on the best match. With no match, nothing is made until Drew chooses it.
    var choice: Choice?
    /// What's typed, if a record can be made with it.
    var newName: String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return canCreate && !name.isEmpty ? name : nil
    }

    private var index: NameIndex
    private let canCreate: Bool
    private let excluded: String?

    /// - Parameter excluded: A record that's never offered.
    init(_ index: NameIndex, canCreate: Bool, excluding excluded: String? = nil) {
        self.index = index
        self.canCreate = canCreate
        self.excluded = excluded
    }

    var choices: [Choice] {
        matches.map(Choice.record) + (newName == nil ? [] : RecordKind.allCases.map(Choice.new))
    }

    /// Moves the highlight. It stops at the ends.
    func move(by step: Int) { choice = choices.moved(from: choice, by: step) }

    /// Lets go of every name. macOS can keep a closed sheet, and what its views hold, for as long as it likes.
    func forget() {
        index = .empty
        text = ""
        matches = []
        choice = nil
    }

    private func find() {
        matches = index.matches(text, limit: 51).filter { $0.id != excluded }
        if matches.count > 50 { matches.removeLast() }
        choice = matches.first.map(Choice.record)
    }
}

extension RecordSearch: Equatable {
    nonisolated static func == (a: RecordSearch, b: RecordSearch) -> Bool { a === b }
}
