import Foundation

public struct WorkflowPipelineConfig: Sendable {
    public let lookbackDays: Int
    public let minOccurrences: Int
    public let maxWorkflowsInPrompt: Int
    public let forceCloud: Bool
    public let cloudDataSharingAcknowledged: Bool
    public let environment: [String: String]

    public init(
        lookbackDays: Int = 14,
        minOccurrences: Int = 4,
        maxWorkflowsInPrompt: Int = 5,
        forceCloud: Bool = false,
        cloudDataSharingAcknowledged: Bool = false,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.lookbackDays = lookbackDays
        self.minOccurrences = minOccurrences
        self.maxWorkflowsInPrompt = maxWorkflowsInPrompt
        self.forceCloud = forceCloud
        self.cloudDataSharingAcknowledged = cloudDataSharingAcknowledged
        self.environment = environment
    }
}

public enum GenerationSource: Sendable, Equatable {
    case onDevice
    case cloud(provider: String)
}

public struct PipelineResult: Sendable {
    public let recurringWorkflows: [RecurringWorkflow]
    public let suggestions: [SuggestionResult]
    public let writtenScriptURLs: [URL]
    public let source: GenerationSource
}

public struct WorkflowPipeline: Sendable {
    private let historyDirectory: URL?

    public init(historyDirectory: URL? = nil) {
        self.historyDirectory = historyDirectory
    }

    public func run(
        config: WorkflowPipelineConfig,
        onStatus: @Sendable (String) async -> Void = { _ in }
    ) async throws -> PipelineResult {
        let store: ActivityHistoryStore
        if let historyDirectory {
            store = try ActivityHistoryStore(directory: historyDirectory)
        } else {
            store = try ActivityHistoryStore()
        }

        let since = Date().addingTimeInterval(-Double(config.lookbackDays) * 86400)
        let loaded = try store.load(since: since)
        let windowEvents = loaded.filter { $0.kind == .window }
        let afkEvents = loaded.filter { $0.kind == .afk }

        if windowEvents.isEmpty {
            if AccessibilityPermission.isTrusted {
                await onStatus("No local activity history in the last \(config.lookbackDays) days. Open WorkflowSuggester Pro and start tracking. History is recorded only while the app is open.")
            } else {
                await onStatus(AccessibilityPermission.deniedMessage)
            }
        } else if windowEvents.allSatisfy({ ($0.title ?? "").isEmpty }), !AccessibilityPermission.isTrusted {
            await onStatus(AccessibilityPermission.deniedMessage)
        }

        let events: [ActivityEvent]
        if afkEvents.contains(where: { $0.status == "not-afk" }) {
            events = AFKFilter().filterToActive(windowEvents: windowEvents, afkEvents: afkEvents)
        } else if !windowEvents.isEmpty {
            await onStatus("No active intervals recorded; using unfiltered window events.")
            events = windowEvents
        } else {
            events = windowEvents
        }

        let recurring = RecurrenceDetector().detect(events: events, minOccurrences: config.minOccurrences)
        guard !recurring.isEmpty else {
            return PipelineResult(recurringWorkflows: [], suggestions: [], writtenScriptURLs: [], source: .onDevice)
        }

        let promptWorkflows = Array(recurring.prefix(config.maxWorkflowsInPrompt))

        let suggestions: [SuggestionResult]
        let source: GenerationSource

        if config.forceCloud {
            suggestions = try await cloudSuggestions(for: promptWorkflows, config: config, onStatus: onStatus, status: "Using cloud provider…")
            source = .cloud(provider: config.environment["WORKFLOWSUGGESTER_PROVIDER"] ?? "auto")
        } else if #available(macOS 26.0, iOS 26.0, *) {
            do {
                await onStatus("Generating on-device with Apple Intelligence…")
                suggestions = try await FoundationModelsSuggestionService()
                    .generateSuggestions(for: promptWorkflows, lookbackDays: config.lookbackDays)
                source = .onDevice
            } catch let error as FoundationModelsSuggestionError {
                suggestions = try await cloudSuggestions(
                    for: promptWorkflows,
                    config: config,
                    onStatus: onStatus,
                    status: "On-device unavailable (\(error.description)). Falling back to cloud…"
                )
                source = .cloud(provider: config.environment["WORKFLOWSUGGESTER_PROVIDER"] ?? "auto")
            }
        } else {
            suggestions = try await cloudSuggestions(
                for: promptWorkflows,
                config: config,
                onStatus: onStatus,
                status: "On-device not available on this OS. Using cloud provider…"
            )
            source = .cloud(provider: config.environment["WORKFLOWSUGGESTER_PROVIDER"] ?? "auto")
        }

        let writer = try AutomationScriptWriter()
        let paths = try writer.write(suggestions, timestamp: Date())

        return PipelineResult(
            recurringWorkflows: recurring,
            suggestions: suggestions,
            writtenScriptURLs: paths,
            source: source
        )
    }

    private func cloudSuggestions(
        for workflows: [RecurringWorkflow],
        config: WorkflowPipelineConfig,
        onStatus: @Sendable (String) async -> Void,
        status: String
    ) async throws -> [SuggestionResult] {
        guard config.cloudDataSharingAcknowledged else {
            throw CloudDataSharingError.consentRequired
        }
        await onStatus(status)
        return try await CloudSuggestionService(environment: config.environment)
            .generateSuggestions(for: workflows, lookbackDays: config.lookbackDays)
    }
}
