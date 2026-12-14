import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--unregister") {
            try? SMAppService.mainApp.unregister()
            exit(0)
        }
        // a second copy would fight over the port and the API
        let id = Bundle.main.bundleIdentifier ?? ""
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 { exit(0) }
    }
}

@main
struct AnkerHubDisplayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: Model

    init() {
        // must not start a server or send anything when only unregistering
        _model = StateObject(wrappedValue: Model(live: !CommandLine.arguments.contains("--unregister")))
    }

    var body: some Scene {
        MenuBarExtra("AnkerHubDisplay", systemImage: "display") { MenuView(model: model) }
            .menuBarExtraStyle(.window)
        Window("AnkerHubDisplay", id: "main") { MainView(model: model) }
            .defaultSize(width: 920, height: 680)
    }
}
