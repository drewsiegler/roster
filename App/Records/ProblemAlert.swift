import SwiftUI

extension View {
    /// Says what went wrong. An alert on the window waits behind an open sheet until that closes, and whatever was typed
    /// in the sheet would be gone by then. So each sheet has its own, and the window's is for when there's no sheet.
    func showsProblems(of records: RecordsModel, if isInFront: Bool = true) -> some View {
        alert("Something went wrong", isPresented: Binding {
            isInFront && records.problem != nil
        } set: {
            if !$0, isInFront { records.problem = nil }
        }, presenting: records.problem) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }
}
