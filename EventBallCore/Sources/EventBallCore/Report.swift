import Foundation

// Everything the match report needs beyond the basic stats:
// possessions (from winning the ball until the other team has it), sequences (a spell of play by one
// team, ended by the other team winning it, the ball going out, a foul or a stoppage),
// sequence summaries per team, and time windows.

/// How a possession ended (from the tap that gave the ball away).
public enum PossessionEnding: String, Codable, Hashable, Sendable, CaseIterable {
    /// Swipe up: a failed pass.
    case badPass
    /// The other team's button was tapped (tackle, interception, loose ball – we don't know which).
    case opponentWonIt
    /// Throw-in, goal kick or corner for the other team.
    case ballOut
    /// This team committed a foul.
    case foulCommitted
    case offside
    case shotOffTarget
    case goal
    /// Dead ball (injury, stoppage).
    case stoppage
    case endOfHalf
    case other
}

/// One possession: from winning the ball until the other team has it.
/// A restart for the same team (throw-in, free kick…) does not end it.
public struct Possession: Hashable, Sendable {
    public var period: Int
    public var team: Team
    public var start: TimeInterval
    public var end: TimeInterval
    /// Seconds the ball was in play during the possession (dead time inside it excluded).
    public var liveTime: TimeInterval
    public var completedPasses: Int
    public var failedPasses: Int
    /// Shot attempts (a goal tapped together with an on-target shot counts once).
    public var shots: Int
    public var goals: Int
    /// Completed passes before the first shot, or `nil` without a shot.
    public var passesBeforeFirstShot: Int?
    public var ending: PossessionEnding

    public var hasShot: Bool { shots > 0 }
}

/// How a sequence ended. A sequence ends whenever the ball goes dead or the other team gets it,
/// so (unlike a possession) it can end with something good for the team: a foul, corner or throw-in won.
public enum SequenceEnding: String, Codable, Hashable, Sendable, CaseIterable {
    /// Swipe up: a failed pass.
    case badPass
    /// The other team's button was tapped (tackle, interception, loose ball).
    case opponentWonIt
    /// Throw-in, goal kick or corner for the other team.
    case ballOut
    /// The other team fouled us: free kick for us.
    case foulWon
    case cornerWon
    case throwInWon
    case penaltyWon
    /// This team committed a foul.
    case foulCommitted
    case offside
    case shotOffTarget
    case goal
    /// Dead ball (injury, stoppage).
    case stoppage
    case endOfHalf
    case other
}

/// One sequence: a spell of live play by one team. It ends when the ball goes dead
/// (out, foul, offside, goal, stoppage) or the other team gets it.
/// E.g. 4 passes, throw-in won, 4 passes = two sequences of 4 passes, one possession.
public struct PlaySequence: Hashable, Sendable {
    public var period: Int
    public var team: Team
    public var start: TimeInterval
    public var end: TimeInterval
    /// Seconds of live ball (a sequence never contains dead time).
    public var liveTime: TimeInterval
    public var completedPasses: Int
    public var failedPasses: Int
    /// Shot attempts (a goal tapped together with an on-target shot counts once).
    public var shots: Int
    public var goals: Int
    /// Completed passes before the first shot, or `nil` without a shot.
    public var passesBeforeFirstShot: Int?
    public var ending: SequenceEnding

    public var hasShot: Bool { shots > 0 }
}

/// Sequence and passing numbers for one team.
public struct SequenceSummary: Hashable, Sendable {
    public var count = 0
    /// Average seconds of live ball per sequence.
    public var averageLength: TimeInterval?
    public var averageCompletedPasses: Double?
    /// Most completed passes in one sequence.
    public var longestPassingMove = 0
    /// Sequences with 0 · 1–2 · 3–5 · 6+ completed passes.
    public var lengthBuckets = [0, 0, 0, 0]
    public var endings: [SequenceEnding: Int] = [:]
    public var withShot = 0
    /// Sequences with a shot after 3 or more completed passes.
    public var withShotAfterThreePlusPasses = 0
    public var averagePassesBeforeShot: Double?

    public static let bucketLabels = ["0", "1–2", "3–5", "6+"]

    public init(_ sequences: [PlaySequence]) {
        count = sequences.count
        guard count > 0 else { return }
        averageLength = sequences.map(\.liveTime).reduce(0, +) / Double(count)
        averageCompletedPasses = Double(sequences.map(\.completedPasses).reduce(0, +)) / Double(count)
        longestPassingMove = sequences.map(\.completedPasses).max() ?? 0
        for q in sequences {
            let n = q.completedPasses
            lengthBuckets[n == 0 ? 0 : n <= 2 ? 1 : n <= 5 ? 2 : 3] += 1
            endings[q.ending, default: 0] += 1
        }
        let shooting = sequences.filter(\.hasShot)
        withShot = shooting.count
        withShotAfterThreePlusPasses = shooting.filter { ($0.passesBeforeFirstShot ?? 0) >= 3 }.count
        if !shooting.isEmpty {
            averagePassesBeforeShot = Double(shooting.compactMap(\.passesBeforeFirstShot).reduce(0, +)) / Double(shooting.count)
        }
    }
}

/// Time split inside one window of a period: each team's possession and ball out of play (seconds).
public struct WindowTime: Hashable, Sendable {
    public var period: Int
    public var start: TimeInterval
    public var end: TimeInterval
    public var us: TimeInterval = 0
    public var them: TimeInterval = 0
    public var dead: TimeInterval = 0
}

extension MatchLog {

    /// All possessions, in order, for the whole match or one period.
    public func possessions(period: Int? = nil, currentTime: TimeInterval? = nil) -> [Possession] {
        // Group the owned segments: a new possession starts when the other team gets the ball.
        var groups: [[PossessionSegment]] = []
        var lastOwner: [Int: Team] = [:]
        for segment in segments(period: period, currentTime: currentTime) {
            guard let owner = segment.owner else { continue }
            if lastOwner[segment.period] != owner {
                groups.append([segment])
                lastOwner[segment.period] = owner
            } else {
                groups[groups.count - 1].append(segment)
            }
        }

        let active = activeEvents
        return groups.compactMap { group in
            guard let first = group.first, let last = group.last, let team = first.owner else { return nil }
            let t = Self.tally(team: team, period: first.period, from: first.start, to: last.end, in: active)
            return Possession(
                period: first.period,
                team: team,
                start: first.start,
                end: last.end,
                liveTime: group.map(\.duration).reduce(0, +),
                completedPasses: t.completed,
                failedPasses: t.failed,
                shots: t.shots,
                goals: t.goals,
                passesBeforeFirstShot: t.passesBeforeFirstShot,
                ending: Self.ending(for: last.endedBy)
            )
        }
    }

    /// All sequences, in order, for the whole match or one period: one per stretch of live play by a team.
    public func sequences(period: Int? = nil, currentTime: TimeInterval? = nil) -> [PlaySequence] {
        let active = activeEvents
        return segments(period: period, currentTime: currentTime).compactMap { segment in
            guard let team = segment.owner else { return nil }
            let t = Self.tally(team: team, period: segment.period, from: segment.start, to: segment.end, in: active)
            return PlaySequence(
                period: segment.period,
                team: team,
                start: segment.start,
                end: segment.end,
                liveTime: segment.duration,
                completedPasses: t.completed,
                failedPasses: t.failed,
                shots: t.shots,
                goals: t.goals,
                passesBeforeFirstShot: t.passesBeforeFirstShot,
                ending: Self.sequenceEnding(for: segment, team: team)
            )
        }
    }

    /// Sequence summary for one team (whole match or one period).
    public func sequenceSummary(for team: Team, period: Int? = nil, currentTime: TimeInterval? = nil) -> SequenceSummary {
        SequenceSummary(sequences(period: period, currentTime: currentTime).filter { $0.team == team })
    }

    /// Passes, shots and goals by `team` between two times of a period.
    private static func tally(team: Team, period: Int, from start: TimeInterval, to end: TimeInterval, in events: [MatchEvent])
        -> (completed: Int, failed: Int, shots: Int, goals: Int, passesBeforeFirstShot: Int?) {
        let mine = events.filter { $0.period == period && $0.team == team && $0.time >= start && $0.time <= end }
        let firstShotTime = mine.filter { $0.type == .shot || $0.type == .goal }.map(\.time).min()
        return (
            completed: mine.filter { $0.type == .pass && $0.detail != .failed }.count,
            failed: mine.filter { $0.type == .pass && $0.detail == .failed }.count,
            shots: ShotCounter.attempts(of: team, in: mine).shots,
            goals: mine.filter { $0.type == .goal }.count,
            passesBeforeFirstShot: firstShotTime.map { shotTime in
                mine.filter { $0.type == .pass && $0.detail != .failed && $0.time < shotTime }.count
            }
        )
    }

    /// How the time between consecutive `edges` was split (possession per team and dead ball).
    public func timeInWindows(period: Int, edges: [TimeInterval], currentTime: TimeInterval? = nil) -> [WindowTime] {
        let segs = segments(period: period, currentTime: currentTime)
        return zip(edges, edges.dropFirst()).map { start, end in
            var window = WindowTime(period: period, start: start, end: end)
            for segment in segs {
                let overlap = max(0, min(segment.end, end) - max(segment.start, start))
                switch segment.owner {
                case .us: window.us += overlap
                case .them: window.them += overlap
                case nil: window.dead += overlap
                }
            }
            return window
        }
    }

    /// Window edges for a period: every `windowLength` seconds up to the regular half length,
    /// the last window running to the end of the period (stoppage time included).
    /// A final window shorter than half a window is merged into the previous one.
    public static func windowEdges(periodLength: TimeInterval, windowLength: TimeInterval, regularLength: TimeInterval) -> [TimeInterval] {
        guard periodLength > 0, windowLength > 0 else { return [0, max(periodLength, 0)] }
        var edges: [TimeInterval] = [0]
        var t = windowLength
        while t < regularLength && t < periodLength {
            edges.append(t)
            t += windowLength
        }
        if edges.count > 1, periodLength - edges[edges.count - 1] < windowLength / 2 {
            edges.removeLast()
        }
        edges.append(periodLength)
        return edges
    }

    /// How a sequence of `team` ended, from the event that closed its segment and whose event it was.
    private static func sequenceEnding(for segment: PossessionSegment, team: Team) -> SequenceEnding {
        let ours = segment.endedByTeam == team
        switch segment.endedBy {
        case nil: return .endOfHalf
        case .pass: return ours ? .badPass : .opponentWonIt
        case .possession, .kickOff: return .opponentWonIt
        case .throwIn: return ours ? .throwInWon : .ballOut
        case .corner: return ours ? .cornerWon : .ballOut
        case .goalKick: return ours ? .other : .ballOut
        case .foul: return ours ? .foulCommitted : .foulWon
        case .offside: return ours ? .offside : .other
        case .shot: return .shotOffTarget
        case .goal: return ours ? .goal : .other
        case .deadBall: return .stoppage
        case .penalty: return ours ? .penaltyWon : .foulCommitted
        default: return .other
        }
    }

    private static func ending(for cause: EventType?) -> PossessionEnding {
        switch cause {
        case nil: return .endOfHalf
        case .pass: return .badPass
        case .possession: return .opponentWonIt
        case .throwIn, .goalKick, .corner: return .ballOut
        case .foul: return .foulCommitted
        case .offside: return .offside
        case .shot: return .shotOffTarget
        case .goal: return .goal
        case .deadBall: return .stoppage
        case .penalty: return .foulCommitted
        default: return .other
        }
    }
}

/// Counts shot attempts so that "Shot on target" + "Goal" tapped together count as one shot.
enum ShotCounter {
    /// A goal within this many seconds of an on-target shot by the same team is the same attempt.
    static let pairingWindow: TimeInterval = 5

    static func attempts(of team: Team, in events: [MatchEvent]) -> (shots: Int, onTarget: Int) {
        let mine = events.filter { $0.team == team }
        let shots = mine.filter { $0.type == .shot }
        let goals = mine.filter { $0.type == .goal }
        let unpairedGoals = goals.filter { !isPaired($0, with: shots) }.count
        let onTarget = shots.filter { $0.detail == .onTarget }.count
        return (shots.count + unpairedGoals, onTarget + unpairedGoals)
    }

    /// Whether a goal was tapped together with an on-target shot (so it isn't a separate attempt).
    static func isPaired(_ goal: MatchEvent, with shots: [MatchEvent]) -> Bool {
        shots.contains {
            $0.period == goal.period && $0.detail == .onTarget && abs($0.time - goal.time) <= pairingWindow
        }
    }
}
