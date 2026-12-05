import Foundation

struct UninstallTarget: Identifiable {
    /// Caminho do .app: identifica o app sem ambiguidade para o motor.
    let id: String
    var name: String { ((id as NSString).lastPathComponent as NSString).deletingPathExtension }
}

@MainActor
final class AppsModel: ObservableObject {
    enum Sort: String, CaseIterable, Identifiable {
        case size = "Tamanho", name = "Nome", lastUsed = "Último uso"
        var id: String { rawValue }
    }

    @Published var apps: [AppInfo] = []
    @Published var loading = false
    @Published var error: String?
    @Published var search = ""
    @Published var sort: Sort = .size
    @Published var unusedOnly = false
    @Published var unusedDays = 180
    @Published var target: UninstallTarget?

    var visible: [AppInfo] {
        Self.filter(apps, search: search, unusedOnly: unusedOnly, days: unusedDays, sort: sort)
    }

    static func filter(_ apps: [AppInfo], search: String, unusedOnly: Bool, days: Int, sort: Sort,
                       now: Date = Date()) -> [AppInfo] {
        var out = apps
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            out = out.filter {
                $0.name.localizedCaseInsensitiveContains(q) || ($0.bundleId ?? "").localizedCaseInsensitiveContains(q)
            }
        }
        if unusedOnly { out = out.filter { $0.isUnused(days: days, now: now) } }
        switch sort {
        case .size: out.sort { $0.size > $1.size }
        case .name: out.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        // Mais tempo sem uso primeiro; quem não tem data vem antes de todos.
        case .lastUsed:
            out.sort { ($0.lastUsedDate ?? .distantPast) < ($1.lastUsedDate ?? .distantPast) }
        }
        return out
    }

    func load() async {
        loading = true
        error = nil
        do {
            apps = try await CMM.apps()
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func uninstall(path: String) { target = UninstallTarget(id: path) }
}

@MainActor
final class UninstallModel: ObservableObject {
    enum State {
        case loading, ready, working, done(CleanSummary), failed(String)
    }

    let target: UninstallTarget
    @Published var state: State = .loading
    @Published var items: [ScanItem] = []
    @Published var selected: Set<String> = []
    @Published var quit = true
    @Published var permanent = false

    init(target: UninstallTarget) { self.target = target }

    /// O próprio app vem no relatório com o grupo "Application"; o resto são arquivos relacionados.
    var appItem: ScanItem? { items.first { $0.group == "Application" } }
    var related: [ScanItem] { items.filter { $0.group != "Application" } }

    func isSelectable(_ item: ScanItem) -> Bool { item.group != "Application" && !item.needsRoot }

    var selectedItems: [ScanItem] { items.filter { selected.contains($0.path) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func toggle(_ item: ScanItem) {
        guard isSelectable(item) else { return }
        if selected.contains(item.path) { selected.remove(item.path) } else { selected.insert(item.path) }
    }

    /// O app sempre sai; os relacionados vêm marcados, menos os que exigem administrador.
    func apply(_ newItems: [ScanItem]) {
        items = newItems
        selected = Set(newItems.filter { $0.group == "Application" || !$0.needsRoot }.map(\.path))
        state = .ready
    }

    func load() async {
        state = .loading
        do {
            let out = try await CMM.uninstallPreview(target.id)
            apply(out.items)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func uninstall() async {
        state = .working
        do {
            let out = try await CMM.uninstall(target.id, only: selectedItems.map(\.path), quit: quit, permanent: permanent)
            state = .done(CleanSummary(freed: out.clean.freed,
                                       failed: out.clean.results.filter { !$0.ok },
                                       skippedRoot: out.clean.skippedRoot))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
