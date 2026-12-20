import RosterKit
import SwiftUI

/// When to follow up with the open record. What it's about is the row below.
struct FollowUpRow: View {
    let records: RecordsModel
    let record: Record
    /// Saves what's typed and takes the cursor out of it, so ⌘Z can undo what happens next.
    let leaveTextField: () -> Void

    var body: some View {
        LabeledContent("Follow-up") {
            if let date = DateRow.date(record.row.followUpOn, isDay: true) {
                HStack(spacing: 8) {
                    DatePicker("Follow-up", selection: Binding { date } set: {
                        leaveTextField()
                        records.edit(.followUpOn, to: DateRow.text($0, isDay: true), for: [record.id])
                    }, displayedComponents: .date)
                        .labelsHidden()
                    Button("Done") {
                        leaveTextField()
                        records.finishFollowUps()
                    }
                }
                .fixedSize()
            } else {
                Button("Set Follow-up…") { records.askForFollowUp() }
            }
        }
    }
}
