import Foundation

/// A period (half) of a match. `length` is `nil` while it is still running.
public struct PeriodRecord: Codable, Hashable, Sendable {
    public var index: Int
    public var length: TimeInterval?

    public init(index: Int, length: TimeInterval? = nil) {
        self.index = index
        self.length = length
    }
}

/// The raw record of a match: periods and every tagged event.
/// Possession, segments and stats are always derived from this, never stored.
public struct MatchLog: Codable, Hashable, Sendable {
    /// Events in the order they were recorded (not necessarily time order after edits).
    public private(set) var events: [MatchEvent] = []
    public private(set) var periods: [PeriodRecord] = []
    /// Restart timeouts used for this match (stored with it, so old matches keep their numbers).
    public var restartTimeouts: RestartTimeouts = .standard
    /// Whether passes were tagged in this match. When `false`, pass stats mean nothing and should be hidden.
    public var passesTracked = false

    public init(restartTimeouts: RestartTimeouts = .standard) {
        self.restartTimeouts = restartTimeouts
    }

    // MARK: Periods

    /// The running period, if any.
    public var currentPeriod: Int? {
        periods.last(where: { $0.length == nil })?.index
    }

    /// Starts the next period. Returns its number, or `nil` if a period is already running.
    @discardableResult
    public mutating func startPeriod() -> Int? {
        guard currentPeriod == nil else { return nil }
        let index = (periods.last?.index ?? 0) + 1
        periods.append(PeriodRecord(index: index))
        return index
    }

    /// Ends the running period after `time` seconds.
    public mutating func endPeriod(at time: TimeInterval) {
        guard let i = periods.lastIndex(where: { $0.length == nil }) else { return }
        periods[i].length = time
    }

    // MARK: Events

    /// Records an event in the running period. Returns `nil` if no period is running.
    @discardableResult
    public mutating func record(
        _ type: EventType,
        team: Team?,
        detail: EventDetail? = nil,
        at time: TimeInterval
    ) -> MatchEvent? {
        guard let period = currentPeriod else { return nil }
        let event = MatchEvent(period: period, time: time, type: type, team: team, detail: detail)
        events.append(event)
        return event
    }

    /// Adds an event as-is (e.g. when loading or inserting a missed tap).
    public mutating func append(_ event: MatchEvent) {
        events.append(event)
    }

    /// Removes the most recently recorded event and returns it.
    @discardableResult
    public mutating func undo() -> MatchEvent? {
        events.popLast()
    }

    public mutating func remove(id: MatchEvent.ID) {
        events.removeAll { $0.id == id }
    }

    /// Replaces the event with the same id (e.g. corrected time or team).
    public mutating func update(_ event: MatchEvent) {
        guard let i = events.firstIndex(where: { $0.id == event.id }) else { return }
        events[i] = event
    }

    // MARK: Derived

    /// End of a period: its length, or `currentTime` while running, or the last event's time.
    public func end(of period: PeriodRecord, currentTime: TimeInterval? = nil) -> TimeInterval {
        if let length = period.length { return length }
        if let currentTime { return currentTime }
        return events.filter { $0.period == period.index }.map(\.time).max() ?? 0
    }

    /// Possession segments for all periods, or just one.
    public func segments(period: Int? = nil, currentTime: TimeInterval? = nil) -> [PossessionSegment] {
        periods
            .filter { period == nil || $0.index == period }
            .flatMap { record in
                PossessionEngine.segments(
                    events: events,
                    period: record.index,
                    end: end(of: record, currentTime: currentTime),
                    timeouts: restartTimeouts
                )
            }
    }

    /// Stats for the whole match, or just one period.
    public func stats(period: Int? = nil, currentTime: TimeInterval? = nil) -> MatchStats {
        let segs = segments(period: period, currentTime: currentTime)
        let evs = events.filter { period == nil || $0.period == period }
        return MatchStats.compute(segments: segs, events: evs)
    }

    /// The ball state in the running period at `time` (`.dead` if no period is running).
    public func ballState(at time: TimeInterval) -> BallState {
        guard let period = currentPeriod else { return .dead }
        return PossessionEngine.state(events: events, period: period, at: time, timeouts: restartTimeouts)
    }
}
