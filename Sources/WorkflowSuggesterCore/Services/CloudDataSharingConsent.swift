import Foundation

public enum CloudDataSharingError: Error, CustomStringConvertible, Equatable {
    case consentRequired

    public var description: String {
        "Cloud data sharing is not acknowledged. App names and window titles (truncated to 40 characters) would be sent to Anthropic or OpenAI. Acknowledge sharing in WorkflowSuggester Pro, or set WORKFLOWSUGGESTER_CLOUD_CONSENT to any value, then retry."
    }
}

/// Shared acknowledgement for the GUI preferences blob and the CLI environment.
/// `WORKFLOWSUGGESTER_CLOUD_CONSENT` is presence-only: any value, including `0` or `false`, counts.
public enum CloudDataSharingConsent {
    public static let preferencesKey = "WorkflowSuggesterPro.preferences"
    public static let environmentKey = "WORKFLOWSUGGESTER_CLOUD_CONSENT"
    public static let preferencesFlag = "hasAcknowledgedCloudDataSharing"

    public static func isAcknowledged(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        userDefaults: UserDefaults = .standard
    ) -> Bool {
        if environment[environmentKey] != nil { return true }
        guard let data = userDefaults.data(forKey: preferencesKey),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let flag = object[preferencesFlag] as? Bool else {
            return false
        }
        return flag
    }
}
