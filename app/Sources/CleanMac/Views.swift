import SwiftUI

struct ContentView: View {
    @StateObject private var model = CleanerModel()

    var body: some View {
        ZStack {
            switch model.phase {
            case .idle: IdleView(model: model)
            case .scanning: BusyView(title: "Analisando seu Mac…", subtitle: "Isso leva alguns segundos.")
            case .results: ResultsView(model: model)
            case .cleaning: BusyView(title: "Limpando…", subtitle: "Movendo arquivos para a Lixeira.")
            case .done(let freed): DoneView(model: model, freed: freed)
            case .failed(let msg): FailedView(model: model, message: msg)
            }
        }
        .frame(minWidth: 620, minHeight: 520)
        .background(.background)
        .animation(.easeInOut(duration: 0.25), value: String(describing: model.phase))
    }
}

// MARK: - Início

struct IdleView: View {
    @ObservedObject var model: CleanerModel
    private var used: Double {
        model.diskTotal > 0 ? Double(model.diskTotal - model.diskFree) / Double(model.diskTotal) : 0
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 14)
                Circle().trim(from: 0, to: used)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(formatBytes(model.diskFree)).font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("livres de \(formatBytes(model.diskTotal))").font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(width: 210, height: 210)

            VStack(spacing: 6) {
                Text("Libere espaço com segurança").font(.title2.weight(.semibold))
                Text("Os arquivos vão para a Lixeira, então você pode desfazer.")
                    .foregroundStyle(.secondary)
            }

            Button { Task { await model.scan() } } label: {
                Text("Analisar").font(.headline).frame(width: 160, height: 28)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            Spacer()
        }
        .padding(32)
    }
}

// MARK: - Carregando

struct BusyView: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(title).font(.title3.weight(.semibold))
            Text(subtitle).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Resultados

struct ResultsView: View {
    @ObservedObject var model: CleanerModel

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(formatBytes(model.totalSize)).font(.system(size: 40, weight: .semibold, design: .rounded))
                Text(model.results.isEmpty ? "Seu Mac já está limpo." : "podem ser liberados")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 28).padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.results) { r in
                        CategoryCard(result: r, isOn: model.selected.contains(r.category),
                                     expanded: model.expanded.contains(r.category),
                                     toggle: { model.toggle(r.category) },
                                     expand: { model.toggleExpanded(r.category) })
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }

            Divider()
            HStack {
                Button("Voltar") { model.reset() }
                Spacer()
                Button {
                    model.confirming = true
                } label: {
                    Text(model.selectedSize > 0 ? "Limpar \(formatBytes(model.selectedSize))" : "Limpar")
                        .frame(minWidth: 130)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.selected.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .confirmationDialog("Limpar \(formatBytes(model.selectedSize))?", isPresented: $model.confirming, titleVisibility: .visible) {
            Button("Limpar") { Task { await model.clean() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(model.selected.contains(.trash)
                 ? "A Lixeira será esvaziada de forma permanente. Os demais itens vão para a Lixeira."
                 : "Os itens selecionados serão movidos para a Lixeira.")
        }
    }
}

struct CategoryCard: View {
    let result: CategoryResult
    let isOn: Bool
    let expanded: Bool
    let toggle: () -> Void
    let expand: () -> Void

    private var cat: Category { result.category }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: cat.symbol)
                    .font(.title3).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(cat.color.gradient, in: RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cat.title).font(.headline)
                        if cat.needsReview {
                            Text("Revisar").font(.caption2.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }
                    Text(cat.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(formatBytes(result.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Button { withAnimation { expand() } } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(.secondary).frame(width: 18)
                }
                .buttonStyle(.plain).help("Ver arquivos")
                Toggle("", isOn: Binding(get: { isOn }, set: { _ in toggle() }))
                    .toggleStyle(.checkbox).labelsHidden()
            }
            .padding(12)

            if expanded {
                Divider().padding(.horizontal, 12)
                VStack(spacing: 6) {
                    ForEach(result.items.prefix(8)) { item in
                        HStack {
                            Text((item.path as NSString).abbreviatingWithTildeInPath)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(formatBytes(item.size)).monospacedDigit()
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    if result.items.count > 8 {
                        Text("+ \(result.items.count - 8) itens").font(.caption).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Fim

struct DoneView: View {
    @ObservedObject var model: CleanerModel
    let freed: Int64
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green)
            Text("\(formatBytes(freed)) liberados").font(.system(size: 30, weight: .semibold, design: .rounded))
            Text("Agora você tem \(formatBytes(model.diskFree)) livres.").foregroundStyle(.secondary)
            Button("Concluir") { model.reset() }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12)
                .keyboardShortcut(.defaultAction)
        }
    }
}

struct FailedView: View {
    @ObservedObject var model: CleanerModel
    let message: String
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 48)).foregroundStyle(.orange)
            Text("Algo deu errado").font(.title3.weight(.semibold))
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Voltar") { model.reset() }.controlSize(.large)
        }
        .padding()
    }
}
