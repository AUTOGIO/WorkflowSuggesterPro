import Foundation

/// Keeps window events that overlap a "not-afk" period.
///
/// Deliberately doesn't clip event durations to the overlapping sub-interval — it keeps or
/// drops each window event whole. That's enough for RecurrenceDetector, which only needs
/// occurrence counts and rough totals, not precise durations.
public struct AFKFilter: Sendable {
    public init() {}

    public func filterToActive(windowEvents: [ActivityEvent], afkEvents: [ActivityEvent]) -> [ActivityEvent] {
        let notAFKIntervals: [(start: Date, end: Date)] = afkEvents.compactMap { event in
            guard event.kind == .afk, event.status == "not-afk" else { return nil }
            return (event.timestamp, event.timestamp.addingTimeInterval(event.duration))
        }

        // No usable AFK data — pass everything through rather than filtering to zero.
        guard !notAFKIntervals.isEmpty else { return windowEvents }

        return windowEvents.filter { event in
            let eventEnd = event.timestamp.addingTimeInterval(event.duration)
            return notAFKIntervals.contains { start, end in
                event.timestamp < end && start < eventEnd
            }
        }
    }
}
