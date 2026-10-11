import Foundation

/// A stretch of time in one period during which possession did not change.
public struct PossessionSegment: Hashable, Sendable {
    public var period: Int
    public var start: TimeInterval
    public var end: TimeInterval
    /// Team with the ball, or `nil` for ball out of play / not yet started.
    public var owner: Team?
    /// The event that ended this segment, or `nil` if the period ended.
    /// An automatic resume after a restart timeout shows as `.restart`.
    public var endedBy: EventType?
    /// The team of the event that ended this segment (e.g. the team that fouled or takes the throw-in).
    /// `nil` when the period ended, after an automatic resume, or when the event has no team.
    public var endedByTeam: Team?
    /// `true` when this segment began by an automatic resume (restart timeout),
    /// so its start time is an estimate rather than a tap.
    public var startEstimated: Bool

    public var duration: TimeInterval { end - start }

    public init(
        period: Int,
        start: TimeInterval,
        end: TimeInterval,
        owner: Team?,
        endedBy: EventType?,
        endedByTeam: Team? = nil,
        startEstimated: Bool = false
    ) {
        self.period = period
        self.start = start
        self.end = end
        self.owner = owner
        self.endedBy = endedBy
        self.endedByTeam = endedByTeam
        self.startEstimated = startEstimated
    }
}

/// Where the ball is at a moment in time.
public enum BallState: Hashable, Sendable {
    /// In play, with this team.
    case live(Team)
    /// Out of play, nothing pending (before kick-off, injury, manual dead ball).
    case dead
    /// Out of play, waiting for `team` to restart; resumes on its own at `autoResumeAt`.
    case awaitingRestart(team: Team, since: TimeInterval, autoResumeAt: TimeInterval)

    public var owner: Team? {
        if case .live(let team) = self { return team }
        return nil
    }
}

public enum PossessionEngine {
    /// Events sorted by time. Events at the same second keep the order they were recorded in.
    public static func ordered(_ events: [MatchEvent]) -> [MatchEvent] {
        events.enumerated()
            .sorted { a, b in
                a.element.time != b.element.time ? a.element.time < b.element.time : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Possession segments for one period, from second 0 to `end`.
    public static func segments(
        events: [MatchEvent],
        period: Int,
        end: TimeInterval,
        timeouts: RestartTimeouts = .standard
    ) -> [PossessionSegment] {
        run(events: events, period: period, until: end, timeouts: timeouts).segments
    }

    /// The ball state in a period at `time`.
    public static func state(
        events: [MatchEvent],
        period: Int,
        at time: TimeInterval,
        timeouts: RestartTimeouts = .standard
    ) -> BallState {
        run(events: events, period: period, until: time, timeouts: timeouts).state
    }

    private static func run(
        events: [MatchEvent],
        period: Int,
        until end: TimeInterval,
        timeouts: RestartTimeouts
    ) -> (segments: [PossessionSegment], state: BallState) {
        let periodEvents = ordered(events.filter { $0.period == period && $0.time <= end })
        var segments: [PossessionSegment] = []
        var state: BallState = .dead
        var segmentStart: TimeInterval = 0
        var segmentEstimated = false

        // Moves to a new state; a segment closes whenever the owner changes.
        func transition(to newState: BallState, at time: TimeInterval, cause: EventType, team: Team? = nil, estimated: Bool = false) {
            if newState.owner != state.owner {
                if time > segmentStart {
                    segments.append(PossessionSegment(
                        period: period, start: segmentStart, end: time,
                        owner: state.owner, endedBy: cause, endedByTeam: team, startEstimated: segmentEstimated
                    ))
                }
                segmentStart = time
                segmentEstimated = estimated
            }
            state = newState
        }

        // If a pending restart has timed out by `time`, resume play at its deadline.
        func resolveTimeout(upTo time: TimeInterval) {
            if case let .awaitingRestart(team, _, deadline) = state, deadline <= time {
                transition(to: .live(team), at: deadline, cause: .restart, estimated: true)
            }
        }

        for event in periodEvents {
            resolveTimeout(upTo: event.time)
            switch event.possessionEffect {
            case .unchanged:
                continue
            case .dead:
                transition(to: .dead, at: event.time, cause: event.type, team: event.team)
            case .give(let team):
                transition(to: .live(team), at: event.time, cause: event.type, team: event.team)
            case .awaitRestart(let team):
                let timeout = timeouts.timeout(for: event.type) ?? 0
                transition(
                    to: .awaitingRestart(team: team, since: event.time, autoResumeAt: event.time + timeout),
                    at: event.time, cause: event.type, team: event.team
                )
            case .resume(let team):
                if case let .awaitingRestart(awarded, _, _) = state {
                    transition(to: .live(team ?? awarded), at: event.time, cause: event.type, team: event.team)
                } else if let team {
                    transition(to: .live(team), at: event.time, cause: event.type, team: event.team)
                }
            }
        }
        resolveTimeout(upTo: end)

        if end > segmentStart {
            segments.append(PossessionSegment(
                period: period, start: segmentStart, end: end,
                owner: state.owner, endedBy: nil, startEstimated: segmentEstimated
            ))
        }
        return (segments, state)
    }
}
