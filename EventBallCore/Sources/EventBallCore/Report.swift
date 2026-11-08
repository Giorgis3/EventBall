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

// MARK: - Thirds (M7)

/// A third of the pitch at a moment of the half: from a zone tap or a set piece (automatic).
private struct ThirdMark {
    let time: TimeInterval
    let third: PitchThird
    /// `true` for a tap on the thirds row, `false` for an automatic third (kick-off, goal kick, corner…).
    let isTap: Bool
}

/// Where one sequence was played, from the thirds row and the automatic thirds of set pieces.
public struct ThirdsSequence: Hashable, Sendable {
    public var sequence: PlaySequence
    /// The third the sequence started in (`nil` = not known yet). A zone tap right after the start
    /// (within `MatchLog.zoneTapGrace`) wins over the third that was lit before ("tap the team, then the third").
    public var startThird: PitchThird?
    /// The third the ball was in when the sequence ended.
    public var endThird: PitchThird?
    /// Every third the ball was in during the sequence (start included).
    public var thirds: Set<PitchThird>
    /// The sequence began by winning the ball in open play: the other team's sequence had just ended
    /// on a lost pass or lost on the ball (not after a restart).
    public var wonInOpenPlay: Bool

    public var team: Team { sequence.team }
    public var reachedFinalThird: Bool { thirds.contains(.attacking(of: team)) }
    /// Got into the final third after starting outside it (a sequence starting there, e.g. from a corner, is not an entry).
    public var enteredFinalThird: Bool {
        guard let startThird else { return false }
        return reachedFinalThird && startThird != .attacking(of: team)
    }
    /// Build-up: the sequence started in the team's own third.
    public var startedInOwnThird: Bool { startThird == .defensive(of: team) }
    public var reachedMiddleThird: Bool { thirds.contains(.middle) || reachedFinalThird }
}

/// Thirds numbers for the report (whole match or one half). Times are ball-in-play seconds only.
public struct ThirdsSummary: Hashable, Sendable {
    /// Seconds with the ball in each third (both teams together).
    public var liveTime: [PitchThird: TimeInterval] = [:]
    /// Ball-in-play seconds before any third of the half was known.
    public var unknownTime: TimeInterval = 0
    /// Seconds on the ball per team in each third.
    public var onTheBall: [Team: [PitchThird: TimeInterval]] = [:]
    public var sequenceThirds: [ThirdsSequence] = []
    /// Taps on the thirds row (automatic thirds not counted).
    public var zoneTaps = 0
    /// Ball-in-play seconds where the third had not been set for more than `MatchLog.zoneStaleAfter` (or never).
    public var staleTime: TimeInterval = 0
    public var totalLiveTime: TimeInterval = 0

    public func time(_ team: Team, in third: PitchThird) -> TimeInterval { onTheBall[team]?[third] ?? 0 }

    /// Share of the ball-in-play time (where the third is known) that the ball spent in `third`.
    public func share(of third: PitchThird) -> Double? {
        let known = liveTime.values.reduce(0, +)
        return known > 0 ? (liveTime[third] ?? 0) / known : nil
    }

    /// Field tilt: `team`'s time on the ball in its attacking third, as a share of both teams' time on the ball
    /// in their attacking thirds.
    public func fieldTilt(_ team: Team) -> Double? {
        let mine = time(team, in: .attacking(of: team))
        let theirs = time(team.opponent, in: .attacking(of: team.opponent))
        return mine + theirs > 0 ? mine / (mine + theirs) : nil
    }

    public func sequences(of team: Team) -> [ThirdsSequence] { sequenceThirds.filter { $0.team == team } }
    public func finalThirdSequences(of team: Team) -> [ThirdsSequence] { sequences(of: team).filter(\.reachedFinalThird) }
    public func entries(of team: Team) -> Int { sequences(of: team).filter(\.enteredFinalThird).count }

    /// Share of the team's sequences that reached the final third.
    public func finalThirdShare(of team: Team) -> Double? {
        let all = sequences(of: team).count
        return all > 0 ? Double(finalThirdSequences(of: team).count) / Double(all) : nil
    }

    public func buildUps(of team: Team) -> [ThirdsSequence] { sequences(of: team).filter(\.startedInOwnThird) }

    public func ballWonInOpenPlay(by team: Team) -> Int { sequences(of: team).filter(\.wonInOpenPlay).count }
    /// Ball won in open play by `team` with the ball in `third`. (Won by one team = lost by the other.)
    public func ballWon(by team: Team, in third: PitchThird) -> Int {
        sequences(of: team).filter { $0.wonInOpenPlay && $0.startThird == third }.count
    }

    public var zoneTapsPerMinute: Double? { totalLiveTime > 0 ? Double(zoneTaps) / (totalLiveTime / 60) : nil }
    public var staleShare: Double? { totalLiveTime > 0 ? staleTime / totalLiveTime : nil }
}

extension MatchLog {
    /// A zone tap this soon after a sequence starts gives its start third (habit: tap the team, then the third).
    public static let zoneTapGrace: TimeInterval = 2
    /// Data quality: the lit third counts as out of date after this long without a zone tap or set piece.
    public static let zoneStaleAfter: TimeInterval = 20

    /// Thirds numbers for the whole match or one period, derived from zone taps and set pieces.
    /// Thirds are stored from my team's side, so this works the same whichever way the teams attacked.
    public func thirdsSummary(period: Int? = nil, currentTime: TimeInterval? = nil) -> ThirdsSummary {
        var summary = ThirdsSummary()
        let active = activeEvents
        for record in periods where period == nil || record.index == period {
            let p = record.index
            let periodEnd = end(of: record, currentTime: currentTime)
            let periodEvents = PossessionEngine.ordered(active.filter { $0.period == p && $0.time <= periodEnd })
            let marks = periodEvents.compactMap { e in
                e.pitchThird.map { ThirdMark(time: e.time, third: $0, isTap: e.type == .zone) }
            }
            summary.zoneTaps += periodEvents.filter { $0.type == .zone }.count

            for segment in segments(period: p, currentTime: currentTime) {
                guard let owner = segment.owner else { continue }
                summary.totalLiveTime += segment.duration
                Self.addThirdsTime(of: segment, owner: owner, marks: marks, to: &summary)
            }

            var previous: PlaySequence?
            for sequence in sequences(period: p, currentTime: currentTime) {
                let won = previous.map {
                    $0.team == sequence.team.opponent && $0.end == sequence.start
                        && ($0.ending == .badPass || $0.ending == .opponentWonIt)
                } ?? false
                summary.sequenceThirds.append(Self.thirds(of: sequence, marks: marks, wonInOpenPlay: won))
                previous = sequence
            }
        }
        return summary
    }

    /// Splits one live segment over the thirds the ball was in, and adds the out-of-date time.
    private static func addThirdsTime(of segment: PossessionSegment, owner: Team, marks: [ThirdMark],
                                      to summary: inout ThirdsSummary) {
        var i = marks.firstIndex { $0.time > segment.start } ?? marks.count
        var current: ThirdMark? = i > 0 ? marks[i - 1] : nil
        var t = segment.start
        while t < segment.end {
            let next = i < marks.count ? min(marks[i].time, segment.end) : segment.end
            if next > t {
                let span = next - t
                if let third = current?.third {
                    summary.liveTime[third, default: 0] += span
                    summary.onTheBall[owner, default: [:]][third, default: 0] += span
                } else {
                    summary.unknownTime += span
                }
                let staleFrom = current.map { max(t, $0.time + zoneStaleAfter) } ?? t
                if next > staleFrom { summary.staleTime += next - staleFrom }
            }
            t = next
            guard i < marks.count, marks[i].time <= segment.end else { break }
            current = marks[i]
            i += 1
        }
    }

    private static func thirds(of sequence: PlaySequence, marks: [ThirdMark], wonInOpenPlay: Bool) -> ThirdsSequence {
        let graceEnd = min(sequence.start + zoneTapGrace, sequence.end)
        let tappedRightAfter = marks.first { $0.isTap && $0.time > sequence.start && $0.time <= graceEnd }
        let litAtStart = marks.last { $0.time <= sequence.start }
        let start = tappedRightAfter?.third ?? litAtStart?.third
        let during = marks.filter { $0.time > sequence.start && $0.time <= sequence.end }
        var visited = Set(during.map(\.third))
        if let start { visited.insert(start) }
        return ThirdsSequence(sequence: sequence, startThird: start, endThird: during.last?.third ?? start,
                              thirds: visited, wonInOpenPlay: wonInOpenPlay)
    }
}
