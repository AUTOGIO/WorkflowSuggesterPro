import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Do not call setActivationPolicy here. The bundle is already a regular,
        // Dock-visible app, and changing the policy after launch removes the menu bar extra.
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct WorkflowSuggesterProApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup("WorkflowSuggester Pro", id: AppScene.dashboard) {
            DashboardView()
                .environment(appModel)
        }
        .defaultSize(width: 900, height: 640)

        Settings {
            PreferencesView().environment(appModel)
        }
    }
}
