import SwiftUI

/// A placeholder until onboarding and the lock screen arrive in M1.
struct MainView: View {
    var body: some View {
        ContentUnavailableView(
            "Roster",
            systemImage: "person.2",
            description: Text("There's nothing here yet.")
        )
        .frame(minWidth: 480, minHeight: 320)
    }
}
