import Foundation
import RosterKit

extension RecordsModel {
    /// The Spectrum has no columns, so it has no list to export.
    var canExportList: Bool {
        guard !isClosed, !rows.isEmpty else { return false }
        if case .spectrum = section { return false }
        return true
    }

    /// File → Export List as CSV…
    func askToExportList() {
        guard canExportList, sheet == nil else { return }
        saveDrafts()
        let columns = layout.columns.filter(\.isVisible).map(\.id)
        sheet = .exporting(ExportModel(list: ListExport(columns: columns, rows: rows, levels: levels, fields: fields, issues: issues)))
    }

    /// File → Export Everything as JSON…
    func askToExportEverything() {
        guard !isClosed, sheet == nil else { return }
        saveDrafts()
        sheet = .exporting(ExportModel())
    }

    /// Asks for Touch ID, then where to save, then writes the file. Nothing is written if Roster locks or the sheet closes
    /// on the way.
    func runExport(_ model: ExportModel) {
        guard isShowing(model), model.step == .asking else { return }
        saveDrafts()
        let fields = fieldRepository, stances = stanceRepository, exports = exports
        model.start { [weak self] in
            guard let self, await confirmPresence(ExportModel.reason), isShowing(model) else { return }
            guard let url = await chooseExportFile(model.fileName(on: today), model.type), isShowing(model) else { return }
            model.beginWriting()
            let list = model.list?.catchingUp(levels: levels, fields: self.fields, issues: issues)
            let result = await ExportModel.data(list, fields: fields, stances: stances, exports: exports)
            guard isShowing(model) else { return }
            switch result {
            case .success(let data): model.finish(writing: data, to: url)
            case .failure: model.fail()
            }
        }
    }

    private func isShowing(_ model: ExportModel) -> Bool { !isClosed && sheet == .exporting(model) }
}
