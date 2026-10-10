import SwiftUI
import EventBallCore

/// How a team looks on screen. For now: home (left, "us") is blue, away (right, "them") is white.
/// Names and colors will come from New Game setup in M3.
struct TeamStyle {
    let name: String
    let fill: Color
    let textOnFill: Color
}

extension Team {
    var style: TeamStyle {
        switch self {
        case .us:
            return TeamStyle(name: "A.O. Kalamakiou", fill: Color(red: 0.10, green: 0.42, blue: 0.95), textOnFill: .white)
        case .them:
            return TeamStyle(name: "Xaravgiakos", fill: .white, textOnFill: .black)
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
        }
    }
}

/// "23:41"
func clockText(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%02d:%02d", total / 60, total % 60)
}
