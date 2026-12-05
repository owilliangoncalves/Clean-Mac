import SwiftUI
import AppKit

// MARK: - Início

struct IdleView<Options: View>: View {
    @ObservedObject var model: CleanupModel
    let title: String
    let subtitle: String
    let symbol: String?
    var glyph: String? = nil
    @ViewBuilder let options: () -> Options

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let glyph {
                    GlyphTile(name: glyph, size: 104).padding(.top, 24)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 54, weight: .light)).foregroundStyle(.secondary)
                        .padding(.top, 24)
                } else {
                    DiskRing(free: model.diskFree, total: model.diskTotal).padding(.top, 16)
                }

                VStack(spacing: 6) {
                    Text(title).font(.title2.weight(.semibold))
                    Text(subtitle).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }

                Button { Task { await model.scan() } } label: {
                    Text("Analisar").font(.headline).frame(width: 160, height: 28)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)

                if Options.self != EmptyView.self {
                    DisclosureGroup("Opções de análise") {
                        options().padding(.top, 8)
                    }
                    .frame(maxWidth: 440)
                    .padding(.bottom, 24)
                }
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
        }
    }
}

struct DiskRing: View {
    let free: Int64
    let total: Int64
    var size: CGFloat = 210

    private var used: Double { total > 0 ? Double(total - free) / Double(total) : 0 }

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: size / 15)
            Circle().trim(from: 0, to: used)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: size / 15, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(formatBytes(free)).font(.system(size: size / 7, weight: .semibold, design: .rounded))
                Text("livres de \(formatBytes(total))").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct CleanupOptionsView: View {
    @ObservedObject var store: OptionsStore

    var body: some View {
        Form {
            Picker("Downloads parados há mais de", selection: $store.options.downloadsOlderDays) {
                ForEach([7, 14, 30, 60, 90, 180], id: \.self) { Text("\($0) dias").tag($0) }
            }
            Picker("Tamanho mínimo em Downloads", selection: $store.options.downloadsMinSize) {
                ForEach(["10MB", "50MB", "100MB", "500MB", "1GB"], id: \.self) { Text($0).tag($0) }
            }
            Toggle("Incluir arquivos (Archives) do Xcode", isOn: $store.options.xcodeArchives)
            Toggle("Incluir simuladores do Xcode", isOn: $store.options.includeSimulators)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }
}

struct ReviewOptionsView: View {
    @ObservedObject var store: OptionsStore
    @State private var choosingFolder = false

    var body: some View {
        Form {
            Picker("Tamanho mínimo", selection: $store.options.largeMinSize) {
                ForEach(["100MB", "250MB", "500MB", "1GB", "2GB", "5GB"], id: \.self) { Text($0).tag($0) }
            }
            Picker("Parados há mais de", selection: $store.options.largeOlderDays) {
                ForEach([30, 90, 180, 365], id: \.self) { Text("\($0) dias").tag($0) }
            }
            Picker("Máximo de arquivos", selection: $store.options.largeLimit) {
                ForEach([25, 50, 100, 200], id: \.self) { Text("\($0)").tag($0) }
            }
            LabeledContent("Pasta") {
                HStack {
                    Text(store.options.largePath.isEmpty ? "Pasta pessoal"
                         : (store.options.largePath as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Button("Escolher…") { choosingFolder = true }
                    if !store.options.largePath.isEmpty {
                        Button("Limpar") { store.options.largePath = "" }
                    }
                }
            }
            Toggle("Incluir o backup mais recente de cada aparelho", isOn: $store.options.includeLatestBackups)
            TextField("Idiomas para manter", text: $store.options.keepLanguages, prompt: Text("pt, pt_BR"))
        }
        .formStyle(.grouped).scrollDisabled(true)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.options.largePath = url.path }
        }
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

struct ScanProgressView: View {
    @ObservedObject var model: CleanupModel

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text(formatBytes(model.foundSoFar)).font(.system(size: 36, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text("encontrados até agora · \(model.finishedCategories) de \(model.categories.count) categorias")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: Double(model.finishedCategories), total: Double(max(model.categories.count, 1)))
                .frame(maxWidth: 360)
            VStack(spacing: 6) {
                ForEach(model.categories) { cat in
                    HStack(spacing: 10) {
                        GlyphTile(name: cat.glyph, size: 24, fallbackSymbol: cat.symbol, fallbackColor: cat.color)
                        Text(cat.title)
                        Spacer()
                        switch model.scanStatus[cat] {
                        case .done(let items, let size):
                            Text(items == 0 ? "nada" : formatBytes(size)).foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        default:
                            ProgressView().controlSize(.small)
                        }
                    }
                    .font(.callout)
                }
            }
            .frame(maxWidth: 360)
        }
        .padding(32)
        .animation(.easeInOut(duration: 0.2), value: model.finishedCategories)
    }
}

// MARK: - Resultados

struct ResultsView: View {
    @ObservedObject var model: CleanupModel

    private var confirmMessage: String {
        var parts: [String] = []
        if model.hasCaution {
            parts.append("Inclui itens que alteram apps assinados. Eles podem parar de abrir e precisar ser reinstalados.")
        } else if model.permanent {
            parts.append("Os itens serão apagados de forma permanente e não passam pela Lixeira.")
        } else if model.includesTrash {
            parts.append("A Lixeira será esvaziada de forma permanente. Os demais itens vão para a Lixeira.")
        } else {
            parts.append("Os itens selecionados serão movidos para a Lixeira.")
        }
        if model.includesSystem { parts.append("Os itens do sistema são apagados permanentemente.") }
        if model.hasAdmin { parts.append("Os itens com cadeado pedem a senha de administrador.") }
        return parts.joined(separator: " ")
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(formatBytes(model.cleanableSize)).font(.system(size: 40, weight: .semibold, design: .rounded))
                Text(model.results.isEmpty ? "Nada encontrado com essas opções." : "podem ser liberados")
                    .foregroundStyle(.secondary)
                if model.lockedSize > 0 {
                    Text("+ \(formatBytes(model.lockedSize)) são somente listagem")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 28).padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.results) { r in CategoryCard(model: model, result: r) }
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }

            Divider()
            HStack {
                Button("Voltar") { model.reset() }
                Spacer()
                Toggle("Excluir permanentemente", isOn: $model.permanent)
                    .toggleStyle(.checkbox).foregroundStyle(model.permanent ? .red : .secondary)
                    .help("Apaga sem passar pela Lixeira. Não dá para desfazer.")
                Button {
                    model.confirming = true
                } label: {
                    Text(model.selectedSize > 0 ? "Limpar \(formatBytes(model.selectedSize))" : "Limpar")
                        .frame(minWidth: 130)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.selectedPaths.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .confirmationDialog("Limpar \(formatBytes(model.selectedSize))?", isPresented: $model.confirming, titleVisibility: .visible) {
            if model.hasCaution || model.permanent {
                Button("Limpar mesmo assim", role: .destructive) { Task { await model.clean() } }
            } else {
                Button("Limpar") { Task { await model.clean() } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }
}

struct CheckBox: View {
    let state: CheckState
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: state == .on ? "checkmark.square.fill" : state == .mixed ? "minus.square.fill" : "square")
                .font(.title3)
                .foregroundStyle(state == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35)
    }
}

struct CategoryCard: View {
    @ObservedObject var model: CleanupModel
    let result: CategoryResult

    private var cat: Category { result.category }
    private var expanded: Bool { model.expanded.contains(cat) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                GlyphTile(name: cat.glyph, size: 38, fallbackSymbol: cat.symbol, fallbackColor: cat.color)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cat.title).font(.headline)
                        badge
                    }
                    Text(cat.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(formatBytes(result.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Button { withAnimation { model.toggleExpanded(cat) } } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(.secondary).frame(width: 18)
                }
                .buttonStyle(.plain).help("Ver arquivos")
                CheckBox(state: model.state(of: result), enabled: model.canSelect(result)) { model.toggle(result) }
            }
            .padding(12)

            if expanded {
                Divider().padding(.horizontal, 12)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(result.items) { item in ItemRow(model: model, category: cat, item: item) }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 240)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var badge: some View {
        switch cat.badge {
        case .review:
            tag("Revisar", .orange)
        case .caution:
            tag(cat.listingOnly ? "Somente listagem" : "Cuidado", cat.listingOnly ? .gray : .red)
        case nil:
            EmptyView()
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct ItemRow: View {
    @ObservedObject var model: CleanupModel
    let category: Category
    let item: ScanItem

    var body: some View {
        let selectable = model.isSelectable(item, in: category)
        HStack(spacing: 8) {
            if !category.listingOnly {
                CheckBox(state: model.selectedPaths.contains(item.path) ? .on : .off, enabled: selectable) {
                    model.toggle(item)
                }
            }
            if item.needsRoot { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary).help("Exige administrador") }
            Text((item.path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle)
                .help(item.note.map { "\($0)\n\(item.path)" } ?? item.path)
            Spacer()
            Text(formatBytes(item.size)).monospacedDigit()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.plain).help("Mostrar no Finder")
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Fim

struct DoneView: View {
    @ObservedObject var model: CleanupModel
    let summary: CleanSummary
    @State private var showFailures = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: summary.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(summary.failed.isEmpty ? .green : .orange)
            Text("\(formatBytes(summary.freed)) liberados").font(.system(size: 30, weight: .semibold, design: .rounded))
            Text("Agora você tem \(formatBytes(model.diskFree)) livres.").foregroundStyle(.secondary)

            if summary.skippedRoot > 0 {
                Text(summary.adminCancelled
                     ? "A autorização foi cancelada: \(summary.skippedRoot) itens de administrador não foram removidos."
                     : "\(summary.skippedRoot) itens exigem permissão de administrador e foram ignorados.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if !summary.failed.isEmpty {
                DisclosureGroup(isExpanded: $showFailures) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(summary.failed) { f in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text((f.path as NSString).abbreviatingWithTildeInPath)
                                        .lineLimit(1).truncationMode(.middle)
                                    Text(f.error ?? "Erro desconhecido").foregroundStyle(.secondary)
                                }
                                .font(.caption)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }
                    .frame(maxHeight: 130)
                } label: {
                    Text("\(summary.failed.count) itens não puderam ser removidos").foregroundStyle(.orange)
                }
                .frame(maxWidth: 440)
            }

            Button("Concluir") { model.reset() }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12)
                .keyboardShortcut(.defaultAction)
        }
        .padding()
    }
}

struct FailedView: View {
    @ObservedObject var model: CleanupModel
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
