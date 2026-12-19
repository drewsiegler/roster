/// A tag, and how many records that aren't archived have it.
public struct TagUse: Identifiable, Hashable, Sendable {
    public var tag: Tag
    public var count: Int

    public var id: String { tag.id }
}
