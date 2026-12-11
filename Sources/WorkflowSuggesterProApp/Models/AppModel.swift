import AppKit
import Foundation
import Observation
import WorkflowSuggesterCore

@MainActor
@Observable
final class AppModel {
    enum ProviderMode: String, CaseIterable, Codable, Identifiable {
        case onDeviceFirst, forceAnthropic, forceOpenAI
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .onDeviceFirst: return "Automatic (on-device first)"
            case .forceAnthropic: return "Anthropic (force cloud)"
            case .forceOpenAI: return "OpenAI (force cloud)"
            }
        }
    }

    // MARK: Data
    var recurringWorkflows: [RecurringWorkflow] = []
    var suggestions: [SuggestionResult] = []
    var generatedScripts: [GeneratedScriptSummary] = []

    // MARK: Status
    var isGenerating = false
    var lastStatusMessage = "Ready. Click Regenerate to scan recent activity."
    var lastGenerationSource: GenerationSource?
    var lastGeneratedAt: Date?
    var lastErrorMessage: String?
    var showCloudConsentAlert = false

    // MARK: Preferences (persisted via AppPreferencesStore)
    var lookbackDays: Int {
        didSet {
            persistPreferences()
            pruneHistory()
        }
    }
    var minOccurrences: Int { didSet { persistPreferences() } }
    var providerMode: ProviderMode { didSet { persistPreferences() } }
    var hasAcknowledgedCloudDataSharing: Bool { didSet { persistPreferences() } }
    var isTrackingEnabled: Bool { didSet { persistPreferences() } }

    var isTracking = false
    var accessibilityTrusted: Bool

    // MARK: Cloud API keys (Keychain-backed)
    var anthropicAPIKeyDraft = ""
    var openAIAPIKeyDraft = ""
    var isAnthropicKeyStored: Bool
    var isOpenAIKeyStored: Bool

    private static let maxWorkflowsInPrompt = 5
    private static let anthropicKeychainAccount = "anthropic_api_key"
    private static let openAIKeychainAccount = "openai_api_key"

    private let preferencesStore: AppPreferencesStore
    private let keychainStore: any SecretStoring
    private var scriptsDirectoryURL: URL?
    private var generationTask: Task<Void, Never>?
    private var terminateTask: Task<Void, Never>?
    private var activationRefreshTask: Task<Void, Never>?
    private var collector: NativeActivityCollector?

    init(
        preferencesStore: AppPreferencesStore = AppPreferencesStore(),
        keychainStore: any SecretStoring = KeychainStore()
    ) {
        self.preferencesStore = preferencesStore
        self.keychainStore = keychainStore
        let prefs = preferencesStore.load()
        lookbackDays = prefs.lookbackDays
        minOccurrences = prefs.minOccurrences
        providerMode = prefs.providerMode
        hasAcknowledgedCloudDataSharing = prefs.hasAcknowledgedCloudDataSharing
        isTrackingEnabled = prefs.isTrackingEnabled
        accessibilityTrusted = AccessibilityPermission.resolvedTrust()
        isAnthropicKeyStored = (try? keychainStore.loadSecret(account: Self.anthropicKeychainAccount)) != nil
        isOpenAIKeyStored = (try? keychainStore.loadSecret(account: Self.openAIKeychainAccount)) != nil

        if let writer = try? AutomationScriptWriter() {
            scriptsDirectoryURL = writer.outputDirectoryURL
            refreshGeneratedScripts()
        }

        terminateTask = Task { @MainActor [weak self] in
            let sequence = NotificationCenter.default.notifications(named: NSApplication.willTerminateNotification)
            for await _ in sequence {
                self?.stopTracking(disableResume: false)
            }
        }

        activationRefreshTask = Task { @MainActor [weak self] in
            let sequence = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
            for await _ in sequence {
                self?.refreshAccessibilityStatus()
            }
        }

        if isTrackingEnabled {
            startTracking()
        }
    }

    func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        lastStatusMessage = "Generation cancelled."
    }

    func acknowledgeCloudDataSharing() {
        hasAcknowledgedCloudDataSharing = true
        showCloudConsentAlert = false
        regenerate()
    }

    func regenerate() {
        guard !isGenerating else { return }
        lastErrorMessage = nil

        let providerMode = self.providerMode
        let anthropicKey = try? keychainStore.loadSecret(account: Self.anthropicKeychainAccount)
        let openAIKey = try? keychainStore.loadSecret(account: Self.openAIKeychainAccount)

        var env: [String: String] = [:]
        if let anthropicKey { env["ANTHROPIC_API_KEY"] = anthropicKey }
        if let openAIKey { env["OPENAI_API_KEY"] = openAIKey }

        let forceCloud: Bool
        switch providerMode {
        case .forceAnthropic:
            env["WORKFLOWSUGGESTER_PROVIDER"] = "anthropic"
            forceCloud = true
        case .forceOpenAI:
            env["WORKFLOWSUGGESTER_PROVIDER"] = "openai"
            forceCloud = true
        case .onDeviceFirst:
            forceCloud = false
        }

        // Consent gate: the cloud path transmits app names and truncated window titles.
        // It can run even in on-device-first mode (automatic fallback when the on-device
        // model is unavailable and a key is stored), so the gate is on possibility, not
        // just on the picker. One-time acknowledgement, persisted.
        let cloudPathPossible = forceCloud || anthropicKey != nil || openAIKey != nil
        if cloudPathPossible && !hasAcknowledgedCloudDataSharing {
            lastStatusMessage = "Confirm cloud data sharing to continue."
            showCloudConsentAlert = true
            return
        }

        isGenerating = true
        lastStatusMessage = "Scanning local activity history…"

        let config = WorkflowPipelineConfig(
            lookbackDays: self.lookbackDays,
            minOccurrences: self.minOccurrences,
            maxWorkflowsInPrompt: Self.maxWorkflowsInPrompt,
            forceCloud: forceCloud,
            cloudDataSharingAcknowledged: hasAcknowledgedCloudDataSharing,
            environment: env
        )

        generationTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let result = try await WorkflowPipeline().run(config: config) { status in
                    await MainActor.run { self.lastStatusMessage = status }
                }

                await MainActor.run {
                    self.recurringWorkflows = result.recurringWorkflows
                    if result.recurringWorkflows.isEmpty {
                        self.lastStatusMessage = "No recurring workflows found in the last \(config.lookbackDays) days."
                    } else {
                        self.suggestions = result.suggestions
                        self.lastGenerationSource = result.source
                        self.lastGeneratedAt = Date()
                        self.lastStatusMessage = "Wrote \(result.writtenScriptURLs.count) automation script(s)."
                        self.refreshGeneratedScripts()
                    }
                    self.isGenerating = false
                }
            } catch {
                await MainActor.run {
                    self.lastErrorMessage = String(describing: error)
                    self.lastStatusMessage = "Generation failed."
                    self.isGenerating = false
                }
            }
        }
    }

    func startTracking() {
        let collector = self.collector ?? NativeActivityCollector()
        self.collector = collector
        collector.onEvents = { [weak self] events in
            self?.persistActivity(events)
        }
        collector.start()
        isTracking = true
        isTrackingEnabled = true
        refreshAccessibilityStatus()
        if accessibilityTrusted {
            lastStatusMessage = "Tracking activity on this Mac. History stays in Application Support."
            lastErrorMessage = nil
        } else {
            lastStatusMessage = AccessibilityPermission.deniedMessage
            lastErrorMessage = AccessibilityPermission.deniedMessage
        }
    }

    func stopTracking(disableResume: Bool = true) {
        collector?.stop()
        isTracking = false
        if disableResume {
            isTrackingEnabled = false
            lastStatusMessage = "Tracking stopped."
        }
    }

    func refreshAccessibilityStatus() {
        let trusted = AccessibilityPermission.resolvedTrust()
        accessibilityTrusted = trusted
        guard trusted, lastErrorMessage == AccessibilityPermission.deniedMessage else { return }
        lastErrorMessage = nil
        if lastStatusMessage == AccessibilityPermission.deniedMessage {
            lastStatusMessage = isTracking
                ? "Tracking activity on this Mac. History stays in Application Support."
                : "Ready. Click Regenerate to scan recent activity."
        }
    }

    func openAccessibilitySettings() {
        AccessibilityPermission.openSystemSettings()
        refreshAccessibilityStatus()
    }

    func revealScriptsFolder() {
        guard let scriptsDirectoryURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([scriptsDirectoryURL])
    }

    func reveal(_ script: GeneratedScriptSummary) {
        NSWorkspace.shared.activateFileViewerSelecting([script.url])
    }

    // Keychain operations can fail (full keychain, permission prompts declined, etc.) —
    // surface the error and only flip state on success, so the UI never claims a key is
    // stored when it is not.
    func saveAnthropicKey() {
        guard !anthropicAPIKeyDraft.isEmpty else { return }
        do {
            try keychainStore.saveSecret(anthropicAPIKeyDraft, account: Self.anthropicKeychainAccount)
            isAnthropicKeyStored = true
            anthropicAPIKeyDraft = ""
        } catch {
            lastErrorMessage = "Could not save Anthropic key to Keychain: \(error.localizedDescription)"
        }
    }

    func clearAnthropicKey() {
        do {
            try keychainStore.deleteSecret(account: Self.anthropicKeychainAccount)
            isAnthropicKeyStored = false
        } catch {
            lastErrorMessage = "Could not remove Anthropic key from Keychain: \(error.localizedDescription)"
        }
    }

    func saveOpenAIKey() {
        guard !openAIAPIKeyDraft.isEmpty else { return }
        do {
            try keychainStore.saveSecret(openAIAPIKeyDraft, account: Self.openAIKeychainAccount)
            isOpenAIKeyStored = true
            openAIAPIKeyDraft = ""
        } catch {
            lastErrorMessage = "Could not save OpenAI key to Keychain: \(error.localizedDescription)"
        }
    }

    func clearOpenAIKey() {
        do {
            try keychainStore.deleteSecret(account: Self.openAIKeychainAccount)
            isOpenAIKeyStored = false
        } catch {
            lastErrorMessage = "Could not remove OpenAI key from Keychain: \(error.localizedDescription)"
        }
    }

    private func refreshGeneratedScripts() {
        guard let scriptsDirectoryURL else { generatedScripts = []; return }
        generatedScripts = GeneratedScriptsStore(directory: scriptsDirectoryURL).listScripts()
    }

    private func persistActivity(_ events: [ActivityEvent]) {
        do {
            let store = try ActivityHistoryStore()
            try store.append(events)
            try store.prune(keepingEventsSince: lookbackCutoff)
        } catch {
            lastErrorMessage = "Could not save activity history: \(error)"
        }
    }

    private func pruneHistory() {
        guard let store = try? ActivityHistoryStore() else { return }
        try? store.prune(keepingEventsSince: lookbackCutoff)
    }

    private var lookbackCutoff: Date {
        Date().addingTimeInterval(-Double(lookbackDays) * 86_400)
    }

    private func persistPreferences() {
        preferencesStore.save(AppPreferences(
            lookbackDays: lookbackDays,
            minOccurrences: minOccurrences,
            providerMode: providerMode,
            hasAcknowledgedCloudDataSharing: hasAcknowledgedCloudDataSharing,
            isTrackingEnabled: isTrackingEnabled
        ))
    }
}
