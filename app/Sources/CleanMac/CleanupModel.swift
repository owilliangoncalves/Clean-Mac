import Foundation

struct CategoryResult: Identifiable {
    let category: Category
    let items: [ScanItem]
    var id: String { category.id }
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct CleanSummary {
    let freed: Int64
    let failed: [CleanOutput.Entry]
    let skippedRoot: Int
    /// O usuário cancelou o pedido de senha: os itens de administrador não foram tocados.
    var adminCancelled = false
}

enum Phase {
    case idle, scanning, results, cleaning, done(CleanSummary), failed(String)

    /// Chave estável para animar só a troca de fase, não o conteúdo dela.
    var key: String {
        switch self {
        case .idle: return "idle"
        case .scanning: return "scanning"
        case .results: return "results"
        case .cleaning: return "cleaning"
        case .done: return "done"
        case .failed: return "failed"
        }
    }
}

enum CheckState { case on, mixed, off }

enum ScanStatus: Equatable {
    case scanning
    case done(items: Int, size: Int64)
}

@MainActor
final class CleanupModel: ObservableObject {
    let categories: [Category]
    let store: OptionsStore

    @Published var phase: Phase = .idle
    @Published var scanStatus: [Category: ScanStatus] = [:]
    @Published var results: [CategoryResult] = []
    @Published var selectedPaths: Set<String> = []
    @Published var expanded: Set<Category> = []
    @Published var confirming = false
    @Published var permanent = false
    @Published var diskTotal: Int64 = 0
    @Published var diskFree: Int64 = 0

    init(categories: [Category], store: OptionsStore) {
        self.categories = categories
        self.store = store
        refreshDisk()
    }

    // MARK: Seleção

    /// Só as categorias de listagem não podem ser marcadas. Itens de administrador podem,
    /// mas nunca vêm marcados por padrão: marcá-los faz a limpeza pedir a senha.
    func isSelectable(_ item: ScanItem, in category: Category) -> Bool {
        // O que o motor marca como "cuidado" em binários (App Store, aberto, de outro dono) só é listado.
        !(category == .binaries && item.isCaution)
    }

    private func selectable(_ result: CategoryResult) -> [ScanItem] {
        result.items.filter { isSelectable($0, in: result.category) }
    }

    /// Quanto já foi encontrado enquanto a análise ainda corre.
    var foundSoFar: Int64 {
        scanStatus.values.reduce(0) { total, status in
            if case .done(_, let size) = status { return total + size }
            return total
        }
    }
    var finishedCategories: Int {
        scanStatus.values.filter { if case .done = $0 { return true } else { return false } }.count
    }

    var allItems: [ScanItem] { results.flatMap(\.items) }

    var selectedItems: [ScanItem] { allItems.filter { selectedPaths.contains($0.path) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    var hasCaution: Bool { selectedItems.contains(where: \.isCaution) }
    var hasAdmin: Bool { selectedItems.contains(where: \.needsRoot) }
    var includesSystem: Bool {
        results.contains { $0.category == .system && $0.items.contains { selectedPaths.contains($0.path) } }
    }
    var includesTrash: Bool {
        results.contains { $0.category == .trash && $0.items.contains { selectedPaths.contains($0.path) } }
    }

    /// Espaço que de fato dá para liberar agora.
    var cleanableSize: Int64 {
        results.reduce(0) { $0 + selectable($1).reduce(0) { $0 + $1.size } }
    }
    /// Espaço visível, mas que não dá para limpar (somente listagem).
    var lockedSize: Int64 {
        results.reduce(0) { $0 + $1.size } - cleanableSize
    }

    func state(of result: CategoryResult) -> CheckState {
        let items = selectable(result)
        let on = items.filter { selectedPaths.contains($0.path) }.count
        if on == 0 { return .off }
        return on == items.count ? .on : .mixed
    }

    func canSelect(_ result: CategoryResult) -> Bool { !selectable(result).isEmpty }

    func toggle(_ result: CategoryResult) {
        let paths = selectable(result).map(\.path)
        if state(of: result) == .on {
            selectedPaths.subtract(paths)
        } else {
            selectedPaths.formUnion(paths)
        }
    }

    func toggle(_ item: ScanItem) {
        if selectedPaths.contains(item.path) { selectedPaths.remove(item.path) } else { selectedPaths.insert(item.path) }
    }

    func toggleExpanded(_ cat: Category) {
        if expanded.contains(cat) { expanded.remove(cat) } else { expanded.insert(cat) }
    }

    func applyDefaultSelection() {
        // Em detritos, o que é só "revisar" (mídia baixada por um app de mensagens) nunca vem marcado.
        selectedPaths = Set(results.filter { $0.category.selectedByDefault }
            .flatMap { result in
                selectable(result).filter { !$0.needsRoot && !(result.category == .debris && $0.isReview) }
            }.map(\.path))
    }

    /// Junta os resultados por categoria. Um caminho achado por duas categorias
    /// (ex.: Downloads e Arquivos grandes) fica só na primeira, na ordem de `categories`.
    static func merge(_ found: [Category: [ScanItem]], order: [Category]) -> [CategoryResult] {
        var seen = Set<String>()
        var out: [CategoryResult] = []
        for cat in order {
            let items = (found[cat] ?? []).filter { seen.insert($0.path).inserted }
            if !items.isEmpty {
                out.append(CategoryResult(category: cat, items: items.sorted { $0.size > $1.size }))
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    // MARK: Fluxo

    func refreshDisk() { (diskTotal, diskFree) = Disk.read() }

    func scan() async {
        phase = .scanning
        scanStatus = Dictionary(uniqueKeysWithValues: categories.map { ($0, ScanStatus.scanning) })
        let args = store.options.args
        do {
            var found: [Category: [ScanItem]] = [:]
            try await withThrowingTaskGroup(of: (Category, ScanOutput).self) { group in
                for cat in categories {
                    group.addTask { (cat, try await CMM.scan(cat.rawValue, options: args)) }
                }
                for try await (cat, out) in group {
                    found[cat] = out.items
                    scanStatus[cat] = .done(items: out.items.count, size: out.items.reduce(0) { $0 + $1.size })
                }
            }
            results = Self.merge(found, order: categories)
            expanded = results.count == 1 ? [results[0].category] : []
            applyDefaultSelection()
            phase = .results
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func categories(for items: [ScanItem]) -> [String] {
        let paths = Set(items.map(\.path))
        return results.filter { r in r.items.contains { paths.contains($0.path) } }.map(\.category.rawValue)
    }

    /// Limpa primeiro o que não precisa de privilégio e, se houver itens de administrador,
    /// faz uma segunda passada com um único pedido de senha.
    func clean() async {
        let picked = selectedItems
        guard !picked.isEmpty else { return }
        let normal = picked.filter { !$0.needsRoot }
        let admin = picked.filter(\.needsRoot)
        let options = store.options.args
        phase = .cleaning

        var freed: Int64 = 0
        var failed: [CleanOutput.Entry] = []
        var skippedRoot = 0
        var cancelled = false

        if !normal.isEmpty {
            do {
                let out = try await CMM.clean(categories(for: normal), only: normal.map(\.path), permanent: permanent,
                                              force: normal.contains(where: \.isCaution), options: options)
                freed += out.freed
                failed += out.results.filter { !$0.ok }
                skippedRoot += out.skippedRoot
            } catch {
                phase = .failed(error.localizedDescription)
                return
            }
        }
        if !admin.isEmpty {
            do {
                let out = try await CMM.cleanElevated(categories(for: admin), only: admin.map(\.path), permanent: permanent,
                                                      force: admin.contains(where: \.isCaution), options: options)
                freed += out.freed
                failed += out.results.filter { !$0.ok }
                skippedRoot += out.skippedRoot
            } catch Privileged.Failure.cancelled {
                cancelled = true
                skippedRoot += admin.count
            } catch {
                failed += admin.map {
                    CleanOutput.Entry(path: $0.path, size: $0.size, ok: false, action: "failed", error: error.localizedDescription)
                }
            }
        }
        refreshDisk()
        phase = .done(CleanSummary(freed: freed, failed: failed, skippedRoot: skippedRoot, adminCancelled: cancelled))
    }

    func reset() {
        results = []
        selectedPaths = []
        permanent = false
        refreshDisk()
        phase = .idle
    }
}
