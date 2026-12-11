import Foundation
import Testing
@testable import WorkflowSuggesterCore

private func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("WorkflowSuggesterProActivity-\(UUID().uuidString)", isDirectory: true)
}

@Test func reducerClosesWindowWhenAppGoesIdleAndReturns() {
    let reducer = ActivityIntervalReducer()
    var state = ActivityIntervalReducer.State()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let xcode = FrontmostAppSnapshot(name: "Xcode", bundleID: "com.apple.dt.Xcode", pid: 10, windowTitle: "App")
    let finder = FrontmostAppSnapshot(name: "Finder", bundleID: "com.apple.finder", pid: 20, windowTitle: "Desktop")

    let opened = reducer.apply(ActivityObservation(at: start, app: xcode, isIdle: false), to: &state)
    #expect(opened.isEmpty)

    let idle = reducer.apply(ActivityObservation(at: start.addingTimeInterval(30), app: xcode, isIdle: true), to: &state)
    #expect(idle.contains { $0.kind == .window && $0.app == "Xcode" && $0.title == "App" && $0.duration == 30 })
    #expect(idle.contains { $0.kind == .afk && $0.status == "not-afk" && $0.duration == 30 })

    let resumed = reducer.apply(ActivityObservation(at: start.addingTimeInterval(200), app: finder, isIdle: false), to: &state)
    #expect(resumed.contains { $0.kind == .afk && $0.status == "afk" && $0.duration == 170 })
    #expect(!resumed.contains { $0.kind == .window })

    let unchanged = reducer.apply(ActivityObservation(at: start.addingTimeInterval(210), app: finder, isIdle: false), to: &state)
    #expect(unchanged.isEmpty)
}

@Test func reducerSplitsOnWindowTitleChange() {
    let reducer = ActivityIntervalReducer()
    var state = ActivityIntervalReducer.State()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let first = FrontmostAppSnapshot(name: "Xcode", bundleID: "com.apple.dt.Xcode", pid: 10, windowTitle: "One")
    let second = FrontmostAppSnapshot(name: "Xcode", bundleID: "com.apple.dt.Xcode", pid: 10, windowTitle: "Two")

    _ = reducer.apply(ActivityObservation(at: start, app: first, isIdle: false), to: &state)
    let closed = reducer.apply(ActivityObservation(at: start.addingTimeInterval(15), app: second, isIdle: false), to: &state)

    #expect(closed.contains { $0.kind == .window && $0.title == "One" && $0.duration == 15 })
}

@Test func storeRoundTripKeepsLookbackAndFeedsRecurrence() throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try ActivityHistoryStore(directory: directory)
    let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    let events = [
        ActivityEvent(timestamp: epoch, duration: 60, kind: .window, app: "Xcode", title: "WorkflowSuggesterPro"),
        ActivityEvent(timestamp: epoch.addingTimeInterval(100), duration: 60, kind: .window, app: "Xcode", title: "WorkflowSuggesterPro"),
        ActivityEvent(timestamp: epoch.addingTimeInterval(200), duration: 60, kind: .window, app: "Xcode", title: "WorkflowSuggesterPro"),
        ActivityEvent(timestamp: epoch.addingTimeInterval(300), duration: 60, kind: .window, app: "Xcode", title: "WorkflowSuggesterPro"),
        ActivityEvent(timestamp: epoch, duration: 400, kind: .afk, status: "not-afk"),
        ActivityEvent(timestamp: epoch.addingTimeInterval(-10 * 86_400), duration: 30, kind: .window, app: "Finder", title: "Old"),
    ]
    try store.append(events)
    try store.prune(keepingEventsSince: epoch.addingTimeInterval(-86_400))

    let loaded = try store.load(since: epoch.addingTimeInterval(-86_400))
    #expect(!loaded.contains { $0.title == "Old" })

    let windows = loaded.filter { $0.kind == .window }
    let afk = loaded.filter { $0.kind == .afk }
    let active = AFKFilter().filterToActive(windowEvents: windows, afkEvents: afk)
    let recurring = RecurrenceDetector().detect(events: active, minOccurrences: 4)

    #expect(recurring.count == 1)
    #expect(recurring[0].app == "Xcode")
    #expect(recurring[0].title == "WorkflowSuggesterPro")
    #expect(recurring[0].occurrences == 4)
}

@Test func emptyHistoryPipelineDoesNotCallCloud() async throws {
    let directory = tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = try ActivityHistoryStore(directory: directory)

    let result = try await WorkflowPipeline(historyDirectory: directory).run(
        config: WorkflowPipelineConfig(lookbackDays: 14, minOccurrences: 4, maxWorkflowsInPrompt: 5)
    )

    #expect(result.recurringWorkflows.isEmpty)
    #expect(result.suggestions.isEmpty)
    #expect(result.writtenScriptURLs.isEmpty)
}

@Test func cloudConsentEnvironmentIsPresenceOnly() {
    #expect(CloudDataSharingConsent.isAcknowledged(
        environment: ["WORKFLOWSUGGESTER_CLOUD_CONSENT": "0"],
        userDefaults: emptyDefaults()
    ))
    #expect(CloudDataSharingConsent.isAcknowledged(
        environment: ["WORKFLOWSUGGESTER_CLOUD_CONSENT": "false"],
        userDefaults: emptyDefaults()
    ))
    #expect(!CloudDataSharingConsent.isAcknowledged(environment: [:], userDefaults: emptyDefaults()))
}

private func emptyDefaults() -> UserDefaults {
    UserDefaults(suiteName: "WorkflowSuggesterProTests.\(UUID().uuidString)")!
}
