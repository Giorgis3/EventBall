import Foundation
import SwiftData
import EventBallCore

/// One saved match on the phone.
/// Stores only raw data: the match details and the full event log (as JSON).
/// Stats are always calculated from the log, never stored.
@Model
final class Match {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    /// Team names as they were when the match was created (renaming your team later doesn't change old matches).
    var homeName: String
    var awayName: String
    /// Whether "my team" (from Settings) is the home team.
    var myTeamIsHome: Bool
    var halfLengthMinutes: Int
    /// The complete raw match (`MatchLog`) encoded as JSON.
    var logData: Data

    init(homeName: String, awayName: String, myTeamIsHome: Bool, halfLengthMinutes: Int, passesTracked: Bool) {
        var log = MatchLog()
        log.passesTracked = passesTracked
        self.id = log.id
        self.createdAt = .now
        self.homeName = homeName
        self.awayName = awayName
        self.myTeamIsHome = myTeamIsHome
        self.halfLengthMinutes = halfLengthMinutes
        self.logData = (try? JSONEncoder().encode(log)) ?? Data()
    }

    /// The event log, decoded from storage.
    var log: MatchLog {
        (try? JSONDecoder().decode(MatchLog.self, from: logData)) ?? MatchLog(id: id)
    }

    /// Stores a new version of the event log.
    func save(_ log: MatchLog) {
        if let data = try? JSONEncoder().encode(log) {
            logData = data
        }
    }

    /// The name shown for each side of the screen (home = left = engine's `.us`).
    func name(of team: Team) -> String {
        team == .us ? homeName : awayName
    }
}
