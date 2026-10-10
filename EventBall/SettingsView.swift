import SwiftUI

/// App settings: for now only your team's name.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("myTeamName") private var myTeamName = "A.O. Kalamakiou"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Team name", text: $myTeamName)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("My team")
                } footer: {
                    Text("Used for new matches. Matches already saved keep the names they had.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
