import SwiftUI
import EventBallCore

/// A thin bar across the half: each team's color while it had the ball, grey while the ball was dead.
struct MomentumStrip: View {
    let segments: [PossessionSegment]
    let total: TimeInterval

    var body: some View {
        Canvas { context, size in
            guard total > 0 else { return }
            for segment in segments {
                let x = size.width * segment.start / total
                let width = max(size.width * segment.duration / total, 0.5)
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                let color = segment.owner?.style.fill ?? Color.gray.opacity(0.35)
                context.fill(Path(rect), with: .color(color))
            }
        }
        .background(Color.gray.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityLabel("Possession momentum")
    }
}
