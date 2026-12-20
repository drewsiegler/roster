extension RecordsModel.Section {
    /// Lists that Roster fills by itself.
    static let smart: [Self] = [.followUps, .goingCold, .recent]

    /// Never a tag's name. This also shows in the menu bar, which screen-share protection can't hide.
    var title: String {
        switch self {
        case .kind(let kind): kind.plural
        case .followUps: "Follow-ups"
        case .goingCold: "Going Cold"
        case .recent: "Recently Touched"
        case .archive: "Archive"
        case .tag: "Tagged Records"
        }
    }

    var symbol: String {
        switch self {
        case .kind(let kind): kind.symbol
        case .followUps: "bell"
        case .goingCold: "snowflake"
        case .recent: "clock"
        case .archive: "archivebox"
        case .tag: "tag"
        }
    }
}
