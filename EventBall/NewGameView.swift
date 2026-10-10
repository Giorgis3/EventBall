import SwiftUI

/// Form for a new match: opponent, home/away, half length, passes.
struct NewGameView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("myTeamName") private var myTeamName = "A.O. Kalamakiou"
    @AppStorage("lastHalfLengthMinutes") private var halfLength = 45

    @State private var opponent = ""
    @State private var weAreHome = true
    @State private var countPasses = false

    /// Called with the new match when the user taps Start.
    let onStart: (Match) -> Void

    private var opponentName: String { opponent.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Opponent") {
                    TextField("Team name", text: $opponent)
                        .textInputAutocapitalization(.words)
                }
                Section {
                    Picker("\(myTeamName) plays", selection: $weAreHome) {
                        Text("Home").tag(true)
                        Text("Away").tag(false)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("\(myTeamName) plays")
                } footer: {
                    Text("The home team is always on the left (blue).")
                }
                Section("Half length") {
                    Stepper("\(halfLength) minutes", value: $halfLength, in: 10...45, step: 5)
                }
                Section {
                    Toggle("Count passes", isOn: $countPasses)
                } footer: {
                    Text("Tap the team with the ball = completed pass, swipe up = failed pass. Can't be changed once the match has started.")
                }
            }
            .navigationTitle("New Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { start() }
                        .disabled(opponentName.isEmpty)
                }
            }
        }
    }

    private func start() {
        let match = Match(
            homeName: weAreHome ? myTeamName : opponentName,
            awayName: weAreHome ? opponentName : myTeamName,
            myTeamIsHome: weAreHome,
            halfLengthMinutes: halfLength,
            passesTracked: countPasses
        )
        onStart(match)
        dismiss()
    }
}
