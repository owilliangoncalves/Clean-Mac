import Foundation

struct MaintenanceInfo {
    let title: String
    let detail: String
    let symbol: String
    /// Texto do aviso antes de rodar; nil quando a própria senha de administrador já basta.
    let warning: String?

    static func of(_ task: MaintenanceTask) -> MaintenanceInfo {
        switch task.id {
        case "dns":
            return .init(title: "Limpar cache de DNS", detail: "Ajuda quando um site não abre ou aponta para o endereço errado.",
                         symbol: "network", warning: nil)
        case "spotlight":
            return .init(title: "Reindexar o Spotlight", detail: "Refaz o índice de busca do Mac.",
                         symbol: "magnifyingglass", warning: "A busca fica incompleta e o Mac pode ficar lento por algumas horas enquanto o índice é refeito.")
        case "periodic":
            return .init(title: "Rodar scripts de manutenção", detail: "Executa as rotinas diária, semanal e mensal do macOS.",
                         symbol: "calendar.badge.clock", warning: nil)
        case "permissions":
            return .init(title: "Reparar permissões da pasta pessoal", detail: "Corrige permissões de arquivos da sua pasta de usuário.",
                         symbol: "lock.rotation", warning: "Pode levar vários minutos e altera permissões de muitos arquivos.")
        case "purgeable":
            return .init(title: "Liberar espaço purgável", detail: "Remove snapshots locais do APFS que o Time Machine mantém no disco.",
                         symbol: "internaldrive", warning: "Os snapshots locais removidos não podem ser recuperados.")
        case "ram":
            return .init(title: "Liberar memória inativa", detail: "Pede ao macOS que descarte memória que não está em uso.",
                         symbol: "memorychip", warning: nil)
        case "weekly":
            return .init(title: "Manutenção semanal", detail: "Scripts de manutenção e limpeza de DNS, em uma só etapa.",
                         symbol: "wand.and.stars", warning: nil)
        default:
            return .init(title: task.description, detail: "", symbol: "wrench", warning: nil)
        }
    }
}

@MainActor
final class MaintenanceModel: ObservableObject {
    enum RunState {
        case idle, running, done(MaintenanceOutcome), failed(String)
    }

    static let purgeSizes = ["1GB", "5GB", "10GB", "20GB"]

    @Published var tasks: [MaintenanceTask] = []
    @Published var states: [String: RunState] = [:]
    @Published var purgeSize = "5GB"
    @Published var loadError: String?
    @Published var loading = false
    /// Tarefa à espera de confirmação (as que têm aviso).
    @Published var pending: MaintenanceTask?

    var isRunning: Bool {
        states.values.contains { if case .running = $0 { return true } else { return false } }
    }

    func state(_ task: MaintenanceTask) -> RunState { states[task.id] ?? .idle }

    func load() async {
        loading = true
        loadError = nil
        do {
            tasks = try await CMM.maintenanceTasks()
        } catch {
            loadError = error.localizedDescription
        }
        loading = false
    }

    /// Pede confirmação só quando a tarefa tem aviso; as demais já pedem a senha de administrador.
    func request(_ task: MaintenanceTask) {
        if MaintenanceInfo.of(task).warning != nil { pending = task } else { Task { await run(task) } }
    }

    func run(_ task: MaintenanceTask) async {
        states[task.id] = .running
        do {
            states[task.id] = .done(try await CMM.maintenanceElevated(task.id, purgeSize: purgeSize))
        } catch Privileged.Failure.cancelled {
            states[task.id] = .idle          // o usuário desistiu na senha: não é erro
        } catch {
            states[task.id] = .failed(error.localizedDescription)
        }
    }
}
