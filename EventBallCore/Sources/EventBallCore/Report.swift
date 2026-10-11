import Foundation

// Everything the match report needs beyond the basic stats:
// possessions (with how they ended and their passes), summaries per team, and time windows.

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

/// Possession and passing-sequence numbers for one team.
public struct PossessionSummary: Hashable, Sendable {
    public var count = 0
    /// Average seconds of live ball per possession.
    public var averageLength: TimeInterval?
    public var averageCompletedPasses: Double?
    /// Most completed passes in one possession.
    public var longestPassingMove = 0
    /// Possessions with 0 · 1–2 · 3–5 · 6+ completed passes.
    public var lengthBuckets = [0, 0, 0, 0]
    public var endings: [PossessionEnding: Int] = [:]
    public var withShot = 0
    /// Possessions with a shot after 3 or more completed passes.
    public var withShotAfterThreePlusPasses = 0
    public var averagePassesBeforeShot: Double?

    public static let bucketLabels = ["0", "1–2", "3–5", "6+"]

    public init(_ possessions: [Possession]) {
        count = possessions.count
        guard count > 0 else { return }
        averageLength = possessions.map(\.liveTime).reduce(0, +) / Double(count)
        averageCompletedPasses = Double(possessions.map(\.completedPasses).reduce(0, +)) / Double(count)
        longestPassingMove = possessions.map(\.completedPasses).max() ?? 0
        for p in possessions {
            let n = p.completedPasses
            lengthBuckets[n == 0 ? 0 : n <= 2 ? 1 : n <= 5 ? 2 : 3] += 1
            endings[p.ending, default: 0] += 1
        }
        let shooting = possessions.filter(\.hasShot)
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
            let mine = active.filter {
                $0.period == first.period && $0.team == team && $0.time >= first.start && $0.time <= last.end
            }
            let firstShotTime = mine.filter { $0.type == .shot || $0.type == .goal }.map(\.time).min()
            let attempts = ShotCounter.attempts(of: team, in: mine)
            return Possession(
                period: first.period,
                team: team,
                start: first.start,
                end: last.end,
                liveTime: group.map(\.duration).reduce(0, +),
                completedPasses: mine.filter { $0.type == .pass && $0.detail != .failed }.count,
                failedPasses: mine.filter { $0.type == .pass && $0.detail == .failed }.count,
                shots: attempts.shots,
                goals: mine.filter { $0.type == .goal }.count,
                passesBeforeFirstShot: firstShotTime.map { shotTime in
                    mine.filter { $0.type == .pass && $0.detail != .failed && $0.time < shotTime }.count
                },
                ending: Self.ending(for: last.endedBy)
            )
        }
    }

    /// Possession summary for one team (whole match or one period).
    public func possessionSummary(for team: Team, period: Int? = nil, currentTime: TimeInterval? = nil) -> PossessionSummary {
        PossessionSummary(possessions(period: period, currentTime: currentTime).filter { $0.team == team })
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
