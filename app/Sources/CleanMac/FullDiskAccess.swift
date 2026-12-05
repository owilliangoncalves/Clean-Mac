import SwiftUI
import AppKit

/// Sem Acesso Total ao Disco o macOS esconde a Lixeira, o Mail e outros dados: a análise
/// volta vazia e parece que não há nada a limpar.
enum FullDiskAccess {
    static var probes: [String] {
        [NSHomeDirectory() + "/.Trash", NSHomeDirectory() + "/Library/Safari"]
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    /// true: leitura permitida; false: o macOS negou; nil: nenhum local de teste existe.
    static func check(probes: [String], fm: FileManager = .default) -> Bool? {
        var result: Bool?
        for path in probes {
            do {
                _ = try fm.contentsOfDirectory(atPath: path)
                result = true
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                return false
            } catch {
                continue
            }
        }
        return result
    }
}

@MainActor
final class AccessModel: ObservableObject {
    @Published var fullDisk: Bool?
    @Published var dismissed = false
    private var observer: NSObjectProtocol?

    init() {
        refresh()
        // Quem volta dos Ajustes do Sistema já ativou a permissão: reavalia ao reativar o app.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func refresh() { fullDisk = FullDiskAccess.check(probes: FullDiskAccess.probes) }

    var showBanner: Bool { fullDisk == false && !dismissed }
}

struct FullDiskBanner: View {
    @ObservedObject var access: AccessModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Falta o Acesso Total ao Disco").font(.headline)
                Text("Sem ele, a Lixeira, o Mail e outros dados protegidos não aparecem na análise. Ative o CleanMac em Ajustes do Sistema e abra o app de novo.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button("Abrir Ajustes") { NSWorkspace.shared.open(FullDiskAccess.settingsURL) }
                .buttonStyle(.borderedProminent)
            Button("Agora não") { access.dismissed = true }
        }
        .padding(12)
        .background(.orange.opacity(0.12))
    }
}
