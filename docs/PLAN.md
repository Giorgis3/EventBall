# EventBall – Plan

## Goal
Live-tag a football match from the bench with as few taps as possible, then get
possession statistics and charts after the game.

## Architecture
- Store every tap as an **event** with a timestamp. Derive everything else.
- Undo = remove the last event. Wrong taps can be edited after the match.
- Match clock is computed from stored start times (not a running timer), so
  locking the phone or backgrounding the app never breaks it.
- Local storage only in v1 (SwiftData). No backend.
- Export to JSON and CSV from day one. JSON is the platform-independent format
  for a future Android app and for Python analysis.

## Tech
SwiftUI, iOS 17+, SwiftData, Swift Charts, Swift Testing.

## Data model
```
Match    id, date, opponent, ourName, ourColor, theirColor, homeAway
Period   id, matchId, index (1, 2), startedAt, endedAt, clockOffset
Event    id, periodId, t (seconds into period), type, team, detail
```

## Events (v1) and effect on possession
| Event      | Detail                           | Effect on possession                     |
|------------|----------------------------------|------------------------------------------|
| Kick-off   | team                             | Kicking team has the ball                |
| Possession | team                             | Switches to that team                    |
| Shot       | on target / off target / blocked | Unchanged; next tap decides              |
| Goal       | team                             | Opponent gets the ball (kick-off)        |
| Corner     | team                             | That team has the ball                   |
| Foul       | committed by team                | Opponent gets the ball                   |
| Dead ball  | –                                | Clock runs, time counts for neither team |

(List is open to change before M1 is final: throw-ins, offsides, cards, free kicks.)

## Derived stats
Possession % (by real time), number and average length of possessions, momentum
strip, possessions ending in a shot, events per 15-minute window, how possessions
end (foul, shot, turnover, ball out).

## Screens
1. Matches list
2. Match setup (opponent, colors, who kicks off)
3. Live tagging (clock, two possession buttons, event buttons, undo, dead ball)
4. Half-time / full-time
5. Match report (stats, charts, editable event list, export)

## Milestones
| #  | What | Done when | Status |
|----|------|-----------|--------|
| M1 | Pure-Swift engine: events, possession rules, segments, stats + tests | Tests pass for a scripted fake half | ✅ Merged |
| M2 | Live tagging screen: clock, buttons, undo, dead ball | A full match can be tagged from the sofa | ✅ Merged |
| M3 | Saving, matches list, match setup (SwiftData) | Matches survive closing the app | ✅ Merged |
| M4 | Match report: score, key numbers, ball in play, possession per window, passing per sequence, how sequences ended; share as PDF/image | Report used after a real match and shared with the coach | ✅ Merged (#11) |
| M5 | Export CSV / JSON via share sheet | File opens in pandas | ✅ Merged |
| M6 | Real match test on the coach's phone | One full match used, problems listed | ✅ Done (11 Oct, 17 Oct) |
| M7 | Thirds report: time on the ball per third, field tilt, won/lost by third, final third, passes per third | Numbers match the Python analysis of match 2 | 🔄 In progress |
| M8 | Edit the event list; momentum graph | A wrong tap (e.g. a phantom goal) can be fixed after the match | Planned |

## Experiments (live tagging)
- 17 Oct 2026: thirds 1/2/3 (auto on set pieces, kick-off, goals), substitutions (••• menu), long ball button
- 17 Oct 2026: kick-off starts the clock (Start half waits for the kick-off tap)
- 18 Oct 2026: thirds row follows the pitch (mirrors at half-time, ⇄ to flip); long ball button removed (unused live)

Before the first real match: M1–M3 and M5.

## Later
Apple Watch tagging, configurable buttons, player names, shot zones, syncing
tags to match video, Android (same JSON format).
