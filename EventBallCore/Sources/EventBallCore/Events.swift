import Foundation

/// The two sides of a match, from our point of view.
public enum Team: String, Codable, Hashable, Sendable, CaseIterable {
    case us
    case them

    public var opponent: Team { self == .us ? .them : .us }
}

/// Everything that can be tagged during a match.
///
/// What `MatchEvent.team` means depends on the type:
/// - `kickOff`, `possession`, `corner`, `throwIn`, `goalKick`: the team that gets the ball.
/// - `pass`: the team that passed (detail: completed / failed).
/// - `shot`, `goal`: the team that shot or scored.
/// - `foul`, `offside`, `card`: the team that committed it / was booked.
/// - `restart`: the team restarting play, or `nil` = the team that was awarded the restart.
/// - `deadBall`: no team (`nil`).
public enum EventType: String, Codable, Hashable, Sendable, CaseIterable {
    case kickOff
    case possession
    case pass
    case shot
    case goal
    case corner
    case foul
    case offside
    case throwIn
    case goalKick
    case card
    case restart
    case deadBall
}

/// Extra information for some event types: shot outcome, card color or pass outcome.
public enum EventDetail: String, Codable, Hashable, Sendable {
    case completed
    case failed
    case onTarget
    case offTarget
    case blocked
    case yellow
    case red
}

/// One tap, stored as it happened. Everything else is derived from a list of these.
public struct MatchEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// Period number: 1 = first half, 2 = second half.
    public var period: Int
    /// Seconds since the start of the period.
    public var time: TimeInterval
    public var type: EventType
    public var team: Team?
    public var detail: EventDetail?

    public init(
        id: UUID = UUID(),
        period: Int,
        time: TimeInterval,
        type: EventType,
        team: Team?,
        detail: EventDetail? = nil
    ) {
        self.id = id
        self.period = period
        self.time = time
        self.type = type
        self.team = team
        self.detail = detail
    }
}

/// How an event changes who has the ball.
public enum PossessionEffect: Hashable, Sendable {
    /// Possession stays as it was (shot on target or blocked, card).
    case unchanged
    /// The given team has the ball immediately (kick-off, possession).
    case give(Team)
    /// Ball out of play with no restart pending (injury, manual dead ball).
    /// Resumes at the next possession-setting tap.
    case dead
    /// Ball out of play until the given team restarts: on a `restart` tap,
    /// or automatically after the restart's timeout.
    case awaitRestart(Team)
    /// Play resumes. `nil` = the team that was awarded the restart.
    case resume(Team?)
}

extension MatchEvent {
    public var possessionEffect: PossessionEffect {
        switch type {
        case .deadBall:
            return .dead
        case .shot:
            // Off target: assume the ball went out for a goal kick to the other team.
            // If it was a corner instead, tapping Corner overrides this.
            guard detail == .offTarget, let team else { return .unchanged }
            return .awaitRestart(team.opponent)
        case .card:
            return .unchanged
        case .kickOff, .possession:
            guard let team else { return .unchanged }
            return .give(team)
        case .pass:
            // Completed: the passing team has (or keeps) the ball. Failed: the other team has it now.
            guard let team else { return .unchanged }
            return .give(detail == .failed ? team.opponent : team)
        case .corner, .throwIn, .goalKick:
            guard let team else { return .unchanged }
            return .awaitRestart(team)
        case .goal, .foul, .offside:
            // Scorer's opponent kicks off; offending team's opponent restarts.
            guard let team else { return .unchanged }
            return .awaitRestart(team.opponent)
        case .restart:
            return .resume(team)
        }
    }
}

/// How long the ball stays dead after each restart event if nobody taps Restart.
public struct RestartTimeouts: Codable, Hashable, Sendable {
    public var throwIn: TimeInterval = 10
    public var goalKick: TimeInterval = 20
    public var corner: TimeInterval = 25
    public var foul: TimeInterval = 20
    public var offside: TimeInterval = 20
    public var goal: TimeInterval = 45

    public init() {}

    public static let standard = RestartTimeouts()

    /// The timeout for a restart event type, or `nil` for types that don't start a restart.
    /// An off-target shot uses the goal kick timeout.
    public func timeout(for type: EventType) -> TimeInterval? {
        switch type {
        case .shot: return goalKick
        case .throwIn: return throwIn
        case .goalKick: return goalKick
        case .corner: return corner
        case .foul: return foul
        case .offside: return offside
        case .goal: return goal
        default: return nil
        }
    }
}
