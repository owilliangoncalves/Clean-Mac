import SwiftUI
import AppKit

struct ProtectionView: View {
    @ObservedObject var model: ProtectionModel
    let onUninstalled: () -> Void
    @State private var uninstalling: UninstallTarget?

    var body: some View {
        VStack(spacing: 0) {
            switch model.phase {
            case .idle: intro
            case .scanning: BusyView(title: "Verificando…", subtitle: model.deep ? "Conferindo as assinaturas dos apps." : "Procurando itens suspeitos.")
            case .failed(let msg): ContentUnavailableView("Não foi possível verificar", systemImage: "exclamationmark.triangle", description: Text(msg))
            case .done: report
            }
        }
        .sheet(item: $uninstalling) { target in
            UninstallSheet(target: target) { onUninstalled(); Task { await model.scan() } }
        }
    }

    private var intro: some View {
        VStack(spacing: 18) {
            GlyphTile(name: "quarantine", size: 104, fallbackSymbol: "checkmark.shield")
            Text("Procure itens suspeitos").font(.heading(28)).foregroundStyle(Theme.ink)
            Text("Procura apps de adware conhecidos, itens de login suspeitos e extensões de navegador quebradas.\nIsto não é um antivírus: um relatório limpo não prova que o Mac está livre de malware.")
                .foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 440)
            Toggle("Verificação profunda (assinatura dos apps)", isOn: $model.deep).toggleStyle(.checkbox)
            Button { Task { await model.scan() } } label: { Text("Analisar") }
                .buttonStyle(.primary).keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(32)
    }

    private var report: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                if model.findings.isEmpty {
                    Image(systemName: "checkmark.shield").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.accent)
                    Text("Nenhum achado").font(.heading(28)).foregroundStyle(Theme.ink)
                } else {
                    Text("\(model.findings.count) \(model.findings.count == 1 ? "achado" : "achados")")
                        .font(.plate(40)).foregroundStyle(Theme.ink)
                    Text("\(model.count("high")) alta · \(model.count("medium")) média · \(model.count("low")) baixa")
                        .foregroundStyle(.secondary)
                }
                if let at = model.checkedAt { Text("Verificado \(at.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.tertiary) }
            }
            .padding(.top, 24).padding(.bottom, 12)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.findings) { f in FindingCard(finding: f) { uninstalling = UninstallTarget(id: f.path) } }
                    ForEach(model.warnings, id: \.self) {
                        Label($0, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }
            Divider()
            HStack {
                Toggle("Verificação profunda", isOn: $model.deep).toggleStyle(.checkbox)
                Spacer()
                Button("Verificar de novo") { Task { await model.scan() } }.controlSize(.large)
            }
            .padding(16)
        }
    }
}

struct FindingCard: View {
    let finding: ProtectFinding
    let uninstall: () -> Void

    private var color: Color {
        switch finding.severity { case "high": return Theme.red; case "medium": return Theme.amber; default: return Theme.muted }
    }
    private var severity: String {
        switch finding.severity { case "high": return "Alta"; case "medium": return "Média"; default: return "Baixa" }
    }
    private var kind: String {
        switch finding.kind {
        case "application": return "Aplicativo suspeito"
        case "launch-item": return "Item de login"
        case "native-messaging": return "Extensão de navegador"
        case "signature": return "Assinatura de código"
        default: return finding.kind
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RiskTag(text: severity, color: color)
                Text(kind).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
            }
            Text((finding.path as NSString).abbreviatingWithTildeInPath).font(.callout)
                .lineLimit(1).truncationMode(.middle).help(finding.path)
            Text(finding.note).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: finding.path)]) }
                if finding.path.hasSuffix(".app") { Button("Desinstalar…", action: uninstall) }
                if finding.kind == "launch-item" {
                    Button("Abrir Itens de Login") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.container))
    }
}
