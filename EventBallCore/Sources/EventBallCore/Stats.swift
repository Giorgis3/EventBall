import Foundation

/// Totals for one team.
public struct TeamStats: Hashable, Sendable {
    /// Seconds with the ball (dead ball excluded).
    public var possessionTime: TimeInterval = 0
    /// Number of possessions. A possession only ends when the other team gets the ball,
    /// so a dead ball followed by a restart for the same team does not start a new one.
    public var possessions = 0
    public var shots = 0
    public var shotsOnTarget = 0
    public var goals = 0
    public var corners = 0
    public var fouls = 0
    public var offsides = 0
    public var throwIns = 0
    public var goalKicks = 0
    public var yellowCards = 0
    public var redCards = 0
    /// Penalties awarded to this team, and how many of them were scored.
    public var penaltiesWon = 0
    public var penaltiesScored = 0
    public var passes = 0
    public var passesCompleted = 0
    public var passesFailed = 0

    public init() {}

    /// Completed passes as a share of all passes (0...1), or `nil` with no passes.
    public var passAccuracy: Double? {
        passes > 0 ? Double(passesCompleted) / Double(passes) : nil
    }

    /// Average number of passes per possession, or `nil` with no possessions.
    public var passesPerPossession: Double? {
        possessions > 0 ? Double(passes) / Double(possessions) : nil
    }

    /// Average possession length in seconds, or `nil` with no possessions.
    public var averagePossession: TimeInterval? {
        possessions > 0 ? possessionTime / Double(possessions) : nil
    }
}

public struct MatchStats: Hashable, Sendable {
    public var us = TeamStats()
    public var them = TeamStats()
    /// Seconds with the ball out of play (restarts, dead ball, before kick-off).
    public var deadTime: TimeInterval = 0

    /// Effective playing time: seconds the ball was in play.
    public var liveTime: TimeInterval { us.possessionTime + them.possessionTime }

    public init() {}

    public subscript(team: Team) -> TeamStats {
        get { team == .us ? us : them }
        set { if team == .us { us = newValue } else { them = newValue } }
    }

    /// Share of live-ball time (0...1), or `nil` if nobody has had the ball yet.
    public func possessionShare(_ team: Team) -> Double? {
        let total = us.possessionTime + them.possessionTime
        guard total > 0 else { return nil }
        return self[team].possessionTime / total
    }

    public var score: (us: Int, them: Int) { (us.goals, them.goals) }

    /// Builds stats from segments and events. Both should already be filtered to the wanted period(s).
    public static func compute(segments: [PossessionSegment], events: [MatchEvent]) -> MatchStats {
        var stats = MatchStats()

        var lastOwnerByPeriod: [Int: Team] = [:]
        for segment in segments {
            guard let owner = segment.owner else {
                stats.deadTime += segment.duration
                continue
            }
            stats[owner].possessionTime += segment.duration
            if lastOwnerByPeriod[segment.period] != owner {
                stats[owner].possessions += 1
                lastOwnerByPeriod[segment.period] = owner
            }
        }

        for event in events {
            guard let team = event.team else { continue }
            switch event.type {
            case .shot:
                stats[team].shots += 1
                if event.detail == .onTarget { stats[team].shotsOnTarget += 1 }
            case .goal:
                // A goal is also a shot on target – unless it was tapped together with
                // an on-target shot (then that shot already counts as the attempt).
                stats[team].goals += 1
                let shots = events.filter { $0.team == team && $0.type == .shot }
                if !ShotCounter.isPaired(event, with: shots) {
                    stats[team].shots += 1
                    stats[team].shotsOnTarget += 1
                }
            case .corner:
                stats[team].corners += 1
            case .foul:
                stats[team].fouls += 1
            case .offside:
                stats[team].offsides += 1
            case .throwIn:
                stats[team].throwIns += 1
            case .goalKick:
                stats[team].goalKicks += 1
            case .card:
                if event.detail == .red { stats[team].redCards += 1 } else { stats[team].yellowCards += 1 }
            case .pass:
                stats[team].passes += 1
                if event.detail == .failed { stats[team].passesFailed += 1 } else { stats[team].passesCompleted += 1 }
            case .penalty:
                // A penalty is also a foul by the other team.
                stats[team].penaltiesWon += 1
                stats[team.opponent].fouls += 1
                if penaltyWasScored(event, in: events) { stats[team].penaltiesScored += 1 }
            case .kickOff, .possession, .restart, .deadBall, .longBall, .substitution, .zone:
                break
            }
        }
        return stats
    }
}

extension MatchStats {
    /// Whether the kick after a penalty was a goal: the first tap after it (ignoring Restart and cards)
    /// is the taker's goal, or the taker's on-target shot followed by their goal.
    static func penaltyWasScored(_ penalty: MatchEvent, in events: [MatchEvent]) -> Bool {
        guard let team = penalty.team else { return false }
        let ordered = PossessionEngine.ordered(events.filter { $0.period == penalty.period })
        guard let index = ordered.firstIndex(where: { $0.id == penalty.id }) else { return false }
        for event in ordered[(index + 1)...] where event.type != .restart && event.type != .card && !event.type.isMarker {
            if event.type == .goal && event.team == team { return true }
            if event.type == .shot && event.team == team && event.detail == .onTarget { continue }
            return false
        }
        return false
    }
}
