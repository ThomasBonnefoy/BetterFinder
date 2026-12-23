import BetterFinderCore
import SwiftUI

@main
struct BetterFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var volumeStore = VolumeStore()
    @State private var driveMonitor = DriveMonitor(store: LaunchOptions.driveStore)

    var body: some Scene {
        WindowGroup(id: WindowTabs.sceneID) {
            BrowserWindow()
                .environment(volumeStore)
                .environment(driveMonitor)
                .frame(minWidth: 640, minHeight: 360)
        }
        .defaultSize(width: 1040, height: 640)
        .commands {
            SidebarCommands()
            BrowserCommands()
        }

        Settings {
            SettingsView()
        }
        .defaultSize(width: 720, height: 540)
        .windowResizability(.contentMinSize)
    }
}
