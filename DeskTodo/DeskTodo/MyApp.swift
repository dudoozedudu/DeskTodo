import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        registerLaunchAtLoginIfNeeded()
        DesktopWidgetController.shared.start()
        MenuBarController.shared.start()
    }

    private func registerLaunchAtLoginIfNeeded() {
        let service = SMAppService.mainApp
        if service.status != .enabled {
            do {
                try service.register()
            } catch {
                NSLog("DeskTodo SMAppService registration skipped/failed: \(error.localizedDescription)")
            }
        }
    }
}

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
