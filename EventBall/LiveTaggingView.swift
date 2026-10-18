import SwiftUI
import SwiftData
import UIKit
import EventBallCore

/// The screen used on the bench during a half.
struct LiveTaggingView: View {
    @State private var model: LiveMatchModel
    @State private var confirmEndHalf = false
    /// The team that just won a penalty: shows the Goal / Saved / Missed box.
    @State private var penaltyTeam: Team?

    init(match: Match) {
        _model = State(initialValue: LiveMatchModel(match: match))
    }

    var body: some View {
        VStack(spacing: 12) {
            // Only the parts that change with time redraw every half second.
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                VStack(spacing: 12) {
                    header(now: context.date)
                    MomentumStrip(segments: model.segmentsForStrip(at: context.date),
                                  total: model.elapsed(at: context.date))
                        .frame(height: 14)
                    deadBallBanner(visible: model.isDeadBall(at: context.date),
                                   penalty: model.isPenaltyPending(at: context.date),
                                   armed: model.isArmed)
                }
            }
            // The team columns take all the remaining height, so the buttons are as big as possible.
            HStack(alignment: .top, spacing: 10) {
                teamColumn(.us)
                teamColumn(.them)
            }
            thirdsBar
            bottomBar
        }
        .padding()
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        // Light tap on every event, a stronger "success" buzz on a goal.
        .sensoryFeedback(trigger: model.tapCount) { _, _ in
            model.lastTapWasGoal ? .success : .impact(weight: .light)
        }
        // Keep the screen on while a half is running.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = model.isRunning || model.isArmed }
        .onChange(of: model.isRunning || model.isArmed) { _, active in
            UIApplication.shared.isIdleTimerDisabled = active
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // No way back to the list while a half is running (avoids leaving by accident).
        .navigationBarBackButtonHidden(model.isRunning || model.isArmed)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        // Report: available when the clock is stopped and at least one half has been played.
        .toolbar {
            if !model.isRunning && !model.isArmed && !model.log.periods.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        MatchReportView(match: model.match)
                    } label: {
                        Label("Report", systemImage: "chart.bar.doc.horizontal")
                    }
                }
            }
        }
        .confirmationDialog("End \(model.halfLabel)?", isPresented: $confirmEndHalf, titleVisibility: .visible) {
            Button("End half", role: .destructive) { model.endHalf() }
        }
        // Tap when the kick is taken. "Later" = tag it by hand (Restart, then Shot / Goal).
        .confirmationDialog("Penalty – tap when it's taken",
                            isPresented: Binding(get: { penaltyTeam != nil }, set: { if !$0 { penaltyTeam = nil } }),
                            titleVisibility: .visible,
                            presenting: penaltyTeam) { team in
            Button("Goal") { model.penaltyKick(.goal, team: team) }
            Button("Saved") { model.penaltyKick(.saved, team: team) }
            Button("Missed") { model.penaltyKick(.missed, team: team) }
            Button("Later", role: .cancel) {}
        }
    }

    // MARK: Header

    private func header(now: Date) -> some View {
        let score = model.score
        return HStack {
            Text(model.halfLabel)
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(model.clockLabel(at: now))
                .font(.system(size: 36, weight: .bold, design: .monospaced))
            Spacer()
            Text("\(score.home) – \(score.away)")
                .font(.title2.bold())
                .monospacedDigit()
        }
    }

    /// Shown while the ball is dead after a Dead ball tap. Space is always reserved so the layout doesn't jump.
    private func deadBallBanner(visible: Bool, penalty: Bool, armed: Bool) -> some View {
        Text(armed ? "Tap the team that kicks off"
             : penalty ? "PENALTY · waiting for the kick" : "DEAD BALL · tap the team that restarts")
            .font(.subheadline.bold())
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(Color.yellow, in: RoundedRectangle(cornerRadius: 8))
            .opacity(visible || penalty || armed ? 1 : 0)
            .accessibilityHidden(!(visible || penalty || armed))
    }

    // MARK: Team column

    private func teamColumn(_ team: Team) -> some View {
        VStack(spacing: 8) {
            // The team button also works while armed: that tap is the kick-off.
            possessionButton(team)
                .disabled(!(model.isRunning || model.isArmed))
                .opacity(model.isRunning || model.isArmed ? 1 : 0.4)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    eventButton("Throw-in", .throwIn, team)
                    eventButton("Foul", .foul, team)
                }
                GridRow {
                    eventButton("Goal kick", .goalKick, team)
                    eventButton("Corner", .corner, team)
                }
                GridRow {
                    shotMenu(team)
                    eventButton("Goal", .goal, team)
                }
                GridRow {
                    moreMenu(team)
                        .gridCellColumns(2)
                }
            }
            .disabled(!model.isRunning)
            .opacity(model.isRunning ? 1 : 0.4)
        }
    }

    /// Tap: kick-off / restart / won the ball / completed pass (see LiveMatchModel.tapPossession).
    /// Swipe up (passes on): failed pass.
    private func possessionButton(_ team: Team) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            possessionLabel(team, now: context.date)
        }
        .onTapGesture { model.tapPossession(team) }
        .simultaneousGesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                let up = -value.translation.height
                if up > 40 && up > abs(value.translation.width) {
                    model.failedPass(team)
                }
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func possessionLabel(_ team: Team, now: Date) -> some View {
        let style = team.style
        let state = model.ballState(at: now)
        let isOwner = state.owner == team
        var subtitle = " "
        var isAwaitingRestart = false

        if case let .awaitingRestart(awarded, _, resumeAt) = state, awarded == team {
            isAwaitingRestart = true
            let remaining = max(0, Int((resumeAt - model.elapsed(at: now)).rounded(.up)))
            subtitle = "▶ RESTART \(remaining)s"
        } else if model.isArmed || (model.isRunning && !model.hasEventsInCurrentHalf) {
            subtitle = "Kick-off"
        } else if isOwner {
            subtitle = "● on ball"
        }

        let background: Color = isOwner ? style.fill : style.fill.opacity(isAwaitingRestart ? 0.55 : 0.18)
        let foreground: Color = isOwner || isAwaitingRestart ? style.textOnFill : .white

        let showPassHint = model.countPasses && isOwner

        return VStack(spacing: 6) {
            Text(model.name(of: team).uppercased())
                .multilineTextAlignment(.center)
                .font(.title2.bold())
            Text(subtitle)
                .font(.headline)
                .monospacedDigit()
            if showPassHint {
                Text("tap = pass · ↑ = lost")
                    .font(.caption)
                    .opacity(0.8)
            }
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 220)
        .background(background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(style.fill, lineWidth: isAwaitingRestart ? 4 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Event buttons

    private func eventButton(_ title: String, _ type: EventType, _ team: Team) -> some View {
        Button {
            model.tag(type, team: team)
        } label: {
            EventLabel(title: title, tint: team.style.fill)
        }
        .buttonStyle(.plain)
    }

    private func shotMenu(_ team: Team) -> some View {
        Menu {
            Button("On target") { model.tag(.shot, team: team, detail: .onTarget) }
            Button("Off target") { model.tag(.shot, team: team, detail: .offTarget) }
            Button("Blocked") { model.tag(.shot, team: team, detail: .blocked) }
        } label: {
            EventLabel(title: "Shot", tint: team.style.fill)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }

    private func moreMenu(_ team: Team) -> some View {
        Menu {
            Button("Offside") { model.tag(.offside, team: team) }
            Button("Penalty") {
                model.tag(.penalty, team: team)
                penaltyTeam = team
            }
            Button("Substitution") { model.tag(.substitution, team: team) }
            Button("Yellow card") { model.tag(.card, team: team, detail: .yellow) }
            Button("Red card") { model.tag(.card, team: team, detail: .red) }
        } label: {
            EventLabel(title: "•••", tint: team.style.fill)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }

    // MARK: Thirds

    /// Where the ball is: three buttons laid out like the pitch as seen from the bench.
    /// They swap ends at half-time (teams change ends); ⇄ flips them if they don't match the pitch.
    /// Numbered from my team: 1 = our end, 3 = their end; the arrow on 3 shows which way we attack.
    /// The lit one is the current third; goal kicks, corners, penalties, kick-off and goals move it automatically.
    private var thirdsBar: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let current = model.currentThird(at: context.date)
            let order = model.thirdsLeftToRight
            HStack(spacing: 6) {
                ForEach(Array(order.enumerated()), id: \.element) { index, third in
                    thirdButton(third, isCurrent: third == current, isLeft: index == 0)
                }
                Button {
                    model.flipThirds()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 44)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Swap the thirds left and right")
            }
        }
        .disabled(!model.isRunning)
        .opacity(model.isRunning ? 1 : 0.4)
    }

    private func thirdButton(_ third: PitchThird, isCurrent: Bool, isLeft: Bool) -> some View {
        let number: String
        switch third.detail(from: model.myTeam) {
        case .defensiveThird: number = "1"
        case .attackingThird: number = isLeft ? "← 3" : "3 →"
        default: number = "2"
        }
        return Button {
            model.tagThird(third)
        } label: {
            Text(number)
                .font(.title3.bold())
                .foregroundStyle(isCurrent ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isCurrent ? Color.green : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(thirdOutline(third), lineWidth: 2))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ball in third \(number.filter(\.isNumber))")
    }

    /// Outline = the team whose goal is at that end (home left, away right); middle is neutral.
    private func thirdOutline(_ third: PitchThird) -> Color {
        switch third {
        case .usEnd: return Team.us.style.fill
        case .themEnd: return Team.them.style.fill
        case .middle: return Color.gray
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 8) {

            Button {
                model.undo()
            } label: {
                Label(model.lastEvent.map { "Undo: " + model.describe($0) } ?? "Nothing to undo",
                      systemImage: "arrow.uturn.backward")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(model.lastEvent == nil)

            HStack(spacing: 8) {
                Button {
                    model.tag(.deadBall, team: nil)
                } label: {
                    Label("Dead ball", systemImage: "pause.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!model.isRunning)

                if model.isRunning {
                    Button(role: .destructive) {
                        confirmEndHalf = true
                    } label: {
                        Label("End half", systemImage: "stop.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                } else if model.isArmed {
                    Button {
                        model.cancelArm()
                    } label: {
                        Label("Cancel", systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                } else if model.canStartHalf {
                    Button {
                        model.armHalf()
                    } label: {
                        Label(model.nextHalf == 1 ? "Start 1st half" : model.nextHalf == 2 ? "Start 2nd half" : "Start period \(model.nextHalf)",
                              systemImage: "play.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Label("Full time", systemImage: "flag.checkered")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Shared look for the small event buttons (also used as Menu labels).
private struct EventLabel: View {
    let title: String
    let tint: Color

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50, maxHeight: .infinity)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.7), lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

#Preview {
    NavigationStack {
        LiveTaggingView(match: Match(homeName: "A.O. Kalamakiou", awayName: "Xaravgiakos",
                                     myTeamIsHome: true, halfLengthMinutes: 45, passesTracked: true))
    }
    .modelContainer(for: Match.self, inMemory: true)
}
