import Foundation

@MainActor
final class ProtectionModel: ObservableObject {
    enum Phase { case idle, scanning, done, failed(String) }

    @Published var phase: Phase = .idle
    @Published var findings: [ProtectFinding] = []
    @Published var warnings: [String] = []
    @Published var deep = false
    @Published var checkedAt: Date?

    static func severityRank(_ s: String) -> Int {
        switch s { case "high": return 0; case "medium": return 1; default: return 2 }
    }

    /// Mais grave primeiro; dentro da mesma gravidade, por caminho.
    static func sorted(_ list: [ProtectFinding]) -> [ProtectFinding] {
        list.sorted {
            let a = severityRank($0.severity), b = severityRank($1.severity)
            return a == b ? $0.path < $1.path : a < b
        }
    }

    func count(_ severity: String) -> Int { findings.filter { $0.severity == severity }.count }

    func scan() async {
        phase = .scanning
        do {
            let out = try await CMM.protect(deep: deep)
            findings = Self.sorted(out.findings)
            warnings = out.warnings
            checkedAt = Date()
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
