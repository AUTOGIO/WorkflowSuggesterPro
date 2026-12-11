import AppKit
@preconcurrency import ApplicationServices

public enum AccessibilityPermission {
    /// macOS 27 records this grant under System & App Protection Override, not the assistive-technology Accessibility list.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    public static let deniedMessage = "Window titles stay unavailable until WorkflowSuggester Pro is allowed in System Settings → Privacy & Security → System & App Protection Override, with control of the entire Mac. That is what lets the app read whichever app is frontmost. If the app is already listed, remove it and add the current dist/WorkflowSuggester Pro.app again, then quit and reopen."

    public static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// `AXIsProcessTrusted()` is the fast check. On macOS 27 it can stay false while a window-title read of another app still succeeds, so a successful read counts as granted. Reading this app's own window does not count.
    @MainActor
    public static func resolvedTrust() -> Bool {
        if isTrusted { return true }
        guard let target = probeTarget() else { return false }
        let result = focusedWindowAttributeResult(pid: target.processIdentifier)
        return result == .success || result == .noValue
    }

    /// Prompts for Accessibility trust when it is missing. A no-op once the app is trusted.
    @discardableResult
    public static func promptIfNeeded() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public static func openSystemSettings() {
        NSWorkspace.shared.open(settingsURL)
    }

    @MainActor
    private static func probeTarget() -> NSRunningApplication? {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier > 0,
           frontmost.processIdentifier != selfPID {
            return frontmost
        }
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.finder"
                && $0.processIdentifier > 0
                && $0.processIdentifier != selfPID
        }
    }

    @MainActor
    private static func focusedWindowAttributeResult(pid: pid_t) -> AXError {
        let application = AXUIElementCreateApplication(pid)
        var windowRef: CFTypeRef?
        return AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &windowRef)
    }
}
