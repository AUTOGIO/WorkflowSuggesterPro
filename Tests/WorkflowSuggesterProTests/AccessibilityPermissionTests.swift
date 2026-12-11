import Testing
@testable import WorkflowSuggesterCore

@Test func deniedMessageNamesSystemAndAppProtectionOverride() {
    #expect(AccessibilityPermission.deniedMessage.contains("System & App Protection Override"))
    #expect(AccessibilityPermission.settingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
}
