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
            Image(systemName: "checkmark.shield").font(.system(size: 54, weight: .light)).foregroundStyle(.secondary)
            Text("Procure itens suspeitos").font(.title2.weight(.semibold))
            Text("Procura apps de adware conhecidos, itens de login suspeitos e extensões de navegador quebradas.\nIsto não é um antivírus: um relatório limpo não prova que o Mac está livre de malware.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            Toggle("Verificação profunda (assinatura dos apps)", isOn: $model.deep).toggleStyle(.checkbox)
            Button { Task { await model.scan() } } label: { Text("Verificar").font(.headline).frame(width: 160, height: 28) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(32)
    }

    private var report: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                if model.findings.isEmpty {
                    Image(systemName: "checkmark.shield.fill").font(.system(size: 44)).foregroundStyle(.green)
                    Text("Nenhum achado").font(.title2.weight(.semibold))
                } else {
                    Text("\(model.findings.count) \(model.findings.count == 1 ? "achado" : "achados")")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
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
        switch finding.severity { case "high": return .red; case "medium": return .orange; default: return .yellow }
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
                Text(severity).font(.caption2.weight(.semibold)).padding(.horizontal, 7).padding(.vertical, 2)
                    .background(color.opacity(0.2), in: Capsule()).foregroundStyle(color)
                Text(kind).font(.headline)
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
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
