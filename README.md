# EventBall

An iPhone (android on ongoing) app for live-tagging football matches from the bench, built for
teams that can't afford cameras or GPS trackers. One person with one
phone taps what happens during the match and an get a report at any time.

## Why
Professional clubs use cameras, GPS vests and teams of analysts. Amateur teams
have a coach, a bench and maybe a phone. EventBall asks a simple question:
**how much can you learn from just a tap?**

The idea is *less is more*. One tap records one thing, and the app works out
the rest. No video, no extra hardware, no analyst. The aim is to find out which
numbers you can trust from taps alone, which are noisy, and which are out of
reach, and to keep only what actually helps a coach.

## How it works
- **Every tap is a timestamped event.** Tap the team that has the ball, swipe up
  for a lost pass, and use buttons for shots, goals, corners, fouls, throw-ins,
  offsides and penalties.
- **Everything else is calculated.** Possession, passing sequences, ball-in-play
  time and the whole report are derived from the raw events, never typed in.
- **Nothing is lost.** Undo and corrections mark events instead of deleting them,
  and the raw data can always be exported.
- **Pitch thirds (optional).** A 1-2-3 row lets you tag which third of the pitch
  the ball is in. Set pieces and kick-offs set the third automatically.

## The match report

<table>
  <tr>
    <td><img src="docs/images/report.png" width="240" alt="Match report summary"></td>
    <td><img src="docs/images/possession.png" width="240" alt="Possession and passing"></td>
    <td><img src="docs/images/thirds.png" width="240" alt="Thirds report"></td>
  </tr>
  <tr>
    <td valign="top"><b>Summary.</b> Score and goal times, how long the ball was
    actually in play, and the key numbers: possession, shots, passes,
    pass accuracy, corners, fouls and more.</td>
    <td valign="top"><b>Who had the ball.</b> A timeline of possession for each
    half with goals marked, possession per 15 minutes, and passing sequences:
    how many passes each spell of play had and how long it lasted.</td>
    <td valign="top"><b>Thirds.</b> Where on the pitch the ball was, field tilt
    (who had more of the ball in the attacking third), entries into the final
    third, and how those attacks ended.</td>
  </tr>
</table>

The report has 1st half, 2nd half and Match tabs. It can be shared as a PDF
or an image, for example sent to the coach at half-time.

## Data
Every match can be exported as JSON or CSV for analysis in Python, Excel or
anything else.

## Tech
iOS 17+ · SwiftUI · SwiftData · `EventBallCore`, a pure Swift package with
all the rules and their tests

## Build
1. Open `EventBall.xcodeproj` in Xcode.
2. Product → Run.
3. Tests: `cd EventBallCore && swift test`

## Status and plans
Used live at real matches of an amateur team since October 2026.
Roadmap: [`docs/PLAN.md`](docs/PLAN.md)

EventBall is **open source**, so any team can use it, change it and build
on it. It already works for any team: you set your own team in Settings.
Android is planned later, reading the same match data.

## License
Licensed under the [Apache License 2.0](LICENSE).

## Author
Developed by **Georgios Tsoukaris Michailidis** ([@Giorgis3](https://github.com/Giorgis3)).
