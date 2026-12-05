import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview, cleanup, review, apps, models, maintenance, protection
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Resumo"
        case .cleanup: return "Limpeza"
        case .review: return "Revisar"
        case .apps: return "Aplicativos"
        case .models: return "Modelos de IA"
        case .maintenance: return "Manutenção"
        case .protection: return "Proteção"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "chart.pie"
        case .cleanup: return "sparkles"
        case .review: return "magnifyingglass"
        case .apps: return "square.grid.2x2"
        case .models: return "cpu"
        case .maintenance: return "wrench.and.screwdriver"
        case .protection: return "checkmark.shield"
        }
    }

    /// Ícone em gravura da seção (app/icon/glyphs); reaproveita o de uma categoria quando o tema é o mesmo.
    var glyph: String {
        switch self {
        case .overview: return "overview"
        case .cleanup: return "broom"
        case .review: return "spotlight"
        case .apps: return "apps"
        case .models: return "models"
        case .maintenance: return "maintenance"
        case .protection: return "quarantine"
        }
    }

    var summary: String {
        switch self {
        case .overview, .cleanup: return ""
        case .review: return "Arquivos grandes, backups do iPhone e idiomas não usados."
        case .apps: return "Desinstale apps com todos os arquivos relacionados e ache sobras."
        case .models: return "Gerencie modelos do Ollama, LM Studio e Hugging Face."
        case .maintenance: return "DNS, Spotlight, RAM e snapshots do APFS."
        case .protection: return "Procure adware e itens de login suspeitos."
        }
    }
}

struct ContentView: View {
    @StateObject private var store: OptionsStore
    @StateObject private var cleanup: CleanupModel
    @StateObject private var review: CleanupModel
    @StateObject private var leftovers: CleanupModel
    @StateObject private var apps = AppsModel()
    @StateObject private var models = ModelsModel()
    @StateObject private var maintenance = MaintenanceModel()
    @StateObject private var protection = ProtectionModel()
    @StateObject private var access = AccessModel()
    @State private var section: AppSection? = .overview

    init() {
        let store = OptionsStore()
        _store = StateObject(wrappedValue: store)
        _cleanup = StateObject(wrappedValue: CleanupModel(categories: Category.cleanup, store: store))
        _review = StateObject(wrappedValue: CleanupModel(categories: Category.review, store: store))
        _leftovers = StateObject(wrappedValue: CleanupModel(categories: Category.apps, store: store))
    }

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { s in
                Label {
                    Text(s.title)
                } icon: {
                    GlyphTile(name: s.glyph, size: 22, fallbackSymbol: s.symbol)
                }
                .tag(s)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
        } detail: {
            VStack(spacing: 0) {
                if access.showBanner { FullDiskBanner(access: access) }
                detail
            }
        }
        .frame(minWidth: 820, minHeight: 540)
    }

    @ViewBuilder private var detail: some View {
        Group {
            switch section ?? .overview {
            case .overview:
                SummaryView(cleanup: cleanup, apps: apps, models: models) { target, scan in
                    section = target
                    if scan { Task { await cleanup.scan() } }
                }
            case .cleanup:
                CleanupFlowView(model: cleanup, title: "Libere espaço com segurança",
                                subtitle: "Os arquivos vão para a Lixeira, então você pode desfazer.", symbol: nil) {
                    CleanupOptionsView(store: store)
                }
            case .review:
                CleanupFlowView(model: review, title: "Revise antes de apagar",
                                subtitle: "Arquivos grandes, backups e idiomas. Nada é marcado por padrão.",
                                symbol: AppSection.review.symbol, glyph: "spotlight") {
                    ReviewOptionsView(store: store)
                }
            case .apps: AppsSectionView(apps: apps, leftovers: leftovers)
            case .models: ModelsView(model: models)
            case .maintenance: MaintenanceView(model: maintenance)
            case .protection: ProtectionView(model: protection) { Task { await apps.load() } }
            case let s: ComingSoonView(section: s)
            }
        }
    }
}

/// Fluxo de limpeza: início → análise → resultados → conclusão.
struct CleanupFlowView<Options: View>: View {
    @ObservedObject var model: CleanupModel
    let title: String
    let subtitle: String
    let symbol: String?
    var glyph: String? = nil
    @ViewBuilder let options: () -> Options

    var body: some View {
        ZStack {
            switch model.phase {
            case .idle: IdleView(model: model, title: title, subtitle: subtitle, symbol: symbol, glyph: glyph, options: options)
            case .scanning: ScanProgressView(model: model)
            case .results: ResultsView(model: model)
            case .cleaning: BusyView(title: "Limpando…", subtitle: model.permanent ? "Apagando permanentemente." : "Movendo arquivos para a Lixeira.")
            case .done(let summary): DoneView(model: model, summary: summary)
            case .failed(let msg): FailedView(model: model, message: msg)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .animation(.easeInOut(duration: 0.25), value: model.phase.key)
    }
}

struct ComingSoonView: View {
    let section: AppSection
    var body: some View {
        ContentUnavailableView(section.title, systemImage: section.symbol,
                               description: Text(section.summary + "\nEm breve."))
    }
}
