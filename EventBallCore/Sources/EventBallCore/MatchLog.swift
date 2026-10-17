import Foundation

/// A period (half) of a match. `length` is `nil` while it is still running.
public struct PeriodRecord: Codable, Hashable, Sendable {
    public var matchId: UUID
    public var index: Int
    /// Seconds the period lasted; `nil` while it is running.
    public var length: TimeInterval?
    /// Real clock time the period started / ended.
    public var startedAt: Date?
    public var endedAt: Date?

    public init(matchId: UUID, index: Int, length: TimeInterval? = nil, startedAt: Date? = nil, endedAt: Date? = nil) {
        self.matchId = matchId
        self.index = index
        self.length = length
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// The raw record of a match: periods and every tap.
/// Possession, segments and stats are always derived from this, never stored.
public struct MatchLog: Codable, Hashable, Sendable {
    /// Version of this data format. Increase when fields change, so older files can still be read.
    public static let currentSchemaVersion = 1

    public private(set) var schemaVersion = MatchLog.currentSchemaVersion
    /// The match id, also stored on every event and period.
    public let id: UUID
    /// Every tap in the order it was recorded, including undone and deleted ones.
    public private(set) var events: [MatchEvent] = []
    public private(set) var periods: [PeriodRecord] = []
    /// Restart timeouts used for this match (stored with it, so old matches keep their numbers).
    public var restartTimeouts: RestartTimeouts = .standard
    /// Whether passes were tagged in this match. When `false`, pass stats mean nothing and should be hidden.
    public var passesTracked = false

    public init(id: UUID = UUID(), restartTimeouts: RestartTimeouts = .standard) {
        self.id = id
        self.restartTimeouts = restartTimeouts
    }

    /// The events that count: everything except undone and deleted taps.
    public var activeEvents: [MatchEvent] { events.filter(\.isActive) }

    // MARK: Periods

    /// The running period, if any.
    public var currentPeriod: Int? {
        periods.last(where: { $0.length == nil })?.index
    }

    /// Starts the next period. Returns its number, or `nil` if a period is already running.
    @discardableResult
    public mutating func startPeriod(startedAt: Date? = nil) -> Int? {
        guard currentPeriod == nil else { return nil }
        let index = (periods.last?.index ?? 0) + 1
        periods.append(PeriodRecord(matchId: id, index: index, startedAt: startedAt))
        return index
    }

    /// Ends the running period after `time` seconds.
    public mutating func endPeriod(at time: TimeInterval, endedAt: Date? = nil) {
        guard let i = periods.lastIndex(where: { $0.length == nil }) else { return }
        periods[i].length = time
        periods[i].endedAt = endedAt
    }

    // MARK: Events

    /// Records an event in the running period. Returns `nil` if no period is running.
    @discardableResult
    public mutating func record(
        _ type: EventType,
        team: Team?,
        detail: EventDetail? = nil,
        at time: TimeInterval,
        recordedAt: Date? = nil
    ) -> MatchEvent? {
        guard let period = currentPeriod else { return nil }
        let event = MatchEvent(matchId: id, period: period, time: time, type: type,
                               team: team, detail: detail, recordedAt: recordedAt)
        events.append(event)
        return event
    }

    /// Adds an event as-is (e.g. inserting a missed tap while editing).
    public mutating func append(_ event: MatchEvent) {
        var event = event
        event.matchId = id
        events.append(event)
    }

    /// Marks the most recent active tap as undone (it is kept, but no longer counts) and returns it.
    @discardableResult
    public mutating func undo(at date: Date = .now) -> MatchEvent? {
        guard let i = events.lastIndex(where: \.isActive) else { return nil }
        events[i].undoneAt = date
        return events[i]
    }

    /// Marks an event as deleted (it is kept, but no longer counts).
    public mutating func remove(id: MatchEvent.ID, at date: Date = .now) {
        guard let i = events.firstIndex(where: { $0.id == id }) else { return }
        events[i].deletedAt = date
    }

    /// Corrects an event (time, type, team or detail). The first values ever tapped are kept in `original`.
    public mutating func update(_ event: MatchEvent, at date: Date = .now) {
        guard let i = events.firstIndex(where: { $0.id == event.id }) else { return }
        let old = events[i]
        var updated = event
        updated.matchId = old.matchId
        updated.recordedAt = old.recordedAt
        updated.undoneAt = old.undoneAt
        updated.deletedAt = old.deletedAt
        updated.original = old.original
            ?? OriginalValues(time: old.time, type: old.type, team: old.team, detail: old.detail)
        updated.editedAt = date
        events[i] = updated
    }

    // MARK: Derived (always from active events only)

    /// End of a period: its length, or `currentTime` while running, or the last event's time.
    public func end(of period: PeriodRecord, currentTime: TimeInterval? = nil) -> TimeInterval {
        if let length = period.length { return length }
        if let currentTime { return currentTime }
        return activeEvents.filter { $0.period == period.index }.map(\.time).max() ?? 0
    }

    /// Possession segments for all periods, or just one.
    public func segments(period: Int? = nil, currentTime: TimeInterval? = nil) -> [PossessionSegment] {
        let active = activeEvents
        return periods
            .filter { period == nil || $0.index == period }
            .flatMap { record in
                PossessionEngine.segments(
                    events: active,
                    period: record.index,
                    end: end(of: record, currentTime: currentTime),
                    timeouts: restartTimeouts
                )
            }
    }

    /// Stats for the whole match, or just one period.
    public func stats(period: Int? = nil, currentTime: TimeInterval? = nil) -> MatchStats {
        let segs = segments(period: period, currentTime: currentTime)
        let evs = activeEvents.filter { period == nil || $0.period == period }
        return MatchStats.compute(segments: segs, events: evs)
    }

    /// The third the ball is in, in the running period at `time`: the latest zone tap or automatic zone.
    /// `nil` if no period is running or nothing has set it yet.
    public func pitchThird(at time: TimeInterval) -> PitchThird? {
        guard let period = currentPeriod else { return nil }
        let events = activeEvents.filter { $0.period == period && $0.time <= time }
        return PossessionEngine.ordered(events).last(where: { $0.pitchThird != nil })?.pitchThird
    }

    /// The ball state in the running period at `time` (`.dead` if no period is running).
    public func ballState(at time: TimeInterval) -> BallState {
        guard let period = currentPeriod else { return .dead }
        return PossessionEngine.state(events: activeEvents, period: period, at: time, timeouts: restartTimeouts)
    }
}
