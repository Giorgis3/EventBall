import Foundation
import Observation
import SwiftData
import EventBallCore

/// Holds the match being tagged and the half clock.
/// The clock is derived from the half's real start time (stored in the log), so it stays right
/// even if the phone locks or the app is closed and reopened.
/// Every change is saved to the phone immediately.
@Observable
final class LiveMatchModel {
    let match: Match
    private(set) var log: MatchLog
    /// Increases on every recorded tap; the view vibrates when it changes.
    private(set) var tapCount = 0
    /// Whether the most recent tap was a goal (gets a stronger vibration).
    private(set) var lastTapWasGoal = false
    /// "Start half" was pressed: waiting for the kick-off tap, which starts the clock.
    /// Not saved: if the app closes while armed, just press Start again.
    private(set) var isArmed = false

    init(match: Match) {
        self.match = match
        self.log = match.log
    }

    /// Writes the current log to the phone's storage.
    private func persist() {
        match.save(log)
        try? match.modelContext?.save()
    }

    // MARK: Clock and halves

    /// When the running half started; `nil` when no half is running.
    var halfStartedAt: Date? {
        guard let period = log.periods.last, period.length == nil else { return nil }
        return period.startedAt ?? match.createdAt
    }

    var isRunning: Bool { halfStartedAt != nil }

    var currentHalf: Int? { log.currentPeriod }

    var nextHalf: Int { (log.periods.last?.index ?? 0) + 1 }

    /// Whether passes are tagged in this match (chosen in New Game).
    var countPasses: Bool { log.passesTracked }

    var halfLengthSeconds: TimeInterval { TimeInterval(match.halfLengthMinutes * 60) }

    /// Match clock for a moment in a half: "23:41", 2nd half from "45:00", stoppage time as "45+2".
    func matchClock(_ time: TimeInterval, half: Int) -> String {
        let length = halfLengthSeconds
        if half <= 2, length > 0, time >= length {
            let limit = Int(length) * half / 60
            return "\(limit)+\(Int((time - length) / 60) + 1)"
        }
        return clockText(TimeInterval(max(half - 1, 0)) * length + time)
    }

    /// The clock shown at the top of the screen.
    func clockLabel(at date: Date) -> String {
        if isArmed { return matchClock(0, half: nextHalf) }
        guard let half = currentHalf ?? log.periods.last?.index else { return clockText(0) }
        return matchClock(elapsed(at: date), half: half)
    }

    func name(of team: Team) -> String { match.name(of: team) }

    /// Two halves for now; extra time can come with match setup later.
    var canStartHalf: Bool { !isRunning && !isArmed && nextHalf <= 2 }

    func elapsed(at date: Date) -> TimeInterval {
        guard let start = halfStartedAt else { return log.periods.last?.length ?? 0 }
        return max(0, date.timeIntervalSince(start))
    }

    /// "Start half": the clock waits for the kick-off tap.
    func armHalf() {
        guard canStartHalf else { return }
        isArmed = true
        lastTapWasGoal = false
        tapCount += 1
    }

    /// Start pressed by mistake: back to waiting, nothing recorded.
    func cancelArm() {
        isArmed = false
    }

    /// The kick-off tap: starts the half now, with the kick-off at 0:00.
    private func kickOff(_ team: Team, now: Date) {
        guard isArmed else { return }
        isArmed = false
        guard log.startPeriod(startedAt: now) != nil else { return }
        log.record(.kickOff, team: team, at: 0, recordedAt: now)
        persist()
        lastTapWasGoal = false
        tapCount += 1
    }

    func endHalf(now: Date = .now) {
        guard isRunning else { return }
        log.endPeriod(at: elapsed(at: now), endedAt: now)
        persist()
        lastTapWasGoal = false
        tapCount += 1
    }

    // MARK: Tagging

    /// Records an event in the running half.
    func tag(_ type: EventType, team: Team?, detail: EventDetail? = nil, now: Date = .now) {
        guard isRunning else { return }
        log.record(type, team: team, detail: detail, at: elapsed(at: now), recordedAt: now)
        persist()
        lastTapWasGoal = (type == .goal)
        tapCount += 1
    }

    /// The big team button. Depending on the situation it means:
    /// kick-off (first tap of the half), restart (this team was awarded a restart),
    /// "this team won the ball", or – with passes on and this team on the ball – a completed pass.
    func tapPossession(_ team: Team, now: Date = .now) {
        if isArmed {
            kickOff(team, now: now)
            return
        }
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
        } else {
            // Tapped the team that already has the ball: kept as raw data (the engine ignores it).
            tag(.possession, team: team, now: now)
        }
    }

    enum PenaltyOutcome { case goal, saved, missed }

    /// The kick after a penalty, from the Goal / Saved / Missed box: records the restart and
    /// then the goal or shot at the same moment (two taps in the log, so Undo removes them one by one).
    func penaltyKick(_ outcome: PenaltyOutcome, team: Team, now: Date = .now) {
        guard isRunning else { return }
        let time = elapsed(at: now)
        log.record(.restart, team: nil, at: time, recordedAt: now)
        switch outcome {
        case .goal: log.record(.goal, team: team, at: time, recordedAt: now)
        case .saved: log.record(.shot, team: team, detail: .onTarget, at: time, recordedAt: now)
        case .missed: log.record(.shot, team: team, detail: .offTarget, at: time, recordedAt: now)
        }
        persist()
        lastTapWasGoal = (outcome == .goal)
        tapCount += 1
    }

    /// The team the thirds are named from (1 = its own end, 3 = the opponent's end).
    var myTeam: Team { match.myTeamIsHome ? .us : .them }

    /// Zone button: the ball is now in this third (stays until the next zone tap or set piece).
    func tagThird(_ third: PitchThird, now: Date = .now) {
        tag(.zone, team: myTeam, detail: third.detail(from: myTeam), now: now)
    }

    /// The half the screen is showing (running, armed, or the last one played).
    private var displayHalf: Int { currentHalf ?? (isArmed ? nextHalf : (log.periods.last?.index ?? 1)) }

    /// Thirds row as seen from the bench, left to right. Teams change ends at half-time,
    /// so the 2nd half is the mirror of the 1st.
    var thirdsLeftToRight: [PitchThird] {
        let mirrored = match.thirdsFlipped != (displayHalf % 2 == 0)
        let order: [PitchThird] = [.usEnd, .middle, .themEnd]
        return mirrored ? order.reversed() : order
    }

    /// ⇄ button: the row didn't match the pitch. Flips this half (and the next one follows).
    func flipThirds() {
        match.thirdsFlipped.toggle()
        try? match.modelContext?.save()
    }

    /// The third the ball is in now (from zone taps and set pieces).
    func currentThird(at date: Date) -> PitchThird? {
        guard isRunning else { return nil }
        return log.pitchThird(at: elapsed(at: date))
    }

    /// Swipe up on a team button: that team lost the ball with a pass.
    func failedPass(_ team: Team, now: Date = .now) {
        guard isRunning, countPasses else { return }
        tag(.pass, team: team, detail: .failed, now: now)
    }

    func undo() {
        if log.undo() != nil {
            persist()
            lastTapWasGoal = false
            tapCount += 1
        }
    }

    // MARK: Derived

    var hasEventsInCurrentHalf: Bool {
        guard let half = currentHalf else { return false }
        // Zone and substitution taps don't count: the first team tap is still the kick-off.
        return log.activeEvents.contains { $0.period == half && !$0.type.isMarker }
    }

    var lastEvent: MatchEvent? { log.activeEvents.last }

    /// Ball out of play with no restart pending (after Dead ball), once the half is under way.
    func isDeadBall(at date: Date) -> Bool {
        isRunning && hasEventsInCurrentHalf && ballState(at: date) == .dead
    }

    /// A penalty was given and the kick hasn't been tagged yet.
    func isPenaltyPending(at date: Date) -> Bool {
        let lastPlay = log.activeEvents.last(where: { !$0.type.isMarker })
        guard isRunning, lastPlay?.type == .penalty else { return false }
        if case .awaitingRestart = ballState(at: date) { return true }
        return false
    }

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
        if isArmed { return nextHalf == 1 ? "1st half" : nextHalf == 2 ? "2nd half" : "Period \(nextHalf)" }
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
        if let team = event.team { text += " · \(name(of: team))" }
        return text + " · \(matchClock(event.time, half: event.period))"
    }
}
