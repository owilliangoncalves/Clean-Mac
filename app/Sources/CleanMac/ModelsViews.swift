import SwiftUI
import AppKit

struct ModelsView: View {
    @ObservedObject var model: ModelsModel

    private var confirmMessage: String {
        model.permanent
            ? "Os modelos serão apagados de forma permanente. Você precisará baixá-los de novo para usar."
            : "Os modelos serão movidos para a Lixeira. Para usá-los depois, será preciso baixar de novo."
    }

    var body: some View {
        VStack(spacing: 0) {
            switch model.phase {
            case .loading:
                BusyView(title: "Procurando modelos locais…", subtitle: "Ollama, LM Studio e Hugging Face.")
            case .removing:
                BusyView(title: "Removendo modelos…", subtitle: model.permanent ? "Apagando permanentemente." : "Movendo para a Lixeira.")
            case .failed(let message):
                ContentUnavailableView("Não foi possível listar os modelos", systemImage: "exclamationmark.triangle",
                                       description: Text(message))
            case .ready:
                if model.models.isEmpty && model.lastResult == nil {
                    ContentUnavailableView("Nenhum modelo local", systemImage: "cpu",
                                           description: Text("Não há modelos do Ollama, LM Studio ou Hugging Face neste Mac."))
                } else {
                    content
                }
            }
        }
        .task { if model.models.isEmpty { await model.load() } }
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(formatBytes(model.totalSize)).font(.plate(40)).foregroundStyle(Theme.ink)
                Text("\(model.models.count) modelos no disco").foregroundStyle(Theme.muted)
            }
            .padding(.top, 24).padding(.bottom, 12)

            if let result = model.lastResult { banner(result) }

            List {
                ForEach(ModelOrigin.allCases.filter { !model.models(of: $0).isEmpty }) { origin in
                    Section {
                        ForEach(model.models(of: origin)) { m in row(m) }
                    } header: {
                        HStack(spacing: 8) {
                            CheckBox(state: model.state(of: origin), enabled: true) { model.toggle(origin) }
                            HStack(spacing: 8) {
                                GlyphTile(name: origin.glyph, size: 26, fallbackSymbol: origin.symbol)
                                Text(origin.rawValue).font(.headline)
                            }
                            Spacer()
                            Text(formatBytes(model.models(of: origin).reduce(0) { $0 + $1.size }))
                                .font(.callout.monospacedDigit()).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden).background(Theme.ground)

            Rule()
            HStack {
                Button("Atualizar") { Task { await model.load() } }.buttonStyle(.quiet)
                Spacer()
                Toggle("Excluir permanentemente", isOn: $model.permanent)
                    .toggleStyle(.checkbox).foregroundStyle(model.permanent ? Theme.red : Theme.muted)
                Button {
                    model.confirming = true
                } label: {
                    Text(model.selectedSize > 0 ? "Remover \(formatBytes(model.selectedSize))" : "Remover").frame(minWidth: 130)
                }
                .buttonStyle(.primary)
                .disabled(model.selected.isEmpty)
            }
            .padding(16)
        }
        .confirmationDialog("Remover \(model.selectedModels.count) modelos (\(formatBytes(model.selectedSize)))?",
                            isPresented: $model.confirming, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await model.remove() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private func row(_ m: LocalModel) -> some View {
        HStack(spacing: 10) {
            CheckBox(state: model.selected.contains(m.id) ? .on : .off, enabled: true) { model.toggle(m) }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.body).lineLimit(1).truncationMode(.middle)
                Text((m.id as NSString).abbreviatingWithTildeInPath)
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            .help(m.item.note ?? m.id)
            Spacer()
            Text(formatBytes(m.size)).font(.callout.monospacedDigit()).foregroundStyle(Theme.muted)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: m.id)])
            } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Mostrar no Finder")
        }
        .padding(.vertical, 2)
    }

    private func banner(_ r: ModelRemovalSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: r.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(r.failures.isEmpty ? Theme.accent : Theme.amber)
                Text("\(formatBytes(r.freed)) liberados").font(.headline)
                Spacer()
                Button { model.lastResult = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
            }
            ForEach(r.failures) { f in
                Text("\(f.name): \(f.message)").font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
            }
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.container))
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}
