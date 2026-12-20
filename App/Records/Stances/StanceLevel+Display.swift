import RosterKit
import SwiftUI

extension StanceLevel {
    /// From allies to opponents, the way menus list them.
    static let menuOrder = Array(allCases.reversed())

    var title: String {
        switch self {
        case .activeAlly: "Active ally"
        case .ally: "Ally"
        case .neutral: "Neutral"
        case .opponent: "Opponent"
        case .activeOpponent: "Active opponent"
        }
    }

    /// From orange to blue, which stay apart for people who can't tell red from green. The name is always there too.
    var color: Color {
        switch self {
        case .activeAlly: .blue
        case .ally: .cyan
        case .neutral: .gray
        case .opponent: .orange
        case .activeOpponent: .red
        }
    }
}

extension RecordMatch {
    /// What an issue's column is called in tables and filters.
    var stanceTitle: String { "Stance: \(name)" }
}

extension Stance {
    var date: Date? { Timestamp.date(fromDay: recordedOn) }
}
