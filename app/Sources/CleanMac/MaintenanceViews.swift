import SwiftUI

struct MaintenanceView: View {
    @ObservedObject var model: MaintenanceModel

    var body: some View {
        Group {
            if model.loading && model.tasks.isEmpty {
                BusyView(title: "Carregando tarefas…", subtitle: "")
            } else if let error = model.loadError, model.tasks.isEmpty {
                ContentUnavailableView("Não foi possível listar as tarefas", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        Text("Cada tarefa pede a senha de administrador e só roda quando você clicar em Executar.")
                            .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 4)
                        ForEach(model.tasks) { task in TaskCard(model: model, task: task) }
                    }
                    .padding(24)
                }
            }
        }
        .task { if model.tasks.isEmpty { await model.load() } }
        .confirmationDialog(model.pending.map { MaintenanceInfo.of($0).title } ?? "",
                            isPresented: Binding(get: { model.pending != nil }, set: { if !$0 { model.pending = nil } }),
                            titleVisibility: .visible) {
            Button("Executar", role: .destructive) {
                if let task = model.pending { Task { await model.run(task) } }
                model.pending = nil
            }
            Button("Cancelar", role: .cancel) { model.pending = nil }
        } message: {
            Text(model.pending.flatMap { MaintenanceInfo.of($0).warning } ?? "")
        }
    }
}

struct TaskCard: View {
    @ObservedObject var model: MaintenanceModel
    let task: MaintenanceTask
    @State private var showSteps = false

    private var info: MaintenanceInfo { MaintenanceInfo.of(task) }
    private var running: Bool { if case .running = model.state(task) { return true } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: info.symbol).font(.title3).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(info.title).font(.headline)
                        if task.needsRoot {
                            Text("Administrador").font(.caption2.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(.orange.opacity(0.18), in: Capsule()).foregroundStyle(.orange)
                        }
                    }
                    Text(info.detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if task.id == "purgeable" {
                    Picker("Até", selection: $model.purgeSize) {
                        ForEach(MaintenanceModel.purgeSizes, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(width: 100).disabled(running)
                }
                if running {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Executar") { model.request(task) }
                        .buttonStyle(.bordered).disabled(model.isRunning)
                }
            }
            .padding(12)
            result
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var result: some View {
        switch model.state(task) {
        case .idle, .running:
            EmptyView()
        case .failed(let message):
            Divider().padding(.horizontal, 12)
            Label(message, systemImage: "xmark.octagon.fill").font(.callout).foregroundStyle(.red).padding(12)
        case .done(let outcome):
            Divider().padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation { showSteps.toggle() } } label: {
                    HStack {
                        Label(outcome.ok ? "Concluído" : "Terminou com problemas",
                              systemImage: outcome.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(outcome.ok ? .green : .orange)
                        Image(systemName: "chevron.right").rotationEffect(.degrees(showSteps ? 90 : 0)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                if showSteps {
                    ForEach(outcome.steps) { step in
                        VStack(alignment: .leading, spacing: 1) {
                            Label(step.command, systemImage: step.ok ? "checkmark" : "xmark")
                                .font(.caption.monospaced()).foregroundStyle(step.ok ? Color.secondary : Color.red)
                            if let error = step.error {
                                Text(error).font(.caption).foregroundStyle(.secondary).padding(.leading, 20)
                            }
                        }
                    }
                    if let snapshots = outcome.snapshots, !snapshots.isEmpty {
                        Text("Snapshots antes da limpeza:").font(.caption.weight(.medium)).padding(.top, 4)
                        ForEach(snapshots, id: \.self) { Text($0).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    }
                }
            }
            .padding(12)
        }
    }
}
