/// A kind of link between two records. It reads one way from each end.
public struct LinkType: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// How it reads from the other end. The same as `name` if it's symmetric.
    public var inverseName: String
    public var isSymmetric: Bool
    /// Nil for any kind.
    public var fromKinds: Set<RecordKind>?
    public var toKinds: Set<RecordKind>?
    public var isBuiltIn: Bool
    /// Hidden types aren't offered for new links. The links that have them stay.
    public var isHidden: Bool

    /// How this reads for a record at one end of it.
    public func label(isForward: Bool) -> LinkLabel {
        LinkLabel(typeID: id, isForward: isForward || isSymmetric, text: isForward ? name : inverseName)
    }

    /// True if records of all these kinds can have a link that reads like this to a record of `other`'s kind.
    func fits(_ kinds: Set<RecordKind>, _ other: RecordKind, isForward: Bool) -> Bool {
        func fits(_ from: Set<RecordKind>, _ to: Set<RecordKind>) -> Bool {
            fromKinds.map(from.isSubset) ?? true && toKinds.map(to.isSubset) ?? true
        }
        let isFit = isForward ? fits(kinds, [other]) : fits([other], kinds)
        return isFit || (isSymmetric && fits([other], kinds))
    }

    /// Every way to link records of all these kinds to a record of another kind, in the order of `types`.
    public static func labels(in types: [LinkType], from kinds: Set<RecordKind>, to other: RecordKind) -> [LinkLabel] {
        types.filter { !$0.isHidden }.flatMap { type in
            (type.isSymmetric ? [true] : [true, false])
                .filter { type.fits(kinds, other, isForward: $0) }
                .map { type.label(isForward: $0) }
        }
    }
}

/// A link type as it reads from one end.
public struct LinkLabel: Hashable, Sendable {
    public var typeID: String
    /// True if it's read from the record the link goes from. Always true for a symmetric type.
    public var isForward: Bool
    public var text: String
}
