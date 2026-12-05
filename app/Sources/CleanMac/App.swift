import SwiftUI

@main
struct CleanMacApp: App {
    @StateObject private var disk = DiskInfo()

    var body: some Scene {
        Window("CleanMac", id: "main") {
            ContentView()
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 880, height: 600)

        MenuBarExtra("CleanMac", systemImage: "sparkles") {
            MenuBarContent(disk: disk)
        }
        .menuBarExtraStyle(.window)
    }
}
