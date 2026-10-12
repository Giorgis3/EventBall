import SwiftUI

/// Shown instead of the tagging screen or the report when a saved match can't be read.
/// Nothing here changes the stored data.
struct UnreadableMatchView: View {
    let match: Match

    var body: some View {
        ContentUnavailableView {
            Label("Can't open this match", systemImage: "exclamationmark.triangle")
        } description: {
            VStack(spacing: 12) {
                Text("This match can't be opened by this version of the app. Its data is kept unchanged.")
                Text("Go back and swipe left → Export to save a copy.")
                Text(match.readError ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("\(match.homeName) – \(match.awayName)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    let match = Match(homeName: "A.O. Kalamakiou", awayName: "Charavgiakos",
                      myTeamIsHome: true, halfLengthMinutes: 45, passesTracked: true)
    match.logData = Data("not a match".utf8)   // deliberately broken
    return NavigationStack {
        UnreadableMatchView(match: match)
    }
}
