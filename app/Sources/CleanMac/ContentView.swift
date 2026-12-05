import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case cleanup, review, apps, models, maintenance, protection
    var id: String { rawValue }

    var title: String {
        switch self {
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
        case .cleanup: return "sparkles"
        case .review: return "magnifyingglass"
        case .apps: return "square.grid.2x2"
        case .models: return "cpu"
        case .maintenance: return "wrench.and.screwdriver"
        case .protection: return "checkmark.shield"
        }
    }

    var summary: String {
        switch self {
        case .cleanup: return ""
        case .review: return "Arquivos grandes, backups do iPhone e idiomas não usados."
        case .apps: return "Desinstale apps com todos os arquivos relacionados e ache sobras."
        case .models: return "Gerencie modelos do Ollama, LM Studio e Hugging Face."
        case .maintenance: return "DNS, Spotlight, RAM e snapshots do APFS."
        case .protection: return "Procure adware e itens de login suspeitos."
        }
    }
}

struct ContentView: View {
    @StateObject private var cleanup = CleanupModel()
    @State private var section: AppSection? = .cleanup

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
        } detail: {
            switch section ?? .cleanup {
            case .cleanup: CleanupFlowView(model: cleanup)
            case let s: ComingSoonView(section: s)
            }
        }
        .frame(minWidth: 820, minHeight: 540)
    }
}

/// Fluxo de limpeza: início → análise → resultados → conclusão.
struct CleanupFlowView: View {
    @ObservedObject var model: CleanupModel

    var body: some View {
        ZStack {
            switch model.phase {
            case .idle: IdleView(model: model)
            case .scanning: BusyView(title: "Analisando seu Mac…", subtitle: "Isso leva alguns segundos.")
            case .results: ResultsView(model: model)
            case .cleaning: BusyView(title: "Limpando…", subtitle: "Movendo arquivos para a Lixeira.")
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
