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

        MenuBarExtra {
            MenuBarContent(disk: disk)
        } label: {
            Image(nsImage: MenuBarGlyph.image())
        }
        .menuBarExtraStyle(.window)
    }
}
