import SwiftUI

enum Category: String, CaseIterable, Identifiable {
    case cache, logs, ai, xcode, mail, downloads, trash, quarantine, broken
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cache: return "Caches de apps"
        case .logs: return "Logs e relatórios"
        case .ai: return "Lixo de apps de IA"
        case .xcode: return "Arquivos do Xcode"
        case .mail: return "Anexos do Mail"
        case .downloads: return "Downloads antigos"
        case .trash: return "Lixeira"
        case .quarantine: return "Histórico de downloads"
        case .broken: return "Itens de login quebrados"
        }
    }

    var detail: String {
        switch self {
        case .cache: return "Arquivos temporários que os apps recriam sozinhos."
        case .logs: return "Registros e relatórios de falhas antigos."
        case .ai: return "Caches de Claude, Codex, Cursor e similares."
        case .xcode: return "DerivedData, suporte a dispositivos e caches."
        case .mail: return "Anexos já baixados pelo app Mail."
        case .downloads: return "Arquivos grandes parados há mais de 30 dias."
        case .trash: return "Esvazia a Lixeira. Esta ação é permanente."
        case .quarantine: return "Registro do Gatekeeper dos arquivos baixados."
        case .broken: return "Itens que apontam para programas inexistentes."
        }
    }

    var symbol: String {
        switch self {
        case .cache: return "internaldrive"
        case .logs: return "doc.text"
        case .ai: return "sparkles"
        case .xcode: return "hammer"
        case .mail: return "envelope"
        case .downloads: return "arrow.down.circle"
        case .trash: return "trash"
        case .quarantine: return "shield"
        case .broken: return "link.badge.plus"
        }
    }

    var color: Color {
        switch self {
        case .cache: return .blue
        case .logs: return .gray
        case .ai: return .purple
        case .xcode: return .cyan
        case .mail: return .indigo
        case .downloads: return .orange
        case .trash: return .red
        case .quarantine: return .green
        case .broken: return .pink
        }
    }

    /// Só categorias sem risco vêm marcadas; as demais exigem revisão.
    var selectedByDefault: Bool {
        switch self {
        case .cache, .logs, .ai, .xcode, .quarantine: return true
        default: return false
        }
    }

    var needsReview: Bool { !selectedByDefault }
}

struct CategoryResult: Identifiable {
    let category: Category
    let items: [ScanItem]
    var id: String { category.id }
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

enum Phase {
    case idle, scanning, results, cleaning, done(freed: Int64), failed(String)
}

@MainActor
final class CleanerModel: ObservableObject {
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
            phase = .done(freed: out.freed)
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

func formatBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
