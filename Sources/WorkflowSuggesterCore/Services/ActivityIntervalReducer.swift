import Foundation

public struct FrontmostAppSnapshot: Sendable, Equatable {
    public var name: String
    public var bundleID: String
    public var pid: Int32
    public var windowTitle: String?

    public init(name: String, bundleID: String, pid: Int32, windowTitle: String?) {
        self.name = name
        self.bundleID = bundleID
        self.pid = pid
        self.windowTitle = windowTitle
    }
}

public struct ActivityObservation: Sendable, Equatable {
    public let at: Date
    public let app: FrontmostAppSnapshot?
    public let isIdle: Bool

    public init(at: Date, app: FrontmostAppSnapshot?, isIdle: Bool) {
        self.at = at
        self.app = app
        self.isIdle = isIdle
    }
}

/// Turns frontmost-app, window-title, and idle observations into closed window and AFK intervals.
/// Idle threshold matches ActivityWatch's usual 180 seconds so recurrence totals stay comparable.
/// The reducer is pure: the collector feeds it snapshots and persists only the events it closes.
public struct ActivityIntervalReducer: Sendable {
    public static let defaultIdleThreshold: TimeInterval = 180

    public struct State: Sendable, Equatable {
        public var segmentStart: Date?
        public var app: FrontmostAppSnapshot?
        public var isIdle: Bool

        public init(segmentStart: Date? = nil, app: FrontmostAppSnapshot? = nil, isIdle: Bool = false) {
            self.segmentStart = segmentStart
            self.app = app
            self.isIdle = isIdle
        }
    }

    public let idleThreshold: TimeInterval

    public init(idleThreshold: TimeInterval = ActivityIntervalReducer.defaultIdleThreshold) {
        self.idleThreshold = idleThreshold
    }

    /// Opens a segment on the first observation. Later observations close the previous
    /// segment only when idle state or app/title identity changes.
    public func apply(_ observation: ActivityObservation, to state: inout State) -> [ActivityEvent] {
        guard let start = state.segmentStart else {
            state.segmentStart = observation.at
            state.app = observation.app
            state.isIdle = observation.isIdle
            return []
        }

        let idleChanged = state.isIdle != observation.isIdle
        let appChanged = Self.identityChanged(from: state.app, to: observation.app)
        guard idleChanged || appChanged else { return [] }

        let closed = Self.closedEvents(from: start, to: observation.at, app: state.app, isIdle: state.isIdle)
        state.segmentStart = observation.at
        state.app = observation.app
        state.isIdle = observation.isIdle
        return closed
    }

    /// Closes the open segment. Used when tracking stops so the current visit is stored.
    public func flush(at now: Date, state: inout State) -> [ActivityEvent] {
        guard let start = state.segmentStart, now > start else { return [] }
        let closed = Self.closedEvents(from: start, to: now, app: state.app, isIdle: state.isIdle)
        state.segmentStart = nil
        state.app = nil
        state.isIdle = false
        return closed
    }

    public func isIdle(secondsSinceLastInput: TimeInterval) -> Bool {
        secondsSinceLastInput >= idleThreshold
    }

    private static func identityChanged(from previous: FrontmostAppSnapshot?, to next: FrontmostAppSnapshot?) -> Bool {
        if previous?.pid != next?.pid { return true }
        if previous?.name != next?.name { return true }
        if let nextTitle = next?.windowTitle, !nextTitle.isEmpty, nextTitle != previous?.windowTitle {
            return true
        }
        return false
    }

    private static func closedEvents(
        from start: Date,
        to end: Date,
        app: FrontmostAppSnapshot?,
        isIdle: Bool
    ) -> [ActivityEvent] {
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return [] }
        if isIdle {
            return [ActivityEvent(timestamp: start, duration: duration, kind: .afk, status: "afk")]
        }
        var events = [ActivityEvent(timestamp: start, duration: duration, kind: .afk, status: "not-afk")]
        if let app, !app.name.isEmpty, let title = app.windowTitle, !title.isEmpty {
            events.append(ActivityEvent(
                timestamp: start,
                duration: duration,
                kind: .window,
                app: app.name,
                title: title
            ))
        }
        return events
    }
}
