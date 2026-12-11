import Foundation
import Testing
@testable import WorkflowSuggesterCore

@Test func selectsExplicitOpenAIProviderOverAnthropic() throws {
    let service = CloudSuggestionService(environment: [
        "WORKFLOWSUGGESTER_PROVIDER": "openai",
        "OPENAI_API_KEY": "test-openai",
        "ANTHROPIC_API_KEY": "test-anthropic",
    ])
    #expect(try service.selectProvider().name == "OpenAI")
}

@Test func selectsExplicitAnthropicProvider() throws {
    let service = CloudSuggestionService(environment: [
        "WORKFLOWSUGGESTER_PROVIDER": "anthropic",
        "ANTHROPIC_API_KEY": "test-anthropic",
    ])
    #expect(try service.selectProvider().name == "Anthropic")
}

@Test func autoDetectsAnthropicBeforeOpenAI() throws {
    let service = CloudSuggestionService(environment: [
        "ANTHROPIC_API_KEY": "test-anthropic",
        "OPENAI_API_KEY": "test-openai",
    ])
    #expect(try service.selectProvider().name == "Anthropic")
}

@Test func autoDetectsOpenAIWhenAnthropicKeyMissing() throws {
    let service = CloudSuggestionService(environment: [
        "OPENAI_API_KEY": "test-openai",
    ])
    #expect(try service.selectProvider().name == "OpenAI")
}

@Test func missingExplicitKeyThrows() {
    let service = CloudSuggestionService(environment: [
        "WORKFLOWSUGGESTER_PROVIDER": "anthropic",
    ])
    #expect(throws: LLMProviderError.self) {
        try service.selectProvider()
    }
}

@Test func missingAnyKeyThrows() {
    let service = CloudSuggestionService(environment: [:])
    #expect(throws: LLMProviderError.self) {
        try service.selectProvider()
    }
}
