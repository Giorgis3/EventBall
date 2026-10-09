# EventBall

An iPhone app for live-tagging a football match from the bench. Tap to say who has
the ball and what happens (shot, corner, foul, goal). Every tap is stored as a
timestamped event; possession, stats and charts are calculated from that list.

- **Status:** planning / M1 (engine)
- **Platform:** iOS 17+, SwiftUI, SwiftData, Swift Charts
- **Docs:** see [`docs/PLAN.md`](docs/PLAN.md)

## Core idea

Possession is a state that is always true: at any second exactly one team has the
ball (or the ball is dead). Events happen inside that state. The app stores only
the raw events and derives everything else, so undo, corrections and export are
simple and Android can read the same data later.
