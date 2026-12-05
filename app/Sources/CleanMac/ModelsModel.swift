import Foundation

enum ModelOrigin: String, CaseIterable, Identifiable {
    case ollama = "Ollama", lmStudio = "LM Studio", huggingFace = "Hugging Face"
    var id: String { rawValue }

    init?(group: String) {
        guard let match = Self.allCases.first(where: { group.hasSuffix($0.rawValue) }) else { return nil }
        self = match
    }

    var glyph: String {
        switch self {
        case .ollama: return "ollama"
        case .lmStudio: return "lmstudio"
        case .huggingFace: return "huggingface"
        }
    }

    var symbol: String {
        switch self {
        case .ollama: return "shippingbox"
        case .lmStudio: return "desktopcomputer"
        case .huggingFace: return "face.smiling"
        }
    }
}

struct LocalModel: Identifiable {
    let item: ScanItem
    let origin: ModelOrigin
    var id: String { item.path }
    var size: Int64 { item.size }

    /// A nota do motor é "nome (detalhes)"; no LM Studio é só o caminho relativo.
    var name: String {
        guard let note = item.note, !note.isEmpty else { return (item.path as NSString).lastPathComponent }
        return note.components(separatedBy: " (").first ?? note
    }

    init?(_ item: ScanItem) {
        guard let origin = ModelOrigin(group: item.group) else { return nil }
        self.item = item
        self.origin = origin
    }
}

struct ModelFailure: Identifiable {
    let id = UUID()
    let name: String
    let message: String
}

struct ModelRemovalSummary {
    let freed: Int64
    let failures: [ModelFailure]
}

@MainActor
final class ModelsModel: ObservableObject {
    enum Phase { case loading, ready, removing, failed(String) }

    @Published var phase: Phase = .loading
    @Published var models: [LocalModel] = []
    @Published var selected: Set<String> = []
    @Published var permanent = false
    @Published var confirming = false
    @Published var lastResult: ModelRemovalSummary?

    static func parse(_ items: [ScanItem]) -> [LocalModel] {
        items.compactMap(LocalModel.init).sorted { $0.size > $1.size }
    }

    var totalSize: Int64 { models.reduce(0) { $0 + $1.size } }
    var selectedModels: [LocalModel] { models.filter { selected.contains($0.id) } }
    var selectedSize: Int64 { selectedModels.reduce(0) { $0 + $1.size } }

    func models(of origin: ModelOrigin) -> [LocalModel] { models.filter { $0.origin == origin } }

    func state(of origin: ModelOrigin) -> CheckState {
        let ids = models(of: origin).map(\.id)
        let on = ids.filter(selected.contains).count
        if on == 0 { return .off }
        return on == ids.count ? .on : .mixed
    }

    func toggle(_ origin: ModelOrigin) {
        let ids = models(of: origin).map(\.id)
        if state(of: origin) == .on { selected.subtract(ids) } else { selected.formUnion(ids) }
    }

    func toggle(_ model: LocalModel) {
        if selected.contains(model.id) { selected.remove(model.id) } else { selected.insert(model.id) }
    }

    func load() async {
        phase = .loading
        do {
            models = Self.parse(try await CMM.models().items)
            selected.formIntersection(models.map(\.id))
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Um modelo por vez: cada chamada do motor já preserva os blobs usados por outros modelos.
    func remove() async {
        let picked = selectedModels
        guard !picked.isEmpty else { return }
        phase = .removing
        var freed: Int64 = 0
        var failures: [ModelFailure] = []
        for model in picked {
            do {
                let entries = try await CMM.removeModel(model.id, permanent: permanent)
                freed += entries.filter(\.ok).reduce(0) { $0 + $1.size }
                for entry in entries where !entry.ok {
                    failures.append(ModelFailure(name: model.name, message: entry.error ?? "Erro desconhecido"))
                }
            } catch {
                failures.append(ModelFailure(name: model.name, message: error.localizedDescription))
            }
        }
        selected = []
        permanent = false
        lastResult = ModelRemovalSummary(freed: freed, failures: failures)
        await load()
    }
}
