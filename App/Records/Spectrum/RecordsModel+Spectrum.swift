import RosterKit

/// Opening an issue's Spectrum, which takes the table's place in the window.
extension RecordsModel {
    /// The issue whose Spectrum is showing.
    var spectrumIssueID: String? { if case .spectrum(let id) = section { id } else { nil } }

    var canOpenSpectrum: Bool { detail?.kind == .issue }

    /// Back returns to the list it was opened from.
    func openSpectrum() {
        guard !isClosed, let detail, canOpenSpectrum else { return }
        saveDrafts()
        history.leave(here)
        section = .spectrum(detail.id)
    }
}
