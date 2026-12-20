import RosterKit

/// The places Drew jumped from, for Back and Forward. It's only ever in memory, and locking empties it.
struct History {
    /// A list, how it was filtered, and what was selected in it.
    struct Place: Equatable {
        var section: RecordsModel.Section
        var query: RecordQuery
        var searchText: String
        var selection: Set<String>
    }

    /// The latest is last.
    private(set) var back: [Place] = []
    private(set) var forward: [Place] = []

    /// Remembers where Drew was before opening a record.
    mutating func leave(_ place: Place) {
        back.append(place)
        if back.count > 50 { back.removeFirst() }
        forward = []
    }

    /// - Parameters:
    ///   - here: Where Drew is now.
    ///   - isWorthIt: False for a place that's gone. Those are dropped.
    /// - Returns: Where to go, or nil if there's nowhere.
    mutating func goBack(from here: Place, where isWorthIt: (Place) -> Bool) -> Place? {
        Self.move(from: &back, to: &forward, here, isWorthIt)
    }

    mutating func goForward(from here: Place, where isWorthIt: (Place) -> Bool) -> Place? {
        Self.move(from: &forward, to: &back, here, isWorthIt)
    }

    /// For when what a list was filtered by has changed.
    mutating func updateQueries(_ update: (RecordQuery) -> RecordQuery) {
        for index in back.indices { back[index].query = update(back[index].query) }
        for index in forward.indices { forward[index].query = update(forward[index].query) }
    }

    private static func move(from: inout [Place], to: inout [Place], _ here: Place, _ isWorthIt: (Place) -> Bool) -> Place? {
        while let place = from.popLast() {
            guard isWorthIt(place) else { continue }
            to.append(here)
            return place
        }
        return nil
    }
}
