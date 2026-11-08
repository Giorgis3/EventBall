import SwiftUI
import EventBallCore

/// The after-match report (light). Same layout as the first coach report:
/// score · ball in play · key numbers · who had the ball · time per window · passing · thirds (when tagged).
/// Our team (from Settings) is blue, the opponent orange.
struct MatchReportView: View {
    let match: Match
    @State private var scope: Scope
    @State private var shareFiles: [URL]?
    @State private var shareError: String?

    enum Scope: Hashable {
        case half(Int)
        case match
    }

    init(match: Match) {
        self.match = match
        _scope = State(initialValue: match.log.periods.count >= 2 ? .match : .half(1))
    }

    var body: some View {
        let log = match.log
        let period: Int? = { if case .half(let i) = scope { return i }; return nil }()
        let fullStats = log.stats()

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(log: log, score: fullStats)
                if log.periods.count >= 2 {
                    Picker("Part of the match", selection: $scope) {
                        Text("1st half").tag(Scope.half(1))
                        Text("2nd half").tag(Scope.half(2))
                        Text("Match").tag(Scope.match)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 14)
                }
                sections(log, period: period)
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .foregroundStyle(ReportStyle.ink)
        // Always light, even when opened from the dark tagging screen.
        .environment(\.colorScheme, .light)
        .background(ReportStyle.surface.ignoresSafeArea())
        .navigationTitle("Report")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.light)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Share as PDF") { share(.pdf) }
                    Button("Share as image") { share(.image) }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: Binding(get: { shareFiles != nil }, set: { if !$0 { shareFiles = nil } })) {
            ShareSheet(items: shareFiles ?? [])
                .presentationDetents([.medium, .large])
        }
        .alert("Sharing failed",
               isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
    }

    /// Everything below the header for one half (`period`) or the whole match (`nil`).
    @ViewBuilder
    private func sections(_ log: MatchLog, period: Int?) -> some View {
        let stats = log.stats(period: period)
        ballInPlay(stats)
        keyNumbers(stats, passes: log.passesTracked)
        whoHadTheBall(log, period: period)
        timeWindows(log, period: period)
        if log.passesTracked {
            passing(log, period: period)
        }
        if log.activeEvents.contains(where: { $0.type == .zone && (period == nil || $0.period == period) }) {
            thirds(log, period: period)
        }
    }

    // MARK: Sharing

    /// The full report as one long page at phone width: header, then Match, 1st half, 2nd half.
    private var exportPage: some View {
        let log = match.log
        let parts: [(period: Int?, title: String)] = log.periods.count >= 2
            ? [(nil, "Match"), (1, "1st half"), (2, "2nd half")]
            : log.periods.map { ($0.index, $0.index == 1 ? "1st half" : "2nd half") }
        return VStack(alignment: .leading, spacing: 0) {
            header(log: log, score: log.stats())
            ForEach(parts, id: \.title) { part in
                VStack(alignment: .leading, spacing: 0) {
                    Text(part.title)
                        .font(.title2.bold())
                        .padding(.top, 32)
                    Rectangle().fill(ReportStyle.line).frame(height: 1).padding(.top, 6)
                    sections(log, period: part.period)
                }
            }
            footnote
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(width: ReportExport.pageWidth)
        .foregroundStyle(ReportStyle.ink)
        .background(ReportStyle.surface)
        .environment(\.colorScheme, .light)
    }

    private func share(_ format: ReportExport.Format) {
        do {
            let url = try ReportExport.write(exportPage, as: format,
                                             name: MatchExport.fileBaseName(for: match) + "-report")
            shareFiles = [url]
        } catch {
            shareError = error.localizedDescription
        }
    }

    // MARK: Teams and colours

    private var mySide: Team { match.myTeamIsHome ? .us : .them }
    private func color(_ team: Team) -> Color { team == mySide ? ReportStyle.blue : ReportStyle.orange }
    private func name(_ team: Team) -> String { match.name(of: team) }
    private var halfLength: TimeInterval { TimeInterval(match.halfLengthMinutes * 60) }
    private func clock(_ time: TimeInterval, half: Int) -> String {
        MatchExport.matchClock(time, half: half, halfLengthMinutes: match.halfLengthMinutes)
    }

    // MARK: Header

    private func header(log: MatchLog, score: MatchStats) -> some View {
        let goals = log.activeEvents.filter { $0.type == .goal }
        return VStack(alignment: .leading, spacing: 6) {
            Text("MATCH REPORT · \(match.createdAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).tracking(0.8).foregroundStyle(ReportStyle.ink2)
            HStack(alignment: .center) {
                teamLabel(.us)
                Spacer(minLength: 8)
                Text("\(score.us.goals) – \(score.them.goals)")
                    .font(.system(size: 40, weight: .bold)).monospacedDigit()
                Spacer(minLength: 8)
                teamLabel(.them, trailing: true)
            }
            Text(statusText(log))
                .font(.footnote).foregroundStyle(ReportStyle.ink2)
                .frame(maxWidth: .infinity)
            ForEach([Team.us, Team.them], id: \.self) { team in
                let mine = goals.filter { $0.team == team }
                if !mine.isEmpty {
                    Text("\(name(team)): " + mine.map { clock($0.time, half: $0.period) }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(ReportStyle.ink2)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func teamLabel(_ team: Team, trailing: Bool = false) -> some View {
        HStack(spacing: 6) {
            if !trailing { dot(team) }
            Text(name(team)).font(.headline).lineLimit(2).multilineTextAlignment(trailing ? .trailing : .leading)
            if trailing { dot(team) }
        }
    }

    private func dot(_ team: Team) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color(team)).frame(width: 10, height: 10)
    }

    private func statusText(_ log: MatchLog) -> String {
        if log.currentPeriod != nil { return "Live" }
        switch log.periods.count {
        case 0: return "Not started"
        case 1: return "Half-time"
        default: return "Full time"
        }
    }

    // MARK: Ball in play

    private func ballInPlay(_ stats: MatchStats) -> some View {
        let total = stats.liveTime + stats.deadTime
        let share = total > 0 ? stats.liveTime / total * 100 : 0
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Ball in play")
            Text("\(clockText(stats.liveTime)) of \(clockText(total)) · \(Int(share.rounded()))%")
                .font(.title3.bold()).monospacedDigit()
            ThreePartBar(home: stats.us.possessionTime, dead: stats.deadTime, away: stats.them.possessionTime,
                         homeColor: color(.us), awayColor: color(.them))
                .frame(height: 22)
            legend
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(color(.us), name(.us))
            legendItem(ReportStyle.dead, "Out of play")
            legendItem(color(.them), name(.them))
        }
        .font(.caption).foregroundStyle(ReportStyle.ink2)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(text).lineLimit(1)
        }
    }

    // MARK: Key numbers

    private func keyNumbers(_ stats: MatchStats, passes: Bool) -> some View {
        let h = stats.us, a = stats.them
        let pct: (Double?) -> String = { $0.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }
        return VStack(spacing: 0) {
            sectionTitle("Key numbers")
            GeometryReader { geo in
                let share = CGFloat(stats.possessionShare(.us) ?? 0.5)
                let usWidth = max(0, (geo.size.width - 2) * share)
                HStack(spacing: 2) {
                    Rectangle().fill(color(.us)).frame(width: usWidth)
                    Rectangle().fill(color(.them))
                }
            }
            .frame(height: 10).clipShape(RoundedRectangle(cornerRadius: 4)).padding(.bottom, 6)
            row("Possession", pct(stats.possessionShare(.us)), pct(stats.possessionShare(.them)))
            row("Shots (on target)", "\(h.shots) (\(h.shotsOnTarget))", "\(a.shots) (\(a.shotsOnTarget))")
            if passes {
                row("Passes (completed)", "\(h.passes) (\(h.passesCompleted))", "\(a.passes) (\(a.passesCompleted))")
                row("Pass accuracy", pct(h.passAccuracy), pct(a.passAccuracy))
            }
            row("Corners", "\(h.corners)", "\(a.corners)")
            row("Fouls committed", "\(h.fouls)", "\(a.fouls)")
            row("Offsides", "\(h.offsides)", "\(a.offsides)")
            row("Throw-ins", "\(h.throwIns)", "\(a.throwIns)")
            if h.penaltiesWon + a.penaltiesWon > 0 {
                row("Penalties (scored)", "\(h.penaltiesWon) (\(h.penaltiesScored))", "\(a.penaltiesWon) (\(a.penaltiesScored))")
            }
            if h.yellowCards + a.yellowCards > 0 { row("Yellow cards", "\(h.yellowCards)", "\(a.yellowCards)") }
            if h.redCards + a.redCards > 0 { row("Red cards", "\(h.redCards)", "\(a.redCards)") }
        }
    }

    private func row(_ label: String, _ home: String, _ away: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(home).font(.headline).monospacedDigit().frame(width: 80, alignment: .leading)
                Text(label).font(.subheadline).foregroundStyle(ReportStyle.ink2).frame(maxWidth: .infinity)
                Text(away).font(.headline).monospacedDigit().frame(width: 80, alignment: .trailing)
            }
            .padding(.vertical, 7)
            Divider()
        }
    }

    // MARK: Who had the ball

    private func whoHadTheBall(_ log: MatchLog, period: Int?) -> some View {
        let halves = log.periods.filter { period == nil || $0.index == period }
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Who had the ball")
            ForEach(halves, id: \.index) { record in
                VStack(alignment: .leading, spacing: 2) {
                    if halves.count > 1 {
                        Text(record.index == 1 ? "1st half" : "2nd half").font(.caption).foregroundStyle(ReportStyle.ink2)
                    }
                    PossessionStrip(segments: log.segments(period: record.index),
                                    length: log.end(of: record),
                                    goals: log.activeEvents.filter { $0.type == .goal && $0.period == record.index }.map(\.time),
                                    color: { $0.map(color) ?? ReportStyle.dead })
                        .frame(height: 26)
                    minuteTicks(length: log.end(of: record), half: record.index)
                }
            }
            HStack(spacing: 14) {
                legendItem(color(.us), name(.us))
                legendItem(color(.them), name(.them))
                legendItem(ReportStyle.dead, "Out of play")
                HStack(spacing: 4) { Rectangle().fill(ReportStyle.ink).frame(width: 2, height: 12); Text("Goal") }
            }
            .font(.caption).foregroundStyle(ReportStyle.ink2)
        }
    }

    private func minuteTicks(length: TimeInterval, half: Int) -> some View {
        let offset = TimeInterval(half - 1) * halfLength
        let marks = stride(from: 0.0, through: length, by: length > 1800 ? 900 : 300).map { $0 }
        return GeometryReader { geo in
            ForEach(marks, id: \.self) { t in
                Text("\(Int((offset + t) / 60))'")
                    .font(.caption2).foregroundStyle(ReportStyle.muted)
                    .fixedSize()
                    .position(x: max(8, min(geo.size.width - 8, geo.size.width * t / max(length, 1))), y: 7)
            }
        }
        .frame(height: 14)
    }

    // MARK: Time per window

    private func timeWindows(_ log: MatchLog, period: Int?) -> some View {
        let halves = log.periods.filter { period == nil || $0.index == period }
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Time on the ball")
            ForEach(halves, id: \.index) { record in
                let length = log.end(of: record)
                let windowLength: TimeInterval = length >= 1800 ? 900 : 300
                let edges = MatchLog.windowEdges(periodLength: length, windowLength: windowLength, regularLength: halfLength)
                ForEach(log.timeInWindows(period: record.index, edges: edges), id: \.start) { w in
                    HStack(spacing: 8) {
                        Text(windowLabel(w, half: record.index))
                            .font(.footnote).monospacedDigit().foregroundStyle(ReportStyle.ink2)
                            .frame(width: 66, alignment: .leading)
                        ShareBar(home: w.us, away: w.them,
                                 homeColor: color(.us), awayColor: color(.them))
                            .frame(height: 22)
                    }
                }
            }
            Text("Possession share in each window (ball-in-play time only).")
                .font(.caption).foregroundStyle(ReportStyle.ink2)
        }
    }

    private func windowLabel(_ w: WindowTime, half: Int) -> String {
        let offset = TimeInterval(half - 1) * halfLength
        let from = Int((offset + w.start) / 60)
        if w.end > halfLength + 1 {   // this window includes stoppage time
            return "\(from)–\(match.halfLengthMinutes * half)+'"
        }
        return "\(from)–\(Int((offset + w.end) / 60))'"
    }

    // MARK: Passing

    private func passing(_ log: MatchLog, period: Int?) -> some View {
        let h = log.sequenceSummary(for: .us, period: period)
        let a = log.sequenceSummary(for: .them, period: period)
        let mine = mySide == .us ? h : a
        let one: (Double?) -> String = { $0.map { String(format: "%.1f", $0) } ?? "–" }
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Passing sequences")
            // Plain stacks (not a lazy grid) so the tiles also show up in the shared PDF / image.
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    tile("Completed passes per sequence", one(h.averageCompletedPasses), one(a.averageCompletedPasses))
                    tile("Longest passing move", "\(h.longestPassingMove)", "\(a.longestPassingMove)")
                }
                HStack(spacing: 8) {
                    tile("Avg. length of a sequence",
                         h.averageLength.map { "\(Int($0.rounded()))s" } ?? "–",
                         a.averageLength.map { "\(Int($0.rounded()))s" } ?? "–")
                    tile("Passes before a shot (avg.)", one(h.averagePassesBeforeShot), one(a.averagePassesBeforeShot))
                }
            }
            Text("Sequences by number of completed passes").font(.caption).foregroundStyle(ReportStyle.ink2)
            let maxBucket = max((h.lengthBuckets + a.lengthBuckets).max() ?? 1, 1)
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 8) {
                    Text("\(SequenceSummary.bucketLabels[i]) passes").font(.footnote).foregroundStyle(ReportStyle.ink2)
                        .frame(width: 86, alignment: .leading)
                    VStack(spacing: 2) {
                        CountBar(value: h.lengthBuckets[i], max: maxBucket, color: color(.us))
                        CountBar(value: a.lengthBuckets[i], max: maxBucket, color: color(.them))
                    }
                }
            }
            sectionTitle("How our sequences ended")
            let endings = mine.endings.sorted { $0.value > $1.value }
            let maxEnding = max(endings.first?.value ?? 1, 1)
            ForEach(endings, id: \.key) { ending, count in
                HStack(spacing: 8) {
                    Text(endingLabel(ending)).font(.footnote).foregroundStyle(ReportStyle.ink2)
                        .frame(width: 124, alignment: .leading)
                    CountBar(value: count, max: maxEnding, color: color(mySide))
                }
            }
        }
    }

    private func tile(_ label: String, _ home: String, _ away: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(ReportStyle.ink2).lineLimit(2)
            HStack(spacing: 12) {
                HStack(spacing: 5) { dot(.us); Text(home).font(.title3.bold()).monospacedDigit() }
                HStack(spacing: 5) { dot(.them); Text(away).font(.title3.bold()).monospacedDigit() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ReportStyle.line))
    }

    private func endingLabel(_ ending: SequenceEnding) -> String {
        switch ending {
        case .badPass: return "Lost on a pass"
        case .opponentWonIt: return "Lost on the ball"
        case .ballOut: return "Ball out"
        case .foulWon: return "Foul won"
        case .cornerWon: return "Corner won"
        case .throwInWon: return "Throw-in won"
        case .penaltyWon: return "Penalty won"
        case .foulCommitted: return "Our foul"
        case .offside: return "Offside"
        case .shotOffTarget: return "Shot (off target)"
        case .goal: return "Goal"
        case .stoppage: return "Stoppage"
        case .endOfHalf: return "End of half"
        case .other: return "Other"
        }
    }

    // MARK: Thirds

    /// From the thirds row: where the ball was, field tilt, final third, build-up, where the ball was won.
    /// Shown only when zone taps were made. Thirds are stored from my team's side, so changing ends doesn't matter.
    private func thirds(_ log: MatchLog, period: Int?) -> some View {
        let t = log.thirdsSummary(period: period)
        let pct: (Double?) -> String = { $0.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }
        let share: (Int, Int) -> String = { part, all in
            all > 0 ? "\(Int((Double(part) / Double(all) * 100).rounded()))%" : "–"
        }
        let inFinal: (Team) -> [ThirdsSequence] = { t.finalThirdSequences(of: $0) }
        let fromBack: (Team) -> [ThirdsSequence] = { t.buildUps(of: $0) }
        let finalCount: (Team) -> String = { "\(inFinal($0).count) (\(pct(t.finalThirdShare(of: $0))))" }
        let withShot: (Team) -> String = { "\(inFinal($0).filter(\.sequence.hasShot).count)" }
        let reachedMiddle: (Team) -> String = { share(fromBack($0).filter(\.reachedMiddleThird).count, fromBack($0).count) }
        let reachedFinal: (Team) -> String = { share(fromBack($0).filter(\.reachedFinalThird).count, fromBack($0).count) }
        let won: (Team, PitchThird) -> String = { "\(t.ballWon(by: $0, in: $1))" }
        let endings = SequenceSummary(inFinal(mySide).map(\.sequence)).endings.sorted { $0.value > $1.value }
        let maxEnding = max(endings.first?.value ?? 1, 1)
        let perMinute = t.zoneTapsPerMinute.map { String(format: "%.1f", $0) } ?? "–"
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Where the ball was")
                ThirdsBar(shares: PitchThird.allCases.map { t.share(of: $0) ?? 0 })
                    .frame(height: 22)
                HStack {
                    Text("\(name(.us)) end").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Middle").frame(maxWidth: .infinity)
                    Text("\(name(.them)) end").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption).foregroundStyle(ReportStyle.ink2).lineLimit(1)
                Text("Field tilt").font(.subheadline.weight(.semibold)).padding(.top, 6)
                ShareBar(home: t.time(.us, in: .attacking(of: .us)), away: t.time(.them, in: .attacking(of: .them)),
                         homeColor: color(.us), awayColor: color(.them))
                    .frame(height: 22)
                Text("Share of the time on the ball in the attacking third (ball-in-play time only).")
                    .font(.caption).foregroundStyle(ReportStyle.ink2)
            }
            VStack(spacing: 0) {
                sectionTitle("Final third").frame(maxWidth: .infinity, alignment: .leading)
                row("Entries into the final third", "\(t.entries(of: .us))", "\(t.entries(of: .them))")
                row("Sequences in the final third", finalCount(.us), finalCount(.them))
                row("…with a shot", withShot(.us), withShot(.them))
            }
            if !endings.isEmpty {
                Text("How our final-third sequences ended").font(.caption).foregroundStyle(ReportStyle.ink2)
                ForEach(endings, id: \.key) { ending, count in
                    HStack(spacing: 8) {
                        Text(endingLabel(ending)).font(.footnote).foregroundStyle(ReportStyle.ink2)
                            .frame(width: 124, alignment: .leading)
                        CountBar(value: count, max: maxEnding, color: color(mySide))
                    }
                }
            }
            VStack(spacing: 0) {
                sectionTitle("Build-up from own third").frame(maxWidth: .infinity, alignment: .leading)
                row("Sequences starting in own third", "\(fromBack(.us).count)", "\(fromBack(.them).count)")
                row("…reached the middle third", reachedMiddle(.us), reachedMiddle(.them))
                row("…reached the final third", reachedFinal(.us), reachedFinal(.them))
            }
            VStack(spacing: 0) {
                sectionTitle("Where the ball was won").frame(maxWidth: .infinity, alignment: .leading)
                row("Won in open play", "\(t.ballWonInOpenPlay(by: .us))", "\(t.ballWonInOpenPlay(by: .them))")
                row("…in attacking third", won(.us, .attacking(of: .us)), won(.them, .attacking(of: .them)))
                row("…in middle third", won(.us, .middle), won(.them, .middle))
                row("…in own third", won(.us, .defensive(of: .us)), won(.them, .defensive(of: .them)))
                // Lost in own third = the other team won it in its attacking third.
                row("Lost in own third", won(.them, .attacking(of: .them)), won(.us, .attacking(of: .us)))
            }
            Text("Open play only: tackles, interceptions, loose balls and misplaced passes, not restarts. The third is where the ball was won (a zone tap within \(Int(MatchLog.zoneTapGrace)) s of winning it counts).")
                .font(.caption).foregroundStyle(ReportStyle.ink2)
            Text("Thirds data: \(t.zoneTaps) zone taps, \(perMinute) per minute of play. The lit third was more than \(Int(MatchLog.zoneStaleAfter)) s old for \(pct(t.staleShare)) of the time the ball was in play.")
                .font(.caption2).foregroundStyle(ReportStyle.muted)
        }
    }

    // MARK: Shared

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold)).tracking(0.8)
            .foregroundStyle(ReportStyle.ink2)
            .padding(.top, 22).padding(.bottom, 4)
    }

    private var footnote: some View {
        Text("A possession = from winning the ball until the other team has it (a throw-in or free kick for the same team doesn't end it). A sequence = a spell of play by one team; it ends when the ball goes out, there's a foul or stoppage, or the other team wins it. Possession % is the share of the time the ball was in play. \"Lost on a pass\" = our pass was misplaced or intercepted; \"Lost on the ball\" = they took it from us without a pass (tackle, duel, loose ball). Shot + goal tapped together count as one shot.")
            .font(.caption2).foregroundStyle(ReportStyle.muted)
            .padding(.top, 22)
    }
}

// MARK: - Building blocks

enum ReportStyle {
    static let blue = Color(red: 0x2a / 255, green: 0x78 / 255, blue: 0xd6 / 255)
    static let orange = Color(red: 0xeb / 255, green: 0x68 / 255, blue: 0x34 / 255)
    static let dead = Color(red: 0xd9 / 255, green: 0xd8 / 255, blue: 0xd3 / 255)
    /// Middle third in the thirds bar (a shade darker than the ends).
    static let thirdMiddle = Color(red: 0xc2 / 255, green: 0xc1 / 255, blue: 0xbb / 255)
    static let surface = Color(red: 0xfc / 255, green: 0xfc / 255, blue: 0xfb / 255)
    static let ink = Color(red: 0x0b / 255, green: 0x0b / 255, blue: 0x0b / 255)
    static let ink2 = Color(red: 0x52 / 255, green: 0x51 / 255, blue: 0x4e / 255)
    static let muted = Color(red: 0x8a / 255, green: 0x89 / 255, blue: 0x84 / 255)
    static let line = Color(red: 0xe6 / 255, green: 0xe5 / 255, blue: 0xe0 / 255)
}

/// Home · out of play (grey, middle) · away, each segment labelled in minutes:seconds when it fits.
struct ThreePartBar: View {
    let home: TimeInterval
    let dead: TimeInterval
    let away: TimeInterval
    let homeColor: Color
    let awayColor: Color

    var body: some View {
        GeometryReader { geo in
            let total = max(home + dead + away, 0.001)
            let usable = geo.size.width - 4   // two 2 pt gaps
            HStack(spacing: 2) {
                part(home, total: total, width: usable, color: homeColor, text: .white)
                part(dead, total: total, width: usable, color: ReportStyle.dead, text: ReportStyle.ink2)
                part(away, total: total, width: usable, color: awayColor, text: .white)
            }
        }
    }

    private func part(_ value: TimeInterval, total: TimeInterval, width: CGFloat, color: Color, text: Color) -> some View {
        let w = width * CGFloat(value / total)
        return RoundedRectangle(cornerRadius: 4)
            .fill(color)
            .frame(width: max(w, 0))
            .overlay {
                if w >= 40 {
                    Text(clockText(value)).font(.caption2.bold()).monospacedDigit().foregroundStyle(text)
                }
            }
    }
}

/// Home · away share of the ball-in-play time, each part labelled with its percentage when it fits.
/// Empty grey bar with "–" when the ball was never in play.
struct ShareBar: View {
    let home: TimeInterval
    let away: TimeInterval
    let homeColor: Color
    let awayColor: Color

    var body: some View {
        let total = home + away
        if total <= 0 {
            RoundedRectangle(cornerRadius: 4)
                .fill(ReportStyle.dead)
                .overlay { Text("–").font(.caption2.bold()).foregroundStyle(ReportStyle.ink2) }
        } else {
            let homePct = Int((home / total * 100).rounded())
            GeometryReader { geo in
                let usable = geo.size.width - 2   // one 2 pt gap
                HStack(spacing: 2) {
                    part("\(homePct)%", width: usable * CGFloat(home / total), color: homeColor)
                    part("\(100 - homePct)%", width: usable * CGFloat(away / total), color: awayColor)
                }
            }
        }
    }

    private func part(_ label: String, width: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color)
            .frame(width: max(width, 0))
            .overlay {
                if width >= 34 {
                    Text(label).font(.caption2.bold()).monospacedDigit().foregroundStyle(.white)
                }
            }
    }
}

/// Share of the ball-in-play time in each third, laid out like the pitch: home end left, away end right.
struct ThirdsBar: View {
    /// Home end, middle, away end (0…1).
    let shares: [Double]

    var body: some View {
        GeometryReader { geo in
            let usable = geo.size.width - 4   // two 2 pt gaps
            HStack(spacing: 2) {
                ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
                    let w = usable * CGFloat(share)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(index == 1 ? ReportStyle.thirdMiddle : ReportStyle.dead)
                        .frame(width: max(w, 0))
                        .overlay {
                            if w >= 34 {
                                Text("\(Int((share * 100).rounded()))%")
                                    .font(.caption2.bold()).monospacedDigit().foregroundStyle(ReportStyle.ink)
                            }
                        }
                }
            }
        }
        .accessibilityLabel("Where the ball was, by third")
    }
}

/// Thin horizontal bar with the number at its end.
struct CountBar: View {
    let value: Int
    let max: Int
    let color: Color

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 6) {
                UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                    .fill(color)
                    .frame(width: Swift.max(2, (geo.size.width - 28) * CGFloat(value) / CGFloat(Swift.max(max, 1))))
                Text("\(value)").font(.caption2.bold()).monospacedDigit().foregroundStyle(ReportStyle.ink)
            }
        }
        .frame(height: 12)
    }
}

/// Who had the ball across one half, with goal markers.
struct PossessionStrip: View {
    let segments: [PossessionSegment]
    let length: TimeInterval
    let goals: [TimeInterval]
    let color: (Team?) -> Color

    var body: some View {
        Canvas { context, size in
            guard length > 0 else { return }
            for segment in segments {
                let x = size.width * segment.start / length
                let w = max(size.width * segment.duration / length, 0.6)
                context.fill(Path(CGRect(x: x, y: 5, width: w, height: size.height - 10)), with: .color(color(segment.owner)))
            }
            for goal in goals {
                let x = size.width * goal / length
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(ReportStyle.ink))
                context.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: -1, width: 7, height: 7)), with: .color(ReportStyle.ink))
            }
        }
        .accessibilityLabel("Who had the ball over time")
    }
}

#Preview {
    NavigationStack {
        MatchReportView(match: Match(homeName: "Agios Thomas", awayName: "Vyronas FC",
                                     myTeamIsHome: true, halfLengthMinutes: 45, passesTracked: true))
    }
}
