import SwiftUI

@main
struct UniversalNumberDisplayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Settings {
            SettingsView(model: AppModel.shared)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusMenu = StatusMenu(model: AppModel.shared)
        AppModel.shared.start()
        observeSettingsWindow()
    }

    /// Nach dem Schließen der Einstellungen ist die App wieder nur in der Menüleiste.
    private func observeSettingsWindow() {
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosed),
                                               name: NSWindow.willCloseNotification, object: nil)
    }

    @objc private func windowClosed(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if window?.identifier?.rawValue.contains("Settings") == true {
            AppModel.shared.testValue = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.stop()
    }
}
