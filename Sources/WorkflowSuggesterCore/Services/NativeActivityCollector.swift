import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation

/// C callback target. `owner` is touched only after hopping to the main actor.
private final class AXCallbackBridge: @unchecked Sendable {
    nonisolated(unsafe) weak var owner: NativeActivityCollector?

    func deliver(title: String?) {
        let owner = owner
        Task { @MainActor in
            owner?.handleTitleChange(title)
        }
    }
}

private func nativeActivityAXCallback(
    _ observer: AXObserver,
    _ element: AXUIElement,
    _ notification: CFString,
    _ info: CFDictionary,
    _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let bridge = Unmanaged<AXCallbackBridge>.fromOpaque(refcon).takeUnretainedValue()
    var titleRef: CFTypeRef?
    let copied = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
    let title: String? = copied == .success ? titleRef as? String : nil
    bridge.deliver(title: title)
}

/// Records frontmost-app, Accessibility window titles, and idle intervals while the GUI is open.
/// Started and stopped by the app. Does not install a LaunchAgent or spawn processes.
@MainActor
public final class NativeActivityCollector {
    public private(set) var isRunning = false
    public var onEvents: (@MainActor ([ActivityEvent]) -> Void)?

    private let reducer = ActivityIntervalReducer()
    private var state = ActivityIntervalReducer.State()
    private var activationTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var axObserver: AXObserver?
    private var observedPID: pid_t?
    private let bridge = AXCallbackBridge()

    public init() {
        bridge.owner = self
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        _ = AccessibilityPermission.promptIfNeeded()
        observe(app: Self.frontmostSnapshot(), at: Date())
        activationTask = Task { [weak self] in
            let sequence = NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didActivateApplicationNotification
            )
            for await notification in sequence {
                guard let self, self.isRunning else { return }
                let snapshots = [notification].compactMap { note -> FrontmostAppSnapshot? in
                    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                        return nil
                    }
                    return Self.snapshot(from: app)
                }
                self.observe(app: snapshots.first ?? Self.frontmostSnapshot(), at: Date())
            }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.isRunning else { return }
                self.observe(app: Self.frontmostSnapshot(), at: Date())
            }
        }
    }

    public func stop() {
        guard isRunning else { return }
        activationTask?.cancel()
        pollTask?.cancel()
        activationTask = nil
        pollTask = nil
        let closed = reducer.flush(at: Date(), state: &state)
        publish(closed)
        detachObserver()
        isRunning = false
    }

    func handleTitleChange(_ title: String?) {
        guard isRunning else { return }
        guard var app = state.app ?? Self.frontmostSnapshot() else { return }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else { return }
        app.windowTitle = trimmed
        observe(app: app, at: Date())
    }

    private func observe(app: FrontmostAppSnapshot?, at date: Date) {
        if app?.pid != observedPID {
            attachObserver(pid: app?.pid)
        }
        let observation = ActivityObservation(at: date, app: app, isIdle: Self.isIdle())
        publish(reducer.apply(observation, to: &state))
    }

    private func publish(_ events: [ActivityEvent]) {
        guard !events.isEmpty else { return }
        onEvents?(events)
    }

    private func attachObserver(pid: Int32?) {
        detachObserver()
        guard let pid, pid > 0, AccessibilityPermission.resolvedTrust() else { return }
        var observer: AXObserver?
        let refcon = Unmanaged.passUnretained(bridge).toOpaque()
        let created = AXObserverCreateWithInfoCallback(pid, nativeActivityAXCallback, &observer)
        guard created == .success, let observer else { return }
        let element = AXUIElementCreateApplication(pid)
        AXObserverAddNotification(observer, element, kAXFocusedWindowChangedNotification as CFString, refcon)
        AXObserverAddNotification(observer, element, kAXTitleChangedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        axObserver = observer
        observedPID = pid
    }

    private func detachObserver() {
        if let axObserver, let observedPID {
            let element = AXUIElementCreateApplication(observedPID)
            AXObserverRemoveNotification(axObserver, element, kAXFocusedWindowChangedNotification as CFString)
            AXObserverRemoveNotification(axObserver, element, kAXTitleChangedNotification as CFString)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(axObserver), .defaultMode)
        }
        axObserver = nil
        observedPID = nil
    }

    private static func isIdle() -> Bool {
        let idle = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: ~UInt32(0))!
        )
        return ActivityIntervalReducer().isIdle(secondsSinceLastInput: idle)
    }

    private static func frontmostSnapshot() -> FrontmostAppSnapshot? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return snapshot(from: app)
    }

    /// Copies Sendable fields off `NSRunningApplication` before any actor hop.
    private static func snapshot(from app: NSRunningApplication) -> FrontmostAppSnapshot? {
        let pid = app.processIdentifier
        guard pid > 0 else { return nil }
        let title = AccessibilityPermission.resolvedTrust() ? focusedWindowTitle(pid: pid) : nil
        return FrontmostAppSnapshot(
            name: app.localizedName ?? "",
            bundleID: app.bundleIdentifier ?? "",
            pid: pid,
            windowTitle: title
        )
    }

    private static func focusedWindowTitle(pid: pid_t) -> String? {
        let application = AXUIElementCreateApplication(pid)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let window = windowRef.flatMap({ $0 as! AXUIElement? }) else { return nil }
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
