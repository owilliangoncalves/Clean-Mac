import SwiftUI
import AppKit

struct AppsSectionView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case installed = "Instalados", leftovers = "Sobras"
        var id: String { rawValue }
    }

    @ObservedObject var apps: AppsModel
    @ObservedObject var leftovers: CleanupModel
    @State private var tab: Tab = .installed
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 220).padding(12)
            Divider()
            switch tab {
            case .installed:
                InstalledAppsView(model: apps)
            case .leftovers:
                CleanupFlowView(model: leftovers, title: "Sobras de apps removidos",
                                subtitle: "Dados que ficaram para trás depois que um app foi apagado. A detecção é uma estimativa: confira a lista antes de limpar.",
                                symbol: Category.leftovers.symbol, glyph: "leftovers") { EmptyView() }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .background(Color.accentColor.opacity(0.08)).padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let app = urls.first(where: { $0.pathExtension == "app" }) else { return false }
            apps.uninstall(path: app.path)
            return true
        } isTargeted: { dropTargeted = $0 }
        .sheet(item: $apps.target) { target in
            UninstallSheet(target: target) { Task { await apps.load() } }
        }
    }
}

// MARK: - Instalados

struct InstalledAppsView: View {
    @ObservedObject var model: AppsModel

    private var summary: String {
        let list = model.visible
        return "\(list.count) apps · \(formatBytes(list.reduce(0) { $0 + $1.size }))"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker("Ordenar por", selection: $model.sort) {
                    ForEach(AppsModel.Sort.allCases) { Text($0.rawValue).tag($0) }
                }
                .frame(width: 190)
                Toggle("Sem uso há mais de", isOn: $model.unusedOnly).toggleStyle(.checkbox)
                Picker("", selection: $model.unusedDays) {
                    ForEach([30, 90, 180, 365], id: \.self) { Text("\($0) dias").tag($0) }
                }
                .labelsHidden().frame(width: 100).disabled(!model.unusedOnly)
                Spacer()
                Text(summary).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()

            if model.loading && model.apps.isEmpty {
                BusyView(title: "Lendo seus aplicativos…", subtitle: "Isso leva alguns segundos.")
            } else if let error = model.error, model.apps.isEmpty {
                ContentUnavailableView("Não foi possível listar os apps", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if model.visible.isEmpty {
                ContentUnavailableView.search(text: model.search)
            } else {
                List(model.visible) { app in
                    AppRow(app: app, unusedDays: model.unusedDays) { model.uninstall(path: app.path) }
                }
                .listStyle(.inset).scrollContentBackground(.hidden).background(Theme.ground)
            }
        }
        .searchable(text: $model.search, prompt: "Buscar apps")
        .task { if model.apps.isEmpty { await model.load() } }
    }
}

struct AppRow: View {
    let app: AppInfo
    let unusedDays: Int
    let uninstall: () -> Void
    @State private var hovering = false

    private var usage: String {
        guard let date = app.lastUsedDate else { return "Uso desconhecido" }
        return "Usado \(date.formatted(.relative(presentation: .named)))"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    if let v = app.version, !v.isEmpty { Text("v\(v)") }
                    Text(usage).foregroundStyle(app.isUnused(days: unusedDays) ? Theme.amber : Theme.muted)
                }
                .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if hovering { Button("Desinstalar…", action: uninstall).buttonStyle(.quiet) }
            Text(formatBytes(app.size)).font(.plate(15)).foregroundStyle(Theme.ink)
                .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .overlay(alignment: .bottom) { Rule() }
        .contextMenu {
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
            Button("Desinstalar…", action: uninstall)
        }
    }
}

// MARK: - Desinstalar

struct UninstallSheet: View {
    @StateObject private var model: UninstallModel
    let onFinished: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingPermanent = false

    init(target: UninstallTarget, onFinished: @escaping () -> Void) {
        _model = StateObject(wrappedValue: UninstallModel(target: target))
        self.onFinished = onFinished
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: model.target.id)).resizable().frame(width: 44, height: 44)
                VStack(alignment: .leading) {
                    Text("Desinstalar \(model.target.name)").font(.title3.weight(.semibold))
                    Text("O app e os arquivos relacionados abaixo.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(20)
            Divider()
            content
        }
        .frame(width: 560, height: 480)
        .interactiveDismissDisabled({ if case .working = model.state { return true } else { return false } }())
        .task { await model.load() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            BusyView(title: "Procurando arquivos relacionados…", subtitle: "").frame(maxHeight: .infinity)
        case .working:
            BusyView(title: "Removendo…", subtitle: model.permanent ? "Apagando permanentemente." : "Movendo para a Lixeira.")
                .frame(maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundStyle(Theme.amber)
                Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 24)
                Button("Fechar") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done(let summary):
            doneView(summary)
        case .ready:
            readyView
        }
    }

    private var readyView: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 6) {
                    if let app = model.appItem { row(app, locked: true) }
                    ForEach(model.related) { row($0, locked: false) }
                    if model.related.isEmpty {
                        Text("Nenhum arquivo relacionado encontrado.").font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                    }
                }
                .padding(16)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Encerrar o app antes de remover", isOn: $model.quit).toggleStyle(.checkbox)
                Toggle("Excluir permanentemente (sem Lixeira)", isOn: $model.permanent).toggleStyle(.checkbox)
                    .foregroundStyle(model.permanent ? .red : .primary)
                HStack {
                    Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Desinstalar · \(formatBytes(model.selectedSize))") {
                        if model.permanent { confirmingPermanent = true } else { run() }
                    }
                    .buttonStyle(.primary).tint(Theme.red)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .confirmationDialog("Apagar \(model.target.name) permanentemente?", isPresented: $confirmingPermanent,
                            titleVisibility: .visible) {
            Button("Apagar permanentemente", role: .destructive) { run() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os arquivos não passam pela Lixeira e não podem ser recuperados.")
        }
    }

    private func run() { Task { await model.uninstall() } }

    private func row(_ item: ScanItem, locked: Bool) -> some View {
        HStack(spacing: 8) {
            if locked {
                CheckBox(state: .on, enabled: false) {}
            } else {
                CheckBox(state: model.selected.contains(item.path) ? .on : .off, enabled: model.isSelectable(item)) {
                    model.toggle(item)
                }
            }
            if item.needsRoot { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary).help("Exige administrador") }
            Text((item.path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle).help(item.path)
            Spacer()
            Text(formatBytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private func doneView(_ summary: CleanSummary) -> some View {
        VStack(spacing: 12) {
            Image(systemName: summary.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 52)).foregroundStyle(summary.failed.isEmpty ? Theme.accent : Theme.amber)
            Text("\(formatBytes(summary.freed)) liberados").font(.plate(32)).foregroundStyle(Theme.ink)
            if summary.skippedRoot > 0 {
                Text("\(summary.skippedRoot) itens exigem administrador e foram ignorados.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !summary.failed.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(summary.failed) { f in
                            VStack(alignment: .leading, spacing: 1) {
                                Text((f.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                                Text(f.error ?? "Erro desconhecido").foregroundStyle(.secondary)
                            }
                            .font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110).padding(.horizontal, 24)
            }
            Button("Concluir") { onFinished(); dismiss() }
                .buttonStyle(.primary).keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
