import SwiftUI
import AppKit

enum Disk {
    /// Capacidade total e espaço livre do volume da pasta pessoal.
    static func read() -> (total: Int64, free: Int64) {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        else { return (0, 0) }
        return (Int64(v.volumeTotalCapacity ?? 0), v.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}

@MainActor
final class DiskInfo: ObservableObject {
    @Published var total: Int64 = 0
    @Published var free: Int64 = 0

    init() { refresh() }

    func refresh() { (total, free) = Disk.read() }
}

struct MenuBarContent: View {
    @ObservedObject var disk: DiskInfo
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            DiskRing(free: disk.free, total: disk.total, size: 130)
            Button("Abrir CleanMac") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderedProminent)
            Button("Sair") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 190)
        .onAppear { disk.refresh() }
    }
}
