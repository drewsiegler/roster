/// Who shows up in Going Cold, and when. It's two numbers, because UserDefaults isn't encrypted.
struct GoingCold: Equatable {
    static let dayChoices = [30, 60, 90, 120, 180]

    /// Volunteer, to begin with.
    var minimumRank = 3
    var days = 90
}
