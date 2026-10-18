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
    /// Thirds row on the tagging screen: `true` = mirrored in the 1st half (home end on the right).
    /// The 2nd half is always the opposite, because teams change ends. Display only, not match data.
    var thirdsFlipped: Bool = false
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

    /// The event log, decoded from storage. Empty if the stored data can't be read – check `isReadable` first.
    var log: MatchLog {
        (try? JSONDecoder().decode(MatchLog.self, from: logData)) ?? MatchLog(id: id)
    }

    /// Why the stored log can't be read by this version of the app, or `nil` if it reads fine.
    var readError: String? {
        do {
            _ = try JSONDecoder().decode(MatchLog.self, from: logData)
            return nil
        } catch {
            return String(describing: error)
        }
    }

    var isReadable: Bool { readError == nil }

    /// Stores a new version of the event log.
    /// Never overwrites data this version can't read: it may be a real match saved by another version.
    func save(_ log: MatchLog) {
        guard isReadable, let data = try? JSONEncoder().encode(log) else { return }
        logData = data
    }

    /// The name shown for each side of the screen (home = left = engine's `.us`).
    func name(of team: Team) -> String {
        team == .us ? homeName : awayName
    }
}
