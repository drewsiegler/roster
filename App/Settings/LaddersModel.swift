import Foundation
import Observation
import RosterKit

/// The ladders in Settings. `RecordsModel` owns it, so locking empties it even if the Settings window is open.
@MainActor
@Observable
final class LaddersModel {
    struct Ladder: Hashable, Identifiable {
        var kind: RecordKind
        var isAdversarial = false

        var id: String { title }
        var title: String { isAdversarial ? "\(kind.plural) (Adversarial)" : kind.plural }
        static let all = [Ladder(kind: .person), Ladder(kind: .org), Ladder(kind: .org, isAdversarial: true)]
    }

    enum Sheet: Identifiable, Equatable {
        /// - Parameter above: A rank. Nil for the bottom.
        case add(Ladder, above: Int?)
        case remove(LevelUse)

        var id: String {
            switch self {
            case .add: "add"
            case .remove(let use): use.id
            }
        }
    }

    private(set) var uses: [LevelUse] = []
    /// The ID of the level that the cursor is in, or was in last. Add and Remove act on it.
    var currentID: String?
    /// Goes up when the cursor should go to the current level.
    private(set) var cursorRequests = 0
    var sheet: Sheet?
    /// Something that went wrong, in words for Drew.
    private(set) var problem: String?
    /// Names being typed. A level that changes meanwhile has another key, so its draft can't end up on another level.
    private var drafts: [EngagementLevel: String] = [:]
    /// Called after each change, with nil for a new name.
    @ObservationIgnored var onChange: (LadderChange?) -> Void = { _ in }
    @ObservationIgnored private let repository: LadderRepository
    @ObservationIgnored private var isClosed = false

    init(_ repository: LadderRepository) { self.repository = repository }

    /// Keeps `uses` up to date while the tab shows. Ends when Roster locks.
    func follow() async {
        do {
            for try await uses in repository.observeLevels() where !isClosed { self.uses = uses }
        } catch {
            if !isClosed { problem = RecordsModel.Problem.reading }
        }
    }

    /// Saves a name that's being typed, so it has to come before the database closes.
    func close() {
        guard !isClosed else { return }
        saveNames()
        isClosed = true
        uses = []
        drafts = [:]
        currentID = nil
        sheet = nil
        problem = nil
    }

    /// The strongest is first.
    func levels(of ladder: Ladder) -> [LevelUse] {
        uses.filter { $0.level.kind == ladder.kind && $0.level.isAdversarial == ladder.isAdversarial }
            .sorted { abs($0.level.rank) > abs($1.level.rank) }
    }

    var current: LevelUse? { uses.first { $0.id == currentID } }

    // MARK: Names

    func text(_ level: EngagementLevel) -> String { drafts[level] ?? level.name }

    func type(_ text: String, for level: EngagementLevel) {
        guard !isClosed else { return }
        drafts[level] = text == level.name ? nil : text
    }

    func discardNames() { drafts = [:] }

    /// Saves what's been typed. A name that can't be used goes back to the old one.
    func saveNames() {
        let typed = drafts
        drafts = [:]
        guard !isClosed, !typed.isEmpty else { return }
        problem = nil
        for (level, name) in typed {
            do {
                let name = try repository.rename(level, to: name)
                // Shows the new name now, and not the old one until the list catches up.
                if let index = uses.firstIndex(where: { $0.level == level }) { uses[index].level.name = name }
                onChange(nil)
            } catch LadderError.emptyName {
                problem = "A level needs a name, so it didn’t change."
            } catch LadderError.nameTaken {
                problem = "Another level is already called that, so the name didn’t change. Choose a different one."
            } catch {
                problem = Self.complaint(error)
            }
        }
    }

    // MARK: Adding and removing

    /// Starts above the current level.
    func askToAdd() {
        saveNames()
        let level = current?.level
        let ladder = level.map { Ladder(kind: $0.kind, isAdversarial: $0.isAdversarial) } ?? Ladder.all[0]
        sheet = .add(ladder, above: level?.rank ?? levels(of: ladder).first?.level.rank)
    }

    /// - Returns: What's wrong, or nil if it's added.
    func add(_ name: String, to ladder: Ladder, above rank: Int?) -> String? {
        guard !isClosed else { return RecordsModel.Problem.saving }
        do {
            let change = try repository.add(name, above: rank, adversarial: ladder.isAdversarial, kind: ladder.kind)
            problem = nil
            onChange(change)
            moveCursor(to: EngagementLevel(kind: ladder.kind, rank: (rank ?? 0) + (ladder.isAdversarial ? -1 : 1), name: name))
            return nil
        } catch {
            return Self.complaint(error)
        }
    }

    func canRemove(_ use: LevelUse) -> Bool {
        let level = use.level
        return level.isAdversarial || levels(of: Ladder(kind: level.kind)).count > 1
    }

    /// Asks where its records go, if it has any.
    func askToRemove(_ use: LevelUse) {
        guard !isClosed else { return }
        saveNames()
        guard canRemove(use) else {
            problem = "\(use.level.kind.plural) need at least one level. Rename this one instead."
            return
        }
        // The list can be a moment behind.
        do {
            var use = use
            use.level.name = uses.first { $0.id == use.id }?.level.name ?? use.level.name
            use.count = try repository.countUsing(use.level)
            if use.count > 0 { sheet = .remove(use) } else { remove(use, movingTo: nil) }
        } catch {
            problem = Self.complaint(error)
        }
    }

    /// Where a level's records can go: the same ladder, strongest first, or no level. 0 is no level.
    func destinations(for use: LevelUse) -> [(value: Int, name: String)] {
        levels(of: Ladder(kind: use.level.kind, isAdversarial: use.level.isAdversarial))
            .filter { $0.id != use.id }.map { (value: $0.level.rank, name: $0.level.name) } + [(value: 0, name: "No level")]
    }

    /// The next level down. For the bottom one that's no level, which is 0.
    func firstDestination(for use: LevelUse) -> Int { use.level.rank - use.level.rank.signum() }

    /// - Parameter rank: Nil for no level.
    func remove(_ use: LevelUse, movingTo rank: Int?) {
        guard !isClosed else { return }
        problem = nil
        do {
            let change = try repository.remove(use.level, movingTo: rank)
            onChange(change)
            // The next one down has the cursor now, or the new bottom one.
            let down = use.level.rank - use.level.rank.signum()
            moveCursor(to: EngagementLevel(kind: use.level.kind, rank: down == 0 ? use.level.rank : down, name: ""))
        } catch {
            problem = Self.complaint(error)
        }
    }

    private func moveCursor(to level: EngagementLevel) {
        currentID = level.id
        cursorRequests += 1
    }

    private static func complaint(_ error: any Error) -> String {
        switch error as? LadderError {
        case .emptyName: "Type a name."
        case .nameTaken: "Another level is already called that. Choose a different name."
        case .full: "A ladder holds up to \(LadderRepository.limit) levels. Remove one first."
        case .lastLevel: "This ladder needs at least one level."
        case .gone: "That level has changed. Try again."
        case nil: RecordsModel.Problem.saving
        }
    }
}
