import SwiftUI
import EventBallCore

/// Colours for each side. Home (left, engine `.us`) is blue, away (right, `.them`) is white.
/// Team names come from the match (see `Match.name(of:)`).
struct TeamStyle {
    let fill: Color
    let textOnFill: Color
}

extension Team {
    var style: TeamStyle {
        switch self {
        case .us:
            return TeamStyle(fill: Color(red: 0.10, green: 0.42, blue: 0.95), textOnFill: .white)
        case .them:
            return TeamStyle(fill: .white, textOnFill: .black)
        }
    }
}

extension EventType {
    var title: String {
        switch self {
        case .kickOff: return "Kick-off"
        case .possession: return "Possession"
        case .pass: return "Pass"
        case .shot: return "Shot"
        case .goal: return "Goal"
        case .corner: return "Corner"
        case .foul: return "Foul"
        case .offside: return "Offside"
        case .throwIn: return "Throw-in"
        case .goalKick: return "Goal kick"
        case .card: return "Card"
        case .restart: return "Restart"
        case .deadBall: return "Dead ball"
        case .penalty: return "Penalty"
        case .longBall: return "Long ball"
        case .substitution: return "Substitution"
        case .zone: return "Third"
        }
    }
}

extension EventDetail {
    var title: String {
        switch self {
        case .onTarget: return "on target"
        case .offTarget: return "off target"
        case .blocked: return "blocked"
        case .yellow: return "yellow"
        case .red: return "red"
        case .completed: return "completed"
        case .failed: return "failed"
        case .defensiveThird: return "1 · own third"
        case .middleThird: return "2 · middle"
        case .attackingThird: return "3 · final third"
        }
    }
}

/// "23:41"
func clockText(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%02d:%02d", total / 60, total % 60)
}
