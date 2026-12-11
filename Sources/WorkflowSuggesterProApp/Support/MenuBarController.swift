import AppKit

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    static let shared = MenuBarController()
    private var statusItem: NSStatusItem?
    private var appModel: AppModel?
    private var openPanel: (() -> Void)?

    func install(appModel: AppModel, openPanel: @escaping () -> Void) {
        self.appModel = appModel
        self.openPanel = openPanel
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = MenuBarIcon.image
            image.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.toolTip = "WorkflowSuggester Pro"
            button.setAccessibilityLabel("WorkflowSuggester Pro")
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(makeItem("Open Panel", action: #selector(openPanelAction)))

        let trackingTitle = appModel?.isTracking == true ? "Stop Tracking" : "Start Tracking"
        menu.addItem(makeItem(trackingTitle, action: #selector(toggleTracking)))

        let generating = appModel?.isGenerating == true
        let regenerate = makeItem(generating ? "Regenerating…" : "Regenerate Now", action: #selector(regenerate))
        regenerate.isEnabled = !generating
        menu.addItem(regenerate)

        menu.addItem(makeItem("Reveal Scripts Folder in Finder", action: #selector(revealScripts)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit", action: #selector(quit)))
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openPanelAction() {
        openPanel?()
    }

    @objc private func toggleTracking() {
        guard let appModel else { return }
        if appModel.isTracking {
            appModel.stopTracking()
        } else {
            appModel.startTracking()
        }
    }

    @objc private func regenerate() {
        appModel?.regenerate()
        openPanel?()
    }

    @objc private func revealScripts() {
        appModel?.revealScriptsFolder()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
