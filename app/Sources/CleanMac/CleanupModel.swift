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

@MainActor
final class CleanupModel: ObservableObject {
    let categories: [Category]
    let store: OptionsStore

    @Published var phase: Phase = .idle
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

    /// Itens que exigem administrador ou de categorias só de listagem não podem ser marcados.
    func isSelectable(_ item: ScanItem, in category: Category) -> Bool {
        !category.listingOnly && !item.needsRoot
    }

    private func selectable(_ result: CategoryResult) -> [ScanItem] {
        result.items.filter { isSelectable($0, in: result.category) }
    }

    var allItems: [ScanItem] { results.flatMap(\.items) }

    var selectedItems: [ScanItem] { allItems.filter { selectedPaths.contains($0.path) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    var hasCaution: Bool { selectedItems.contains(where: \.isCaution) }
    var includesTrash: Bool {
        results.contains { $0.category == .trash && $0.items.contains { selectedPaths.contains($0.path) } }
    }

    /// Espaço que de fato dá para liberar agora.
    var cleanableSize: Int64 {
        results.reduce(0) { $0 + selectable($1).reduce(0) { $0 + $1.size } }
    }
    /// Espaço visível, mas bloqueado (administrador ou somente listagem).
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
        selectedPaths = Set(results.filter { $0.category.selectedByDefault }.flatMap(selectable).map(\.path))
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

    func refreshDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            diskTotal = Int64(v.volumeTotalCapacity ?? 0)
            diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }

    func scan() async {
        phase = .scanning
        let args = store.options.args
        do {
            var found: [Category: [ScanItem]] = [:]
            try await withThrowingTaskGroup(of: (Category, ScanOutput).self) { group in
                for cat in categories {
                    group.addTask { (cat, try await CMM.scan(cat.rawValue, options: args)) }
                }
                for try await (cat, out) in group { found[cat] = out.items }
            }
            results = Self.merge(found, order: categories)
            expanded = results.count == 1 ? [results[0].category] : []
            applyDefaultSelection()
            phase = .results
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func clean() async {
        let picked = selectedItems
        guard !picked.isEmpty else { return }
        let cats = results.filter { r in r.items.contains { selectedPaths.contains($0.path) } }.map(\.category.rawValue)
        phase = .cleaning
        do {
            let out = try await CMM.clean(cats, only: picked.map(\.path), permanent: permanent,
                                          force: hasCaution, options: store.options.args)
            refreshDisk()
            phase = .done(CleanSummary(freed: out.freed,
                                       failed: out.results.filter { !$0.ok },
                                       skippedRoot: out.skippedRoot))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func reset() {
        results = []
        selectedPaths = []
        permanent = false
        refreshDisk()
        phase = .idle
    }
}
