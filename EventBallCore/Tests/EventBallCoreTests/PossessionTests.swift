import Foundation
import Testing
@testable import EventBallCore

extension RestartTimeouts {
    /// The original timeouts the rule tests were written with (throw-in 10 s, goal 45 s, …).
    static var v1: RestartTimeouts {
        var t = RestartTimeouts()
        t.throwIn = 10; t.goalKick = 20; t.corner = 25; t.foul = 20; t.offside = 20; t.goal = 45
        return t
    }
}

private func approx(_ a: Double?, _ b: Double, tolerance: Double = 0.0001) -> Bool {
    guard let a else { return false }
    return abs(a - b) < tolerance
}

/// A full scripted half (3 minutes) with known answers. Default timeouts
/// (throw-in 10 s, corner 25 s, foul 20 s, offside 20 s, goal 45 s).
///
///   0  kick-off us
///  45  possession them
///  60  shot them (on target)       – no change
///  62  corner them                 → dead, waiting for them
///  68  restart                     → them
///  70  foul by them                → dead, waiting for us
///  78  restart                     → us
///  95  throw-in us                 → dead; no restart tap, resumes at 105
/// 130  goal us                     → dead, waiting for them
/// 135  kick-off them               → them
/// 150  offside them                → dead, waiting for us
/// 152  restart                     → us
/// 165  yellow card them            – no change
/// 175  dead ball (injury)          → dead, no timeout
/// 180  end of half
private func scriptedHalf() -> MatchLog {
    var log = MatchLog(restartTimeouts: .v1)
    log.startPeriod()
    log.record(.kickOff, team: .us, at: 0)
    log.record(.possession, team: .them, at: 45)
    log.record(.shot, team: .them, detail: .onTarget, at: 60)
    log.record(.corner, team: .them, at: 62)
    log.record(.restart, team: nil, at: 68)
    log.record(.foul, team: .them, at: 70)
    log.record(.restart, team: nil, at: 78)
    log.record(.throwIn, team: .us, at: 95)
    log.record(.goal, team: .us, at: 130)
    log.record(.kickOff, team: .them, at: 135)
    log.record(.offside, team: .them, at: 150)
    log.record(.restart, team: nil, at: 152)
    log.record(.card, team: .them, detail: .yellow, at: 165)
    log.record(.deadBall, team: nil, at: 175)
    log.endPeriod(at: 180)
    return log
}

@Suite("Scripted half")
struct ScriptedHalfTests {
    let log = scriptedHalf()

    @Test func segmentsFollowTheRules() {
        let segments = log.segments()
        let owners: [Team?] = [.us, .them, nil, .them, nil, .us, nil, .us, nil, .them, nil, .us, nil]
        let starts: [TimeInterval] = [0, 45, 62, 68, 70, 78, 95, 105, 130, 135, 150, 152, 175]
        let ends: [TimeInterval] = [45, 62, 68, 70, 78, 95, 105, 130, 135, 150, 152, 175, 180]
        let endedBy: [EventType?] = [
            .possession, .corner, .restart, .foul, .restart, .throwIn, .restart,
            .goal, .kickOff, .offside, .restart, .deadBall, nil,
        ]
        #expect(segments.map(\.owner) == owners)
        #expect(segments.map(\.start) == starts)
        #expect(segments.map(\.end) == ends)
        #expect(segments.map(\.endedBy) == endedBy)
        // Only the segment after the untapped throw-in has an estimated start.
        #expect(segments.map(\.startEstimated) == segments.indices.map { $0 == 7 })
    }

    @Test func possessionTimeShareAndPlayingTime() {
        let stats = log.stats()
        #expect(stats.us.possessionTime == 110)
        #expect(stats.them.possessionTime == 34)
        #expect(stats.deadTime == 36)
        #expect(stats.liveTime == 144)
        #expect(approx(stats.possessionShare(.us), 110.0 / 144.0))
        #expect(approx(stats.possessionShare(.them), 34.0 / 144.0))
    }

    @Test func possessionCountIgnoresRestartsForSameTeam() {
        let stats = log.stats()
        #expect(stats.us.possessions == 3)
        #expect(stats.them.possessions == 2)
        #expect(approx(stats.us.averagePossession, 110.0 / 3.0))
        #expect(approx(stats.them.averagePossession, 17))
    }

    @Test func eventCounts() {
        let stats = log.stats()
        #expect(stats.them.shots == 1)
        #expect(stats.them.shotsOnTarget == 1)
        #expect(stats.them.corners == 1)
        #expect(stats.them.fouls == 1)
        #expect(stats.them.offsides == 1)
        #expect(stats.them.yellowCards == 1)
        #expect(stats.us.throwIns == 1)
        #expect(stats.us.goals == 1)
        #expect(stats.score.us == 1)
        #expect(stats.score.them == 0)
    }
}

@Suite("Possession rules")
struct PossessionRuleTests {
    @Test func simpleSplitGivesTwoThirds() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.possession, team: .them, at: 60)
        log.endPeriod(at: 90)
        #expect(approx(log.stats().possessionShare(.us), 2.0 / 3.0))
    }

    @Test func foulRightAfterCornerAtSameSecond() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .them, at: 0)
        log.record(.corner, team: .us, at: 10)
        log.record(.foul, team: .us, at: 10)   // foul in the box: them restart
        log.endPeriod(at: 20)
        let owners: [Team?] = [.them, nil]
        #expect(log.segments().map(\.owner) == owners)
        #expect(log.stats().them.possessionTime == 10)
        #expect(log.stats().deadTime == 10)
        #expect(log.stats().us.corners == 1)
        #expect(log.stats().us.fouls == 1)
    }

    @Test func twoTapsForSameTeamMakeOneSegment() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.possession, team: .us, at: 0)
        log.record(.possession, team: .us, at: 5)
        log.endPeriod(at: 30)
        #expect(log.segments().count == 1)
        #expect(log.stats().us.possessions == 1)
    }

    @Test func manualDeadBallAtEndOfHalf() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.deadBall, team: nil, at: 80)
        log.endPeriod(at: 90)
        let stats = log.stats()
        #expect(stats.us.possessionTime == 80)
        #expect(stats.deadTime == 10)
        #expect(approx(stats.possessionShare(.us), 1.0))
    }

    @Test func goalThenKickOffTap() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.goal, team: .us, at: 30)
        log.record(.kickOff, team: .them, at: 40)
        log.endPeriod(at: 50)
        let owners: [Team?] = [.us, nil, .them]
        #expect(log.segments().map(\.owner) == owners)
    }

    @Test func goalWithoutKickOffTapResumesAfterTimeout() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.goal, team: .us, at: 30)
        log.endPeriod(at: 100)
        let stats = log.stats()
        #expect(stats.deadTime == 45)
        #expect(stats.them.possessionTime == 25)
    }

    @Test func shotsAndCardsDoNotChangePossession() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.shot, team: .us, detail: .blocked, at: 10)
        log.record(.card, team: .them, detail: .red, at: 20)
        log.endPeriod(at: 30)
        #expect(log.segments().count == 1)
        #expect(log.stats().them.redCards == 1)
        #expect(log.stats().us.shotsOnTarget == 0)
    }

    @Test func offTargetShotMeansGoalKickForOpponent() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.shot, team: .us, detail: .offTarget, at: 30)
        log.endPeriod(at: 100)
        let stats = log.stats()
        #expect(stats.us.possessionTime == 30)
        #expect(stats.deadTime == 20)            // goal kick timeout
        #expect(stats.them.possessionTime == 50)
        #expect(stats.us.shots == 1)
    }

    @Test func cornerAfterOffTargetShotOverridesGoalKick() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.shot, team: .us, detail: .offTarget, at: 30)
        log.record(.corner, team: .us, at: 32)
        log.record(.restart, team: nil, at: 40)
        log.endPeriod(at: 60)
        let stats = log.stats()
        #expect(stats.deadTime == 10)
        #expect(stats.us.possessionTime == 50)
        #expect(stats.them.possessionTime == 0)
    }

    @Test func goalCountsAsShotOnTarget() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.goal, team: .us, at: 30)
        log.endPeriod(at: 60)
        #expect(log.stats().us.shots == 1)
        #expect(log.stats().us.shotsOnTarget == 1)
    }

    @Test func timeBeforeFirstTapIsDead() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.possession, team: .them, at: 5)
        log.endPeriod(at: 15)
        let stats = log.stats()
        #expect(stats.deadTime == 5)
        #expect(stats.them.possessionTime == 10)
    }

    @Test func noEventsMeansNoShare() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.endPeriod(at: 60)
        #expect(log.stats().possessionShare(.us) == nil)
        #expect(log.stats().deadTime == 60)
    }
}

@Suite("Restarts")
struct RestartTests {
    private func throwInLog(_ build: (inout MatchLog) -> Void) -> MatchLog {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.throwIn, team: .them, at: 20)
        build(&log)
        log.endPeriod(at: 60)
        return log
    }

    @Test func noRestartTapResumesAfterTimeout() {
        let log = throwInLog { _ in }
        let stats = log.stats()
        #expect(stats.us.possessionTime == 20)
        #expect(stats.deadTime == 10)
        #expect(stats.them.possessionTime == 30)
        #expect(log.segments().last?.startEstimated == true)
    }

    @Test func restartTapBeforeTimeoutIsExact() {
        let log = throwInLog { $0.record(.restart, team: nil, at: 24) }
        let stats = log.stats()
        #expect(stats.deadTime == 4)
        #expect(stats.them.possessionTime == 36)
        #expect(log.segments().last?.startEstimated == false)
    }

    @Test func possessionTapWhileWaitingEndsDeadTime() {
        // Coach skipped Restart and tapped the next change of possession.
        let log = throwInLog { $0.record(.possession, team: .us, at: 23) }
        let stats = log.stats()
        #expect(stats.deadTime == 3)
        #expect(stats.them.possessionTime == 0)
        #expect(stats.us.possessionTime == 57)
    }

    @Test func restartWithTeamOverridesAwardedTeam() {
        let log = throwInLog { $0.record(.restart, team: .us, at: 25) }
        #expect(log.stats().us.possessionTime == 55)
    }

    @Test func manualDeadBallCancelsTimeout() {
        let log = throwInLog { $0.record(.deadBall, team: nil, at: 22) }
        #expect(log.stats().deadTime == 40)
    }

    @Test func restartTapWithNothingPendingDoesNothing() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.restart, team: nil, at: 10)
        log.endPeriod(at: 20)
        #expect(log.segments().count == 1)
    }

    @Test func defaultTimeouts() {
        let t = RestartTimeouts.standard
        #expect(t.throwIn == 20)
        #expect(t.goalKick == 30)
        #expect(t.corner == 35)
        #expect(t.foul == 30)
        #expect(t.offside == 30)
        #expect(t.goal == 90)
        #expect(t.timeout(for: .shot) == 30)   // off-target shot = goal kick
    }

    @Test func customTimeoutIsUsed() {
        var timeouts = RestartTimeouts()
        timeouts.throwIn = 5
        var log = MatchLog(restartTimeouts: timeouts)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.throwIn, team: .them, at: 20)
        log.endPeriod(at: 60)
        #expect(log.stats().deadTime == 5)
    }

    @Test func timeoutAfterPeriodEndStaysDead() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.throwIn, team: .them, at: 55)
        log.endPeriod(at: 60)
        #expect(log.stats().deadTime == 5)
        #expect(log.stats().them.possessionTime == 0)
    }

    @Test func ballStateShowsPendingRestartThenResumes() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.foul, team: .us, at: 30)
        let waiting = log.ballState(at: 35)
        let resumed = log.ballState(at: 55)
        let expectedWaiting = BallState.awaitingRestart(team: .them, since: 30, autoResumeAt: 50)
        let expectedResumed = BallState.live(.them)
        #expect(waiting == expectedWaiting)
        #expect(resumed == expectedResumed)
    }
}

@Suite("Passes")
struct PassTests {
    @Test func completedPassesKeepPossession() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .completed, at: 5)
        log.record(.pass, team: .us, detail: .completed, at: 10)
        log.endPeriod(at: 30)
        #expect(log.segments().count == 1)
        #expect(log.stats().us.passes == 2)
        #expect(log.stats().us.passesCompleted == 2)
    }

    @Test func failedPassGivesBallToOpponent() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .failed, at: 10)
        log.endPeriod(at: 30)
        let stats = log.stats()
        #expect(stats.us.possessionTime == 10)
        #expect(stats.them.possessionTime == 20)
        #expect(stats.us.passesFailed == 1)
        #expect(stats.us.passAccuracy == 0)
    }

    @Test func failedPassOutOfBoundsThenThrowIn() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .failed, at: 10)
        log.record(.throwIn, team: .them, at: 11)     // throw-in timeout 10 s, resumes at 21
        log.endPeriod(at: 30)
        let stats = log.stats()
        #expect(stats.us.possessionTime == 10)
        #expect(stats.them.possessionTime == 10)  // 1 s before the throw-in + 9 s after it
        #expect(stats.deadTime == 10)
    }

    @Test func accuracyAndPassesPerPossession() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .completed, at: 2)
        log.record(.pass, team: .us, detail: .completed, at: 4)
        log.record(.pass, team: .us, detail: .failed, at: 6)
        log.record(.possession, team: .us, at: 20)
        log.record(.pass, team: .us, detail: .completed, at: 22)
        log.endPeriod(at: 40)
        let us = log.stats().us
        #expect(us.passes == 4)
        #expect(us.passesCompleted == 3)
        #expect(us.passAccuracy == 0.75)
        #expect(us.possessions == 2)
        #expect(us.passesPerPossession == 2)
    }

    @Test func completedPassByTeamWithoutBallGivesThemPossession() {
        // The coach missed the interception tap but tagged the next pass.
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .them, detail: .completed, at: 10)
        log.endPeriod(at: 30)
        #expect(log.stats().them.possessionTime == 20)
    }

    @Test func passesTrackedIsStoredWithTheMatch() throws {
        var log = MatchLog(restartTimeouts: .v1)
        log.passesTracked = true
        let decoded = try JSONDecoder().decode(MatchLog.self, from: JSONEncoder().encode(log))
        #expect(decoded.passesTracked)
    }
}

@Suite("Report")
struct ReportTests {
    @Test func possessionsAndHowTheyEnded() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .completed, at: 2)
        log.record(.pass, team: .us, detail: .failed, at: 5)      // us lose it with a bad pass
        log.record(.possession, team: .us, at: 10)                 // we win it back
        log.record(.throwIn, team: .them, at: 15)                  // ball out
        log.record(.restart, team: nil, at: 18)
        log.record(.foul, team: .them, at: 25)                     // they foul
        log.record(.restart, team: nil, at: 30)
        log.record(.shot, team: .us, detail: .offTarget, at: 35)   // we shoot wide
        log.endPeriod(at: 50)

        let ps = log.possessions()
        let teams: [Team] = [.us, .them, .us, .them, .us]
        let endings: [PossessionEnding] = [.badPass, .opponentWonIt, .ballOut, .foulCommitted, .shotOffTarget]
        let starts: [TimeInterval] = [0, 5, 10, 18, 30]
        #expect(ps.map(\.team) == teams)
        #expect(ps.map(\.ending) == endings)
        #expect(ps.map(\.start) == starts)
        #expect(ps[0].completedPasses == 1)
        #expect(ps[0].failedPasses == 1)
        #expect(ps[4].shots == 1)
        #expect(ps[4].passesBeforeFirstShot == 0)
    }

    @Test func ownRestartDoesNotEndThePossession() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.throwIn, team: .us, at: 10)
        log.record(.restart, team: nil, at: 15)
        log.record(.pass, team: .us, detail: .completed, at: 20)
        log.endPeriod(at: 30)
        let ps = log.possessions()
        #expect(ps.count == 1)
        #expect(ps[0].liveTime == 25)
        #expect(ps[0].ending == PossessionEnding.endOfHalf)
        #expect(ps[0].completedPasses == 1)
    }

    @Test func passingSequenceSummary() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .failed, at: 1)               // 0 passes
        log.record(.possession, team: .us, at: 10)
        for t in [11.0, 12.0] { log.record(.pass, team: .us, detail: .completed, at: t) }
        log.record(.pass, team: .us, detail: .failed, at: 13)              // 2 passes
        log.record(.possession, team: .us, at: 20)
        for t in [21.0, 22.0, 23.0, 24.0] { log.record(.pass, team: .us, detail: .completed, at: t) }
        log.record(.shot, team: .us, detail: .onTarget, at: 25)            // 4 passes, then a shot
        log.record(.possession, team: .them, at: 30)
        log.record(.possession, team: .us, at: 40)
        for t in stride(from: 41.0, through: 47.0, by: 1) { log.record(.pass, team: .us, detail: .completed, at: t) }
        log.record(.pass, team: .us, detail: .failed, at: 48)              // 7 passes
        log.endPeriod(at: 60)

        let us = log.sequenceSummary(for: .us)
        #expect(us.count == 4)
        #expect(us.averageCompletedPasses == 3.25)
        #expect(us.longestPassingMove == 7)
        #expect(us.lengthBuckets == [1, 1, 1, 1])
        #expect(us.withShot == 1)
        #expect(us.withShotAfterThreePlusPasses == 1)
        #expect(us.averagePassesBeforeShot == 4)
        #expect(us.endings[.badPass] == 3)
        #expect(us.endings[.opponentWonIt] == 1)
        #expect(log.sequenceSummary(for: .them).count == 4)
    }

    @Test func throwInWonSplitsTheSequenceNotThePossession() {
        // 4 passes, throw-in won, 4 passes → sequences of 4 and 4, one possession of 8.
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        for t in [1.0, 2.0, 3.0, 4.0] { log.record(.pass, team: .us, detail: .completed, at: t) }
        log.record(.throwIn, team: .us, at: 5)
        log.record(.restart, team: nil, at: 8)
        for t in [9.0, 10.0, 11.0, 12.0] { log.record(.pass, team: .us, detail: .completed, at: t) }
        log.record(.pass, team: .us, detail: .failed, at: 13)
        log.endPeriod(at: 20)

        let ours = log.sequences().filter { $0.team == .us }
        let endings: [SequenceEnding] = [.throwInWon, .badPass]
        #expect(ours.map(\.completedPasses) == [4, 4])
        #expect(ours.map(\.ending) == endings)
        #expect(log.sequenceSummary(for: .us).longestPassingMove == 4)

        let possessions = log.possessions().filter { $0.team == .us }
        #expect(possessions.count == 1)
        #expect(possessions[0].completedPasses == 8)
    }

    @Test func foulWonAndCornerWonEndTheSequence() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .completed, at: 2)
        log.record(.foul, team: .them, at: 5)                      // they foul us
        log.record(.restart, team: nil, at: 7)
        log.record(.pass, team: .us, detail: .completed, at: 9)
        log.record(.corner, team: .us, at: 12)                     // corner for us
        log.record(.restart, team: nil, at: 15)
        log.record(.pass, team: .us, detail: .completed, at: 17)
        log.endPeriod(at: 25)

        let qs = log.sequences()
        let endings: [SequenceEnding] = [.foulWon, .cornerWon, .endOfHalf]
        let starts: [TimeInterval] = [0, 7, 15]
        let allOurs = qs.allSatisfy { $0.team == .us }
        #expect(allOurs)
        #expect(qs.map(\.ending) == endings)
        #expect(qs.map(\.start) == starts)
        #expect(qs.map(\.completedPasses) == [1, 1, 1])
        #expect(log.possessions().count == 1)
    }

    @Test func theirRestartEndsSequenceAndPossession() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.pass, team: .us, detail: .completed, at: 2)
        log.record(.throwIn, team: .them, at: 5)                   // ball out, their throw-in
        log.record(.restart, team: nil, at: 8)
        log.record(.foul, team: .them, at: 12)                     // they foul: their sequence ends
        log.record(.restart, team: nil, at: 14)
        log.endPeriod(at: 20)

        let us = log.sequences().filter { $0.team == .us }
        let them = log.sequences().filter { $0.team == .them }
        let usEndings: [SequenceEnding] = [.ballOut, .endOfHalf]
        let themEndings: [SequenceEnding] = [.foulCommitted]
        #expect(us.map(\.ending) == usEndings)
        #expect(them.map(\.ending) == themEndings)
        #expect(log.possessions().first?.ending == PossessionEnding.ballOut)
        #expect(log.possessions().count == 3)
    }

    @Test func penaltyScored() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.penalty, team: .us, at: 10)                    // we win a penalty
        log.record(.restart, team: nil, at: 40)
        log.record(.goal, team: .us, at: 40)                        // Goal in the penalty box
        log.endPeriod(at: 60)

        let stats = log.stats()
        #expect(stats.us.penaltiesWon == 1)
        #expect(stats.us.penaltiesScored == 1)
        #expect(stats.us.shots == 1)
        #expect(stats.us.shotsOnTarget == 1)
        #expect(stats.us.goals == 1)
        #expect(stats.them.fouls == 1)                              // the penalty is their foul
        #expect(log.sequences().first?.ending == SequenceEnding.penaltyWon)
        #expect(log.possessions().count == 1)                       // we keep the possession
    }

    @Test func penaltySavedAndMissed() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.penalty, team: .them, at: 10)                   // they win one while we have the ball
        log.record(.restart, team: nil, at: 20)
        log.record(.shot, team: .them, detail: .onTarget, at: 20)   // saved
        log.record(.possession, team: .us, at: 25)                  // our keeper holds it
        log.record(.penalty, team: .us, at: 30)
        log.record(.restart, team: nil, at: 40)
        log.record(.shot, team: .us, detail: .offTarget, at: 40)    // missed
        if case let .awaitingRestart(team, _, _) = log.ballState(at: 45) {
            #expect(team == .them)                                  // goal kick for them
        } else {
            Issue.record("Expected a goal kick for them after the missed penalty")
        }
        log.endPeriod(at: 60)

        let stats = log.stats()
        #expect(stats.them.penaltiesWon == 1)
        #expect(stats.them.penaltiesScored == 0)
        #expect(stats.them.shotsOnTarget == 1)
        #expect(stats.us.penaltiesWon == 1)
        #expect(stats.us.penaltiesScored == 0)
        #expect(stats.us.shots == 1)
        #expect(stats.us.shotsOnTarget == 0)
        #expect(stats.us.fouls == 1)
        #expect(stats.them.fouls == 1)
        #expect(log.sequences().first?.ending == SequenceEnding.foulCommitted)
    }

    @Test func oldSavedMatchWithoutPenaltyTimeoutStillOpens() throws {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.endPeriod(at: 10)
        // Remove the new field, as in a match saved before penalties existed.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as! [String: Any]
        var timeouts = json["restartTimeouts"] as! [String: Any]
        timeouts.removeValue(forKey: "penalty")
        json["restartTimeouts"] = timeouts
        let old = try JSONSerialization.data(withJSONObject: json)

        let decoded = try JSONDecoder().decode(MatchLog.self, from: old)
        #expect(decoded.restartTimeouts.penalty == 75)
        #expect(decoded.restartTimeouts.throwIn == 10)              // saved values are kept
        #expect(decoded.events.count == 1)
    }

    @Test func shotAndGoalTappedTogetherCountOnce() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.shot, team: .us, detail: .onTarget, at: 10)
        log.record(.goal, team: .us, at: 11)
        log.endPeriod(at: 20)
        let stats = log.stats()
        #expect(stats.us.shots == 1)
        #expect(stats.us.shotsOnTarget == 1)
        #expect(stats.us.goals == 1)
        let ps = log.possessions()
        #expect(ps[0].shots == 1)
        #expect(ps[0].ending == PossessionEnding.goal)
    }

    @Test func windowEdges() {
        let full = MatchLog.windowEdges(periodLength: 2850, windowLength: 900, regularLength: 2700)
        let short = MatchLog.windowEdges(periodLength: 1228, windowLength: 300, regularLength: 2700)
        let exact = MatchLog.windowEdges(periodLength: 2700, windowLength: 900, regularLength: 2700)
        let expectedFull: [TimeInterval] = [0, 900, 1800, 2850]
        let expectedShort: [TimeInterval] = [0, 300, 600, 900, 1228]
        let expectedExact: [TimeInterval] = [0, 900, 1800, 2700]
        #expect(full == expectedFull)      // stoppage time goes into the last window
        #expect(short == expectedShort)    // a 28 s leftover is merged into the previous window
        #expect(exact == expectedExact)
    }

    @Test func timeSplitPerWindowIncludesDeadBall() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.possession, team: .them, at: 600)
        log.record(.deadBall, team: nil, at: 900)
        log.record(.possession, team: .us, at: 1000)
        log.endPeriod(at: 1200)
        let w = log.timeInWindows(period: 1, edges: [0, 600, 1200])
        #expect(w.count == 2)
        #expect(w[0].us == 600)
        #expect(w[1].them == 300)
        #expect(w[1].dead == 100)
        #expect(w[1].us == 200)
    }
}

@Suite("Undo and edit")
struct UndoEditTests {
    @Test func undoRemovesLastEventAndRestoresStats() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.possession, team: .them, at: 30)
        let undone = log.undo()
        log.endPeriod(at: 60)
        #expect(undone?.type == .possession)
        #expect(undone?.undoneAt != nil)
        // Kept as raw data, but no longer counts.
        #expect(log.events.count == 2)
        #expect(log.activeEvents.count == 1)
        #expect(log.stats().us.possessionTime == 60)
    }

    @Test func undoTwiceSkipsAlreadyUndoneTaps() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.possession, team: .them, at: 10)
        log.record(.possession, team: .us, at: 20)
        log.undo()
        let second = log.undo()
        #expect(second?.time == 10)
        #expect(log.activeEvents.count == 1)
    }

    @Test func undoOnEmptyLogReturnsNil() {
        var log = MatchLog(restartTimeouts: .v1)
        let undone = log.undo()
        #expect(undone == nil)
    }

    @Test func editingTimeReordersEvents() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        guard var late = log.record(.possession, team: .them, at: 50) else {
            Issue.record("record returned nil"); return
        }
        log.endPeriod(at: 60)
        late.time = 20
        log.update(late)
        #expect(log.stats().us.possessionTime == 20)
        #expect(log.stats().them.possessionTime == 40)
    }

    @Test func editKeepsTheOriginalValuesOfTheFirstTap() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        guard var event = log.record(.foul, team: .us, at: 50) else {
            Issue.record("record returned nil"); return
        }
        event.time = 46
        log.update(event)
        event.team = .them
        log.update(event)
        let stored = log.events[0]
        #expect(stored.time == 46)
        #expect(stored.team == .them)
        #expect(stored.original?.time == 50)
        #expect(stored.original?.team == .us)
        #expect(stored.editedAt != nil)
    }

    @Test func removeById() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        guard let wrong = log.record(.possession, team: .them, at: 10) else {
            Issue.record("record returned nil"); return
        }
        log.record(.shot, team: .us, at: 20)
        log.remove(id: wrong.id)
        log.endPeriod(at: 30)
        #expect(log.events.count == 3)          // kept as raw data
        #expect(log.activeEvents.count == 2)
        #expect(log.events[1].deletedAt != nil)
        #expect(log.stats().us.possessionTime == 30)
    }
}

@Suite("Periods")
struct PeriodTests {
    @Test func cannotRecordWithoutRunningPeriod() {
        var log = MatchLog(restartTimeouts: .v1)
        let event = log.record(.kickOff, team: .us, at: 0)
        #expect(event == nil)
    }

    @Test func cannotStartPeriodWhileOneIsRunning() {
        var log = MatchLog(restartTimeouts: .v1)
        let first = log.startPeriod()
        let whileRunning = log.startPeriod()
        log.endPeriod(at: 10)
        let second = log.startPeriod()
        #expect(first == 1)
        #expect(whileRunning == nil)
        #expect(second == 2)
    }

    @Test func runningPeriodUsesCurrentTime() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        let state = log.ballState(at: 5)
        #expect(state == BallState.live(.us))
        #expect(log.stats(currentTime: 42).us.possessionTime == 42)
    }

    @Test func statsPerPeriodAndCombined() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.endPeriod(at: 100)
        log.startPeriod()
        log.record(.kickOff, team: .them, at: 0)
        log.record(.possession, team: .us, at: 50)
        log.endPeriod(at: 100)

        #expect(log.stats(period: 1).us.possessionTime == 100)
        #expect(log.stats(period: 2).them.possessionTime == 50)
        #expect(log.stats(period: 2).us.possessionTime == 50)
        #expect(log.stats().us.possessionTime == 150)
        // Possession count resets each half.
        #expect(log.stats().us.possessions == 2)
    }

    @Test func ballStateIsDeadAfterDeadBall() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.deadBall, team: nil, at: 5)
        let state = log.ballState(at: 10)
        #expect(state == BallState.dead)
    }

    @Test func ballStateIsDeadWithNoRunningPeriod() {
        let log = MatchLog(restartTimeouts: .v1)
        let state = log.ballState(at: 0)
        #expect(state == BallState.dead)
    }
}

@Suite("Raw data")
struct RawDataTests {
    @Test func everyEventAndPeriodCarriesTheMatchId() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.shot, team: .us, detail: .blocked, at: 5)
        #expect(log.events.allSatisfy { $0.matchId == log.id })
        #expect(log.periods.allSatisfy { $0.matchId == log.id })
    }

    @Test func realTimesAreStored() {
        let kickOff = Date(timeIntervalSince1970: 1_000_000)
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod(startedAt: kickOff)
        log.record(.kickOff, team: .us, at: 0, recordedAt: kickOff)
        log.endPeriod(at: 2700, endedAt: kickOff.addingTimeInterval(2700))
        #expect(log.periods[0].startedAt == kickOff)
        #expect(log.periods[0].endedAt == kickOff.addingTimeInterval(2700))
        #expect(log.events[0].recordedAt == kickOff)
    }

    @Test func schemaVersionIsStored() {
        #expect(MatchLog(restartTimeouts: .v1).schemaVersion == MatchLog.currentSchemaVersion)
    }
}

@Suite("Codable")
struct CodableTests {
    @Test func logRoundTripsThroughJSON() throws {
        var log = scriptedHalf()
        log.undo()   // include an undone tap
        let data = try JSONEncoder().encode(log)
        let decoded = try JSONDecoder().decode(MatchLog.self, from: data)
        #expect(decoded == log)
    }
}

@Suite("Experiment tags: thirds, long ball, substitution")
struct ExperimentTagTests {
    @Test func markersDontChangePossessionOrStats() {
        var plain = MatchLog(restartTimeouts: .v1)
        plain.startPeriod()
        plain.record(.kickOff, team: .us, at: 0)
        plain.record(.pass, team: .us, detail: .completed, at: 5)
        plain.record(.pass, team: .us, detail: .failed, at: 12)
        plain.endPeriod(at: 30)

        var tagged = MatchLog(restartTimeouts: .v1)
        tagged.startPeriod()
        tagged.record(.kickOff, team: .us, at: 0)
        tagged.record(.zone, team: .us, detail: .attackingThird, at: 3)
        tagged.record(.pass, team: .us, detail: .completed, at: 5)
        tagged.record(.longBall, team: .us, at: 11)
        tagged.record(.pass, team: .us, detail: .failed, at: 12)
        tagged.record(.substitution, team: .them, at: 20)
        tagged.endPeriod(at: 30)

        #expect(tagged.segments() == plain.segments())
        #expect(tagged.stats() == plain.stats())
    }

    @Test func zoneTapsSetTheThirdFromMyTeamsSide() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        #expect(log.pitchThird(at: 1) == .middle)
        // My team is away (.them): its attacking third is the home end.
        log.record(.zone, team: .them, detail: .attackingThird, at: 10)
        #expect(log.pitchThird(at: 10) == .usEnd)
        log.record(.zone, team: .them, detail: .defensiveThird, at: 20)
        #expect(log.pitchThird(at: 25) == .themEnd)
        #expect(PitchThird.usEnd.detail(from: .them) == .attackingThird)
        #expect(PitchThird.usEnd.detail(from: .us) == .defensiveThird)
    }

    @Test func setPiecesMoveTheThirdAutomatically() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.goalKick, team: .us, at: 10)
        #expect(log.pitchThird(at: 10) == .usEnd)          // our goal kick → our end
        log.record(.goalKick, team: .them, at: 40)
        #expect(log.pitchThird(at: 40) == .themEnd)        // their goal kick → their end
        log.record(.corner, team: .us, at: 70)
        #expect(log.pitchThird(at: 70) == .themEnd)        // our corner → their end
        log.record(.corner, team: .them, at: 100)
        #expect(log.pitchThird(at: 100) == .usEnd)         // their corner → our end
        log.record(.penalty, team: .us, at: 130)
        #expect(log.pitchThird(at: 130) == .themEnd)
        log.record(.goal, team: .us, at: 135)
        #expect(log.pitchThird(at: 135) == .middle)        // goal → kick-off in the middle
    }

    @Test func undoneZoneTapIsIgnored() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .us, at: 0)
        log.record(.zone, team: .us, detail: .attackingThird, at: 5)
        log.undo()
        #expect(log.pitchThird(at: 6) == .middle)
    }

    @Test func zoneTapAfterPenaltyDoesNotHideTheScore() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .them, at: 0)
        log.record(.penalty, team: .us, at: 10)
        log.record(.zone, team: .us, detail: .attackingThird, at: 12)
        log.record(.restart, team: nil, at: 40)
        log.record(.goal, team: .us, at: 40)
        log.endPeriod(at: 60)
        #expect(log.stats().us.penaltiesScored == 1)
    }

    @Test func newTypesRoundTripThroughJSON() throws {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.zone, team: .us, detail: .middleThird, at: 1)
        log.record(.longBall, team: .us, at: 2)
        log.record(.substitution, team: .them, at: 3)
        let decoded = try JSONDecoder().decode(MatchLog.self, from: JSONEncoder().encode(log))
        #expect(decoded == log)
    }
}

/// A scripted half (2 minutes) for the thirds report, with known answers. My team = home (`.us`),
/// so zone taps are named from `.us`: 1 = home end, 3 = away end.
///
///   0  kick-off us                 → middle (automatic)
///  10  zone 3                      → we enter the final third
///  20  possession them             → they win it in their own third
///  30  zone 2
///  40  possession us               → we win it…
///  41  zone 3                      → …in their third (zone tapped within 2 s of winning it)
///  50  shot us off target          → dead, waiting for them
///  55  restart                     → them, still in their own third (a build-up)
///  60  zone 2
///  70  zone 1                      → they enter the final third
///  80  corner them                 → our end (automatic), corner won
///  90  restart                     → them, in the final third (not an entry)
///  95  possession us               → we win it in our own third
/// 105  pass us failed              → they win it in our third = we lose it in our own third
/// 110  zone 2
/// 120  end of half
private func thirdsHalf(withUndoneTap: Bool = false) -> MatchLog {
    var log = MatchLog(restartTimeouts: .v1)
    log.startPeriod()
    log.record(.kickOff, team: .us, at: 0)
    log.record(.zone, team: .us, detail: .attackingThird, at: 10)
    log.record(.possession, team: .them, at: 20)
    log.record(.zone, team: .us, detail: .middleThird, at: 30)
    log.record(.possession, team: .us, at: 40)
    log.record(.zone, team: .us, detail: .attackingThird, at: 41)
    log.record(.shot, team: .us, detail: .offTarget, at: 50)
    log.record(.restart, team: nil, at: 55)
    log.record(.zone, team: .us, detail: .middleThird, at: 60)
    log.record(.zone, team: .us, detail: .defensiveThird, at: 70)
    log.record(.corner, team: .them, at: 80)
    log.record(.restart, team: nil, at: 90)
    log.record(.possession, team: .us, at: 95)
    log.record(.pass, team: .us, detail: .failed, at: 105)
    log.record(.zone, team: .us, detail: .middleThird, at: 110)
    if withUndoneTap {
        log.record(.zone, team: .us, detail: .attackingThird, at: 115)
        log.undo()
    }
    log.endPeriod(at: 120)
    return log
}

@Suite("Thirds report")
struct ThirdsReportTests {
    let t = thirdsHalf().thirdsSummary()

    @Test func ballInPlayTimePerThird() {
        #expect(t.totalLiveTime == 105)
        #expect(t.liveTime[.usEnd] == 30)
        #expect(t.liveTime[.middle] == 41)
        #expect(t.liveTime[.themEnd] == 34)
        #expect(t.unknownTime == 0)
        #expect(approx(t.share(of: .middle), 41.0 / 105))
    }

    @Test func timeOnTheBallPerThirdAndFieldTilt() {
        #expect(t.time(.us, in: .usEnd) == 10)
        #expect(t.time(.us, in: .middle) == 11)
        #expect(t.time(.us, in: .themEnd) == 19)
        #expect(t.time(.them, in: .themEnd) == 15)
        #expect(t.time(.them, in: .middle) == 30)
        #expect(t.time(.them, in: .usEnd) == 20)
        #expect(approx(t.fieldTilt(.us), 19.0 / 39))
        #expect(approx(t.fieldTilt(.them), 20.0 / 39))
    }

    @Test func finalThird() {
        #expect(t.sequences(of: .us).count == 3)
        #expect(t.sequences(of: .them).count == 4)
        #expect(t.finalThirdSequences(of: .us).count == 2)
        #expect(t.finalThirdSequences(of: .them).count == 3)
        #expect(t.entries(of: .us) == 1)
        #expect(t.entries(of: .them) == 1)
        #expect(approx(t.finalThirdShare(of: .us), 2.0 / 3))
        #expect(t.finalThirdSequences(of: .us).filter(\.sequence.hasShot).count == 1)
        let endings = SequenceSummary(t.finalThirdSequences(of: .them).map(\.sequence)).endings
        #expect(endings[.cornerWon] == 1)
        #expect(endings[.opponentWonIt] == 1)
        #expect(endings[.endOfHalf] == 1)
    }

    @Test func buildUpFromOwnThird() {
        let us = t.buildUps(of: .us), them = t.buildUps(of: .them)
        #expect(us.count == 1)
        #expect(us.filter(\.reachedMiddleThird).isEmpty)
        #expect(them.count == 2)
        #expect(them.filter(\.reachedMiddleThird).count == 2)
        #expect(them.filter(\.reachedFinalThird).count == 1)
    }

    @Test func whereTheBallWasWonAndLost() {
        #expect(t.ballWonInOpenPlay(by: .us) == 2)
        #expect(t.ballWon(by: .us, in: .themEnd) == 1)    // zone tapped right after winning it
        #expect(t.ballWon(by: .us, in: .usEnd) == 1)
        // After a restart (goal kick, corner) the ball is not "won": 2 of their 4 sequences.
        #expect(t.ballWonInOpenPlay(by: .them) == 2)
        #expect(t.ballWon(by: .them, in: .themEnd) == 1)  // their own third
        #expect(t.ballWon(by: .them, in: .usEnd) == 1)    // = we lost it in our own third
    }

    @Test func zoneTapQuality() {
        #expect(t.zoneTaps == 6)
        #expect(t.staleTime == 10)                        // 100–110: nothing set since the corner at 80
        #expect(approx(t.zoneTapsPerMinute, 6 / (105.0 / 60)))
    }

    @Test func undoneZoneTapIsIgnoredInTheReport() {
        #expect(thirdsHalf(withUndoneTap: true).thirdsSummary() == t)
    }

    @Test func zonesAreNamedFromMyTeamWhenIAmAway() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.kickOff, team: .them, at: 0)
        log.record(.zone, team: .them, detail: .attackingThird, at: 4)
        log.endPeriod(at: 10)
        let s = log.thirdsSummary()
        #expect(s.liveTime[.middle] == 4)
        #expect(s.liveTime[.usEnd] == 6)                  // away attacks the home end
        #expect(s.fieldTilt(.them) == 1)
    }

    @Test func noThirdKnownYet() {
        var log = MatchLog(restartTimeouts: .v1)
        log.startPeriod()
        log.record(.possession, team: .us, at: 0)
        log.endPeriod(at: 30)
        let s = log.thirdsSummary()
        #expect(s.unknownTime == 30)
        #expect(s.staleTime == 30)
        #expect(s.share(of: .middle) == nil)
        #expect(s.fieldTilt(.us) == nil)
        #expect(s.sequences(of: .us).first?.startThird == nil)
    }
}
