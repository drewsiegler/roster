import Foundation
import RosterKit

extension RecordsModel {
    /// Reads a spreadsheet or contact cards Drew chose or dropped on the window, and opens the Import sheet. A file that
    /// can't be imported says why, and what to do.
    func startImport(_ urls: [URL]) async {
        guard !isClosed, sheet == nil else { return }
        saveDrafts()
        let orgLabel = (try? linkRepository.types()).flatMap(ImportModel.orgLabel)
        let result = await ImportFile.contents(of: urls, orgLabel: orgLabel)
        // Roster may have locked, or another sheet opened, while the file was read.
        guard !isClosed, sheet == nil else { return }
        switch result {
        case .failure(let problem): self.problem = problem.message
        case .success(.rows(let rows)):
            let kind: RecordKind = if case .kind(let kind) = section { kind } else { .person }
            attempt(Problem.reading) {
                sheet = .importing(ImportModel(kind: kind, rows: rows, imports: imports, fields: fields, types: try linkRepository.types()))
            }
        case .success(.cards(let cards, let files)):
            attempt(Problem.reading) {
                sheet = .importing(ImportModel(cards: cards, files: files, orgLabel: orgLabel, imports: imports, fields: fields, types: try linkRepository.types()))
            }
        }
    }

    /// Makes a backup first, and imports nothing if that doesn't work.
    func runImport(_ model: ImportModel) {
        guard !isClosed, sheet == .importing(model), model.step == .previewing else { return }
        saveDrafts()
        do {
            try backUp()
        } catch {
            model.complaint = "Roster couldn’t make a backup first, so nothing was imported. Check that your Mac has free space, then try again."
            return
        }
        model.save { [weak self] undo in
            guard let self, !isClosed else { return }
            registerChange("Import", undo)
            catchUp(withColumns: undo.fieldIDs)
        }
    }

    /// Looks among the kind of records most of the look-alikes are.
    func findDuplicates(after model: ImportModel) {
        guard sheet == .importing(model) else { return }
        askToFindDuplicates(of: model.lookalikeKind)
    }

    /// Catches up with columns an import made, or that undo took away or brought back, and shows the ones that are there.
    func catchUp(withColumns ids: Set<String>) {
        guard !ids.isEmpty else { return }
        fieldsChanged()
        for field in fields where ids.contains(field.id) && !isShown(field) { setShown(true, field) }
    }
}
