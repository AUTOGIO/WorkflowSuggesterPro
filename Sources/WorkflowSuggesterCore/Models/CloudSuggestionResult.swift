import Foundation

/// Plain Codable DTO for parsing free-text LLM JSON output (both the cloud providers and,
/// after guided generation was abandoned, the on-device path too — see
/// FoundationModelsSuggestionService), then mapped into the public SuggestionResult.
struct CloudSuggestionResult: Codable, Sendable {
    let title: String
    let rationale: String
    let implementation: String
    let savings: String

    // On-device models sometimes omit "savings" even when the prompt requires it.
    // A missing or null value is Medium, the same bucket used for unrecognized text.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        rationale = try container.decode(String.self, forKey: .rationale)
        implementation = try container.decode(String.self, forKey: .implementation)
        savings = try container.decodeIfPresent(String.self, forKey: .savings) ?? "Medium"
    }

    func toSuggestionResult() -> SuggestionResult {
        let normalizedSavings: String
        switch savings.lowercased() {
        case "high": normalizedSavings = "High"
        case "low": normalizedSavings = "Low"
        default: normalizedSavings = "Medium"
        }
        return SuggestionResult(
            title: title,
            rationale: rationale,
            implementation: implementation,
            savings: normalizedSavings
        )
    }
}
