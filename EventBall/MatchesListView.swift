import SwiftUI
import SwiftData
import EventBallCore

/// Start screen: all saved matches, newest first.
struct MatchesListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Match.createdAt, order: .reverse) private var matches: [Match]

    @State private var path: [Match] = []
    @State private var showNewGame = false
    @State private var showSettings = false
    @State private var startedMatch: Match?
    @State private var matchToDelete: Match?
    @State private var exportFiles: [URL]?
    @State private var exportError: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(matches) { match in
                    NavigationLink(value: match) {
                        MatchRow(match: match)
                    }
                    .swipeActions {
                        Button {
                            matchToDelete = match
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)

                        Button {
                            export(match)
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .tint(.blue)
                    }
                }
            }
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView("No matches yet",
                                           systemImage: "soccerball",
                                           description: Text("Tap + to start a new game."))
                }
            }
            .navigationTitle("Matches")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewGame = true
                    } label: {
                        Label("New Game", systemImage: "plus")
                    }
                }
            }
            .navigationDestination(for: Match.self) { match in
                if !match.isReadable {
                    UnreadableMatchView(match: match)
                } else if match.log.periods.count >= 2 && match.log.periods.allSatisfy({ $0.length != nil }) {
                    MatchReportView(match: match)
                } else {
                    LiveTaggingView(match: match)
                }
            }
            .sheet(isPresented: $showNewGame, onDismiss: openStartedMatch) {
                NewGameView { match in
                    context.insert(match)
                    try? context.save()
                    startedMatch = match
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .confirmationDialog("Delete this match?",
                                isPresented: Binding(get: { matchToDelete != nil },
                                                     set: { if !$0 { matchToDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let match = matchToDelete {
                        context.delete(match)
                        try? context.save()
                    }
                    matchToDelete = nil
                }
            } message: {
                Text("The match and all its tagged events will be removed. This can't be undone.")
            }
            .sheet(isPresented: Binding(get: { exportFiles != nil },
                                        set: { if !$0 { exportFiles = nil } })) {
                ShareSheet(items: exportFiles ?? [])
                    .presentationDetents([.medium, .large])
            }
            .alert("Export failed",
                   isPresented: Binding(get: { exportError != nil },
                                        set: { if !$0 { exportError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    /// Creates the JSON + CSV files and opens the share sheet.
    private func export(_ match: Match) {
        do {
            exportFiles = try MatchExport.writeFiles(for: match)
        } catch {
            exportError = error.localizedDescription
        }
    }

    /// After New Game closes, go straight to the tagging screen of the new match.
    private func openStartedMatch() {
        if let match = startedMatch {
            path.append(match)
            startedMatch = nil
        }
    }
}

/// One row in the matches list: teams, date, score and status.
private struct MatchRow: View {
    let match: Match

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(match.homeName) – \(match.awayName)")
                    .font(.headline)
                Text(match.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if match.isReadable {
                let log = match.log
                let score = log.stats().score
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(score.us) – \(score.them)")
                        .font(.headline)
                        .monospacedDigit()
                    status(log)
                }
            } else {
                Text("Can't open")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func status(_ log: MatchLog) -> some View {
        if log.currentPeriod != nil {
            Text("LIVE")
                .font(.caption.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.red, in: Capsule())
                .foregroundStyle(.white)
        } else {
            Text(log.periods.isEmpty ? "Not started" : log.periods.count == 1 ? "Half-time" : "Full time")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
