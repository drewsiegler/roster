import SwiftUI

struct ColumnSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let records = model.records {
            ColumnList(records: records, columns: records.columnSettings).padding(20).id(records.id)
        }
    }
}
