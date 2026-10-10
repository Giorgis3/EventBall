# EventBallCore

The match engine: events in, possession and stats out. Pure Swift, no UI.

Run the tests from this folder:

```
swift test
```

## Possession rules

| Event      | `team` means           | Possession after                                  |
|------------|------------------------|---------------------------------------------------|
| kickOff    | team kicking off       | that team, immediately                            |
| possession | team that won the ball | that team, immediately                            |
| shot       | shooting team          | on target / blocked: unchanged; off target: dead, then opponent (goal kick, 30 s) |
| card       | team booked            | unchanged                                         |
| throwIn    | team awarded           | dead, then that team (timeout 20 s)               |
| goalKick   | team awarded           | dead, then that team (timeout 30 s)               |
| corner     | team awarded           | dead, then that team (timeout 35 s)               |
| foul       | team that fouled       | dead, then opponent (timeout 30 s)                |
| offside    | team caught offside    | dead, then opponent (timeout 30 s)                |
| goal       | scoring team           | dead, then opponent (timeout 60 s); also counts as a shot on target |
| restart    | restarting team, or nil = awarded team | ends the dead time now            |
| deadBall   | –                      | dead until the next possession tap (no timeout)   |

### Restarts (dead time)

After a restart event the ball is dead and the time counts for neither team.
Play resumes at whichever comes first:

1. a `restart` tap (exact time),
2. a `kickOff` or `possession` tap,
3. the timeout for that restart (estimated time; the segment is marked `startEstimated`).

Timeouts are stored per match in `MatchLog.restartTimeouts`.

### Possession count

A possession ends only when the other team gets the ball, so a dead ball followed
by a restart for the same team stays one possession.
