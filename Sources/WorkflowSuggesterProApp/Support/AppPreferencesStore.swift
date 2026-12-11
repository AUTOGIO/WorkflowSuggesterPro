import Foundation

struct AppPreferences: Codable, Sendable {
    var lookbackDays: Int
    var minOccurrences: Int
    var providerMode: AppModel.ProviderMode
    /// One-time consent: the user has acknowledged that the cloud path transmits app names
    /// and truncated window titles to Anthropic/OpenAI.
    var hasAcknowledgedCloudDataSharing: Bool
    /// When true, the GUI resumes the in-process collector the next time it opens.
    var isTrackingEnabled: Bool

    static let defaults = AppPreferences(lookbackDays: 14, minOccurrences: 4, providerMode: .onDeviceFirst)

    init(
        lookbackDays: Int,
        minOccurrences: Int,
        providerMode: AppModel.ProviderMode,
        hasAcknowledgedCloudDataSharing: Bool = false,
        isTrackingEnabled: Bool = false
    ) {
        self.lookbackDays = lookbackDays
        self.minOccurrences = minOccurrences
        self.providerMode = providerMode
        self.hasAcknowledgedCloudDataSharing = hasAcknowledgedCloudDataSharing
        self.isTrackingEnabled = isTrackingEnabled
    }

    // Tolerant decoding: preferences written by older app versions lack newer keys —
    // decodeIfPresent keeps those loads working instead of falling back to full defaults.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lookbackDays = try container.decodeIfPresent(Int.self, forKey: .lookbackDays) ?? 14
        minOccurrences = try container.decodeIfPresent(Int.self, forKey: .minOccurrences) ?? 4
        providerMode = try container.decodeIfPresent(AppModel.ProviderMode.self, forKey: .providerMode) ?? .onDeviceFirst
        hasAcknowledgedCloudDataSharing = try container.decodeIfPresent(Bool.self, forKey: .hasAcknowledgedCloudDataSharing) ?? false
        isTrackingEnabled = try container.decodeIfPresent(Bool.self, forKey: .isTrackingEnabled) ?? false
    }
}

// Not Sendable: UserDefaults doesn't conform, and this type is only ever touched from
// AppModel's @MainActor context — never captured by a Task.detached closure.
struct AppPreferencesStore {
    private let userDefaults: UserDefaults
    private let key = "WorkflowSuggesterPro.preferences"

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func load() -> AppPreferences {
        guard let data = userDefaults.data(forKey: key),
              let preferences = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return .defaults
        }
        return preferences
    }

    func save(_ preferences: AppPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        userDefaults.set(data, forKey: key)
    }
}
