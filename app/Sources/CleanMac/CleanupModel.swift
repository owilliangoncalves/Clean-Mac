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

@MainActor
final class CleanupModel: ObservableObject {
    @Published var phase: Phase = .idle
    @Published var results: [CategoryResult] = []
    @Published var selected: Set<Category> = []
    @Published var diskTotal: Int64 = 0
    @Published var diskFree: Int64 = 0
    @Published var confirming = false
    @Published var expanded: Set<Category> = []

    var selectedSize: Int64 {
        results.filter { selected.contains($0.category) }.reduce(0) { $0 + $1.size }
    }
    var totalSize: Int64 { results.reduce(0) { $0 + $1.size } }

    init() { refreshDisk() }

    func refreshDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            diskTotal = Int64(v.volumeTotalCapacity ?? 0)
            diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }

    func scan() async {
        phase = .scanning
        do {
            var found: [CategoryResult] = []
            try await withThrowingTaskGroup(of: (Category, ScanOutput).self) { group in
                for cat in Category.allCases {
                    group.addTask { (cat, try await CMM.scan(cat.rawValue)) }
                }
                for try await (cat, out) in group where !out.items.isEmpty {
                    found.append(CategoryResult(category: cat, items: out.items.sorted { $0.size > $1.size }))
                }
            }
            results = found.sorted { $0.size > $1.size }
            selected = Set(results.map(\.category).filter(\.selectedByDefault))
            phase = .results
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func clean() async {
        let cats = results.map(\.category).filter { selected.contains($0) }
        guard !cats.isEmpty else { return }
        phase = .cleaning
        do {
            let out = try await CMM.clean(cats.map(\.rawValue))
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
        selected = []
        refreshDisk()
        phase = .idle
    }

    func toggleExpanded(_ cat: Category) {
        if expanded.contains(cat) { expanded.remove(cat) } else { expanded.insert(cat) }
    }

    func toggle(_ cat: Category) {
        if selected.contains(cat) { selected.remove(cat) } else { selected.insert(cat) }
    }
}
