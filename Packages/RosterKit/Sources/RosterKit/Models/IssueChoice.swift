/// The issue a stance is on.
public enum IssueChoice: Hashable, Sendable {
    /// A record's ID.
    case existing(String)
    /// One that's made along with the stance.
    case new(name: String)
}
