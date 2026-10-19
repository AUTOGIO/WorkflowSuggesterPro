import Foundation
import Testing
@testable import WorkflowSuggesterCore

private func sampleWorkflows() -> [RecurringWorkflow] {
    [RecurringWorkflow(app: "Xcode", title: "WorkflowSuggesterPro", occurrences: 5, totalDuration: 600)]
}

@Test func promptStatesConfiguredLookbackWindow() {
    let prompt = WorkflowPromptFormatting.jsonPrompt(for: sampleWorkflows(), lookbackDays: 30)

    #expect(prompt.contains("last 30 days"))
    #expect(!prompt.contains("last 14 days"))
}

@Test func promptDefaultsToFourteenDays() {
    let prompt = WorkflowPromptFormatting.jsonPrompt(for: sampleWorkflows())

    #expect(prompt.contains("last 14 days"))
}
