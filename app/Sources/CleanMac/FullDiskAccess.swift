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
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(Theme.amber)
            Text("Acesso Total ao Disco desligado: a análise não vê a Lixeira nem o Mail.")
                .font(.callout).foregroundStyle(Theme.ink).lineLimit(1)
                .help("Ative o CleanMac em Ajustes do Sistema, em Privacidade e Segurança, e abra o app de novo.")
            Spacer(minLength: 12)
            Button("Ativar") { NSWorkspace.shared.open(FullDiskAccess.settingsURL) }.buttonStyle(.quiet)
            Button { access.dismissed = true } label: { Image(systemName: "xmark").font(.caption) }
                .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Dispensar")
        }
        .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
        .background(Theme.amber.opacity(0.10))
        .overlay(alignment: .bottom) { Rule() }
    }
}
