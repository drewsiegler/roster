/// A list that Roster fills by itself. None of them has anything from the Archive in it.
public enum SmartList: Hashable, Sendable {
    /// Follow-ups that are overdue, or due by a week after this day.
    case followUps(today: String)
    /// People at this level or above who haven't been contacted since then, or ever.
    case goingCold(minimumRank: Int, since: String)
    /// Records changed or contacted since then.
    case recent(since: String)
}
