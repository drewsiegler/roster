import Foundation

/// Records that may be the same.
public struct DuplicateGroup: Identifiable, Equatable, Sendable {
    /// From the surest to the least sure.
    public enum Reason: Int, Comparable, Sendable {
        case email, phone, name, similarName

        public static func < (a: Reason, b: Reason) -> Bool { a.rawValue < b.rawValue }
    }

    /// In name order.
    public var ids: [String]
    /// In the order of `ids`.
    public var names: [String]
    public var reason: Reason

    public var id: String { ids.joined(separator: " ") }
}

/// Finds records that may be the same, by what they have in common. It only makes a list: nothing is merged unless Drew
/// merges it.
struct DuplicateFinder {
    struct Candidate {
        var id: String
        var name: String
        var email: String?
        var phone: String?
        var notes: String
    }

    /// Two records, the smaller ID first.
    struct Pair: Hashable {
        let first: String, second: String

        init(_ a: String, _ b: String) { (first, second) = a < b ? (a, b) : (b, a) }
    }

    /// - Parameters:
    ///   - candidates: In the order they were made.
    ///   - apart: Pairs Drew said aren't the same. They're never in one group, whoever else is like both of them.
    /// - Returns: The surest first.
    static func groups(_ candidates: [Candidate], of kind: RecordKind, apart: Set<Pair>) -> [DuplicateGroup] {
        var parent = Array(candidates.indices), reasons: [Int: DuplicateGroup.Reason] = [:]
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { (parent[index], index) = (parent[parent[index]], parent[index]) }
            return index
        }
        // By the first of each group, the ones in it that have someone to stay apart from.
        var wary: [Int: [Int]] = [:]
        if !apart.isEmpty {
            let ids = Set(apart.flatMap { [$0.first, $0.second] })
            for index in candidates.indices where ids.contains(candidates[index].id) { wary[index] = [index] }
        }
        func join(_ a: Int, _ b: Int, _ reason: DuplicateGroup.Reason) {
            let (first, second) = (root(a), root(b))
            if first != second {
                if let some = wary[first], let others = wary[second] {
                    guard !some.contains(where: { one in others.contains { apart.contains(Pair(candidates[one].id, candidates[$0].id)) } }) else { return }
                }
                parent[second] = first
                if let others = wary.removeValue(forKey: second) { wary[first, default: []] += others }
            }
            reasons[first] = [reasons[first], reasons[second], reason].compactMap(\.self).min()
        }

        let tokens = candidates.map { Self.tokens($0.name, isPerson: kind == .person) }
        // Last name first for people, as the list sorts them. Comparing these is much quicker than comparing names.
        let order = tokens.map { kind == .person ? ([$0.last ?? ""] + $0.dropLast()).joined(separator: " ") : $0.joined(separator: " ") }
        func byName(_ a: Int, _ b: Int) -> Bool { (order[a], a) < (order[b], b) }
        let keys: [(DuplicateGroup.Reason, (Int) -> [String])] = [
            (.email, { emails(candidates[$0]) }), (.phone, { phones(candidates[$0]) }),
            (.name, { tokens[$0].isEmpty ? [] : [tokens[$0].joined(separator: " ")] }),
        ]
        for (reason, keys) in keys {
            var buckets: [String: [Int]] = [:]
            for index in candidates.indices { for key in Set(keys(index)) { buckets[key, default: []].append(index) } }
            // An office's main line or a family's email says nothing about who's who, and the group couldn't be merged.
            let shared = buckets.values.filter { $0.count > 1 && (reason == .name || $0.count <= Merge.limit) }
            // In the order they were made, because with two kept apart, whoever is joined first decides the groups.
            for bucket in shared.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
                for (offset, a) in bucket.enumerated() { for b in bucket[(offset + 1)...] { join(a, b, reason) } }
            }
        }

        let together = Dictionary(grouping: candidates.indices, by: root).values.filter { $0.count > 1 }
        var groups = together.map { members in
            let members = members.sorted(by: byName)
            let group = DuplicateGroup(ids: members.map { candidates[$0].id }, names: members.map { candidates[$0].name }, reason: reasons[root(members[0])]!)
            return (first: members[0], group: group)
        }
        if kind == .person {
            let grouped = Set(together.joined())
            groups += similar(candidates, tokens, among: Set(candidates.indices).subtracting(grouped), apart: apart, byName)
        }
        return groups.sorted { $0.group.reason != $1.group.reason ? $0.group.reason < $1.group.reason : byName($0.first, $1.first) }.map(\.group)
    }

    /// Two at a time, so Jo Lee doesn't put Jordan Lee and Joanna Lee together.
    private static func similar(
        _ candidates: [Candidate], _ tokens: [[String]], among left: Set<Int>, apart: Set<Pair>, _ byName: (Int, Int) -> Bool
    ) -> [(first: Int, group: DuplicateGroup)] {
        var byLastName: [String: [Int]] = [:]
        for index in left.sorted() where tokens[index].count > 1 { byLastName[tokens[index].last!, default: []].append(index) }
        var pairs: [(first: Int, group: DuplicateGroup)] = []
        for bucket in byLastName.values {
            for (offset, a) in bucket.enumerated() {
                for b in bucket[(offset + 1)...] where tokens[a] != tokens[b] && !apart.contains(Pair(candidates[a].id, candidates[b].id)) {
                    let (first, second) = (tokens[a][0], tokens[b][0])
                    guard first.hasPrefix(second) || second.hasPrefix(first) else { continue }
                    let (one, other) = byName(a, b) ? (a, b) : (b, a)
                    let group = DuplicateGroup(ids: [candidates[one].id, candidates[other].id], names: [candidates[one].name, candidates[other].name], reason: .similarName)
                    pairs.append((one, group))
                }
            }
        }
        return pairs
    }

    /// The words of a name, without case, accents or punctuation. A person's "Lee, Jordan" is "jordan lee".
    static func tokens(_ name: String, isPerson: Bool) -> [String] {
        var name = name
        if isPerson, let comma = name.firstIndex(of: ",") { name = String(name[name.index(after: comma)...]) + " " + name[..<comma] }
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let plain = String(folded.compactMap { $0.isLetter || $0.isNumber ? $0 : ".'’".contains($0) ? nil : " " })
        return plain.split(separator: " ").map(String.init)
    }

    static func emails(_ candidate: Candidate) -> [String] {
        ([candidate.email].compactMap(\.self) + listed(.email, in: candidate.notes)).map { $0.lowercased() }
    }

    static func phones(_ candidate: Candidate) -> [String] {
        ([candidate.phone].compactMap(\.self) + listed(.phone, in: candidate.notes)).compactMap(SameValue.phone)
    }

    /// What's under "Other contact info".
    private static func listed(_ field: RecordField, in notes: String) -> [String] {
        guard notes.contains("Other contact info") else { return [] }
        return OtherContactInfo(notes: notes).lines.filter { $0.field == field }.map(\.value)
    }
}
