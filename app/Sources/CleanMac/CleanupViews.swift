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
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                if let glyph {
                    GlyphTile(name: glyph, size: 72)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 40, weight: .light)).foregroundStyle(Theme.muted)
                }

                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(title).font(.heading(30)).foregroundStyle(Theme.ink)
                    Text(subtitle).foregroundStyle(Theme.muted)
                }

                if glyph == nil && symbol == nil {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        DiskPlate(free: model.diskFree, total: model.diskTotal, height: 32)
                        Text("\(formatBytes(model.diskFree)) livres de \(formatBytes(model.diskTotal))")
                            .font(.callout).foregroundStyle(Theme.muted).monospacedDigit()
                    }
                }

                Button { Task { await model.scan() } } label: { Text("Analisar") }
                    .buttonStyle(.primary).keyboardShortcut(.defaultAction)

                if Options.self != EmptyView.self {
                    DisclosureGroup("Opções de análise") {
                        options().padding(.top, Theme.Space.s)
                    }
                    .foregroundStyle(Theme.ink)
                }
            }
            .padding(Theme.Space.xxl)
            .frame(maxWidth: 560, alignment: .leading)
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
        VStack(spacing: Theme.Space.l) {
            ProgressView().controlSize(.large)
            Text(title).font(.heading(22)).foregroundStyle(Theme.ink)
            Text(subtitle).foregroundStyle(Theme.muted)
        }
    }
}

/// Barra fina de progresso, no verdigris.
struct HairlineProgress: View {
    let value: Double
    let total: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.rule)
                Rectangle().fill(Theme.accent).frame(width: geo.size.width * min(max(value / max(total, 1), 0), 1))
            }
        }
        .frame(height: 2)
    }
}

struct ScanProgressView: View {
    @ObservedObject var model: CleanupModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(formatBytes(model.foundSoFar)).font(.plate(40)).foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
                Text("encontrados até agora, \(model.finishedCategories) de \(model.categories.count) áreas analisadas")
                    .foregroundStyle(Theme.muted).monospacedDigit()
            }
            HairlineProgress(value: Double(model.finishedCategories), total: Double(model.categories.count))
            VStack(spacing: 0) {
                ForEach(model.categories) { cat in
                    HStack(spacing: Theme.Space.m) {
                        GlyphTile(name: cat.glyph, size: 26, fallbackSymbol: cat.symbol, fallbackColor: cat.color)
                        Text(cat.title).foregroundStyle(Theme.ink)
                        Spacer()
                        switch model.scanStatus[cat] {
                        case .done(let items, let size):
                            Text(items == 0 ? "nada" : formatBytes(size)).foregroundStyle(Theme.muted).monospacedDigit()
                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                                .frame(width: 16)
                        default:
                            ProgressView().controlSize(.small).frame(width: 16)
                        }
                    }
                    .font(.callout)
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rule() }
                }
            }
        }
        .padding(Theme.Space.xxl)
        .frame(maxWidth: 560)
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
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(formatBytes(model.cleanableSize)).font(.plate(40)).foregroundStyle(Theme.ink)
                Text(model.results.isEmpty ? "Nada encontrado com essas opções." : "podem ser liberados")
                    .foregroundStyle(Theme.muted)
                if model.lockedSize > 0 {
                    Text("+ \(formatBytes(model.lockedSize)) só listados, que o CleanMac não remove")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.xxl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.l)

            ScrollView {
                VStack(spacing: 0) {
                    Rule()
                    ForEach(model.results) { r in CategoryCard(model: model, result: r) }
                }
                .padding(.horizontal, Theme.Space.xxl).padding(.bottom, Theme.Space.l)
            }

            Rule()
            HStack(spacing: Theme.Space.l) {
                Button("Voltar") { model.reset() }.buttonStyle(.quiet)
                Spacer()
                Toggle("Excluir permanentemente", isOn: $model.permanent)
                    .toggleStyle(.checkbox).foregroundStyle(model.permanent ? Theme.red : Theme.muted)
                    .help("Apaga sem passar pela Lixeira. Não dá para desfazer.")
                Button {
                    model.confirming = true
                } label: {
                    Text(model.selectedSize > 0 ? "Limpar \(formatBytes(model.selectedSize))" : "Limpar")
                        .frame(minWidth: 110)
                }
                .buttonStyle(.primary)
                .disabled(model.selectedPaths.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(Theme.Space.l)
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
                .foregroundStyle(state == .off ? Theme.muted : Theme.accent)
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35)
    }
}

struct CategoryCard: View {
    @ObservedObject var model: CleanupModel
    let result: CategoryResult
    @State private var hovering = false

    private var cat: Category { result.category }
    private var expanded: Bool { model.expanded.contains(cat) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.l) {
                CheckBox(state: model.state(of: result), enabled: model.canSelect(result)) { model.toggle(result) }
                GlyphTile(name: cat.glyph, size: 40, fallbackSymbol: cat.symbol, fallbackColor: cat.color)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cat.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        badge
                    }
                    Text(cat.detail).font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer()
                Text(formatBytes(result.size)).font(.plate(17)).foregroundStyle(Theme.ink)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 14)
            }
            .padding(.vertical, Theme.Space.m).padding(.horizontal, Theme.Space.xs)
            .background(hovering ? Theme.surface : .clear)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.18)) { model.toggleExpanded(cat) } }
            .onHover { hovering = $0 }
            .help("Ver arquivos")

            if expanded {
                ScrollView {
                    LazyVStack(spacing: Theme.Space.xs) {
                        ForEach(result.items) { item in ItemRow(model: model, category: cat, item: item) }
                    }
                    .padding(.vertical, Theme.Space.s).padding(.leading, 58).padding(.trailing, Theme.Space.s)
                }
                .frame(maxHeight: 240)
                .background(Theme.surface.opacity(0.6))
            }
        }
        .overlay(alignment: .bottom) { Rule() }
    }

    @ViewBuilder private var badge: some View {
        switch cat.badge {
        case .review: RiskTag(text: "Revisar", color: Theme.amber)
        case .caution: RiskTag(text: "Cuidado", color: Theme.red)
        case nil: EmptyView()
        }
    }
}

struct ItemRow: View {
    @ObservedObject var model: CleanupModel
    let category: Category
    let item: ScanItem

    var body: some View {
        let selectable = model.isSelectable(item, in: category)
        HStack(spacing: 8) {
            CheckBox(state: model.selectedPaths.contains(item.path) ? .on : .off, enabled: selectable) {
                model.toggle(item)
            }
            if item.needsRoot { Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.muted).help("Exige administrador") }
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
        .font(.caption).foregroundStyle(Theme.muted)
    }
}

// MARK: - Fim

struct DoneView: View {
    @ObservedObject var model: CleanupModel
    let summary: CleanSummary
    @State private var showFailures = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: summary.failed.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(summary.failed.isEmpty ? Theme.accent : Theme.amber)
            Text("\(formatBytes(summary.freed)) liberados").font(.plate(40)).foregroundStyle(Theme.ink)
            Text("Agora você tem \(formatBytes(model.diskFree)) livres.").foregroundStyle(Theme.muted)

            if summary.skippedRoot > 0 {
                Text(summary.adminCancelled
                     ? "A autorização foi cancelada: \(summary.skippedRoot) itens de administrador não foram removidos."
                     : "\(summary.skippedRoot) itens exigem permissão de administrador e foram ignorados.")
                    .font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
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
                    Text("\(summary.failed.count) itens não puderam ser removidos").foregroundStyle(Theme.amber)
                }
                .frame(maxWidth: 440)
            }

            Button("Concluir") { model.reset() }
                .buttonStyle(.primary).padding(.top, 12)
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
            Image(systemName: "exclamationmark.triangle").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.amber)
            Text("Algo deu errado").font(.heading(24)).foregroundStyle(Theme.ink)
            Text(message).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Voltar") { model.reset() }.buttonStyle(.quiet)
        }
        .padding()
    }
}
