import Foundation
import Observation
import EventBallCore

/// Holds the match being tagged and the half clock.
/// The clock is derived from the half's start date, so it stays right even if the phone locks.
/// (In memory only for now; saving comes in M3.)
@Observable
final class LiveMatchModel {
    private(set) var log = MatchLog()
    /// When the running half started; `nil` when no half is running.
    private(set) var halfStartedAt: Date?
    /// Increases on every recorded tap; the view vibrates when it changes.
    private(set) var tapCount = 0
    /// Whether the most recent tap was a goal (gets a stronger vibration).
    private(set) var lastTapWasGoal = false

    // MARK: Clock and halves

    var isRunning: Bool { halfStartedAt != nil }

    var currentHalf: Int? { log.currentPeriod }

    var nextHalf: Int { (log.periods.last?.index ?? 0) + 1 }

    /// Whether passes are tagged in this match. Can only be changed before the 1st half starts.
    var countPasses: Bool {
        get { log.passesTracked }
        set {
            guard log.periods.isEmpty else { return }
            log.passesTracked = newValue
        }
    }

    /// Two halves for now; extra time can come with match setup later.
    var canStartHalf: Bool { !isRunning && nextHalf <= 2 }

    func elapsed(at date: Date) -> TimeInterval {
        guard let start = halfStartedAt else { return log.periods.last?.length ?? 0 }
        return max(0, date.timeIntervalSince(start))
    }

    func startHalf(now: Date = .now) {
        guard canStartHalf, log.startPeriod() != nil else { return }
        halfStartedAt = now
        lastTapWasGoal = false
        tapCount += 1
    }

    func endHalf(now: Date = .now) {
        guard isRunning else { return }
        log.endPeriod(at: elapsed(at: now))
        halfStartedAt = nil
        lastTapWasGoal = false
        tapCount += 1
    }

    // MARK: Tagging

    /// Records an event in the running half.
    func tag(_ type: EventType, team: Team?, detail: EventDetail? = nil, now: Date = .now) {
        guard isRunning else { return }
        log.record(type, team: team, detail: detail, at: elapsed(at: now))
        lastTapWasGoal = (type == .goal)
        tapCount += 1
    }

    /// The big team button. Depending on the situation it means:
    /// kick-off (first tap of the half), restart (this team was awarded a restart),
    /// "this team won the ball", or – with passes on and this team on the ball – a completed pass.
    func tapPossession(_ team: Team, now: Date = .now) {
        guard isRunning else { return }
        let state = log.ballState(at: elapsed(at: now))
        if case let .awaitingRestart(awarded, _, _) = state, awarded == team {
            tag(.restart, team: nil, now: now)
        } else if !hasEventsInCurrentHalf {
            tag(.kickOff, team: team, now: now)
        } else if state.owner != team {
            tag(.possession, team: team, now: now)
        } else if countPasses {
            tag(.pass, team: team, detail: .completed, now: now)
        }
    }

    /// Swipe up on a team button: that team lost the ball with a pass.
    func failedPass(_ team: Team, now: Date = .now) {
        guard isRunning, countPasses else { return }
        tag(.pass, team: team, detail: .failed, now: now)
    }

    func undo() {
        if log.undo() != nil {
            lastTapWasGoal = false
            tapCount += 1
        }
    }

    // MARK: Derived

    var hasEventsInCurrentHalf: Bool {
        guard let half = currentHalf else { return false }
        return log.events.contains { $0.period == half }
    }

    var lastEvent: MatchEvent? { log.events.last }

    func ballState(at date: Date) -> BallState {
        log.ballState(at: elapsed(at: date))
    }

    /// Segments of the running half, or of the last finished one.
    func segmentsForStrip(at date: Date) -> [PossessionSegment] {
        guard let half = currentHalf ?? log.periods.last?.index else { return [] }
        return log.segments(period: half, currentTime: isRunning ? elapsed(at: date) : nil)
    }

    var score: (home: Int, away: Int) {
        let score = log.stats().score
        return (score.us, score.them)
    }

    var halfLabel: String {
        if let half = currentHalf {
            switch half {
            case 1: return "1st half"
            case 2: return "2nd half"
            default: return "Period \(half)"
            }
        }
        switch log.periods.count {
        case 0: return "Ready"
        case 1: return "Half-time"
        default: return "Full time"
        }
    }

    func describe(_ event: MatchEvent) -> String {
        var text = event.type.title
        if event.type == .pass {
            text += event.detail == .failed ? " ✗" : " ✓"
        } else if let detail = event.detail {
            text += " (\(detail.title))"
        }
        if let team = event.team { text += " · \(team.style.name)" }
        return text + " · \(clockText(event.time))"
    }
}
