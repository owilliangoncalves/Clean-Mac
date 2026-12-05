import Foundation

struct ScanItem: Decodable, Identifiable {
    let group: String
    let path: String
    let size: Int64
    let risk: String
    let needsRoot: Bool
    let note: String?
    var id: String { path }
    var isCaution: Bool { risk == "caution" }
    var isReview: Bool { risk == "review" }
}

struct ScanOutput: Decodable {
    let items: [ScanItem]
    let totalSize: Int64
}

struct CleanOutput: Decodable {
    struct Entry: Decodable, Identifiable {
        let path: String
        let size: Int64
        let ok: Bool
        let action: String
        let error: String?
        var id: String { path }
    }
    let results: [Entry]
    let skippedLatest: Int
    let skippedRoot: Int
    let freed: Int64
}

struct AppInfo: Decodable, Identifiable {
    let name: String
    let bundleId: String?
    let version: String?
    let path: String
    let size: Int64
    let lastUsed: String?
    let system: Bool
    var id: String { path }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }()

    var lastUsedDate: Date? { lastUsed.flatMap { Self.formatter.date(from: $0) } }

    /// Sem data conhecida conta como não usado, igual ao filtro do motor.
    func isUnused(days: Int, now: Date = Date()) -> Bool {
        guard let used = lastUsedDate else { return true }
        return now.timeIntervalSince(used) >= Double(days) * 86_400
    }
}

struct ProtectFinding: Decodable, Identifiable {
    let path: String
    let kind: String
    let severity: String
    let note: String
    var id: String { kind + path }
}

struct ProtectOutput: Decodable {
    let findings: [ProtectFinding]
    let warnings: [String]
}

struct UninstallOutput: Decodable {
    let scan: ScanOutput
    let clean: CleanOutput
}

struct MaintenanceTask: Decodable, Identifiable {
    let id: String
    let description: String
    let needsRoot: Bool
}

struct MaintenanceOutcome: Decodable {
    struct Step: Decodable, Identifiable {
        let command: String
        let ok: Bool
        /// Não executado: exige administrador e o cmm não está como root.
        let skipped: Bool
        let needsRoot: Bool
        let error: String?
        var id: String { command }
    }
    let task: String
    let ok: Bool
    let steps: [Step]
    let snapshots: [String]?
}

enum CMMError: LocalizedError {
    case missingBinary
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missingBinary: return "O motor de limpeza (cmm) não foi encontrado."
        case .failed(let msg): return msg.replacingOccurrences(of: "error: ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Executa o CLI `cmm` (embutido em Resources) e decodifica a saída JSON.
enum CMM {
    static var binaryURL: URL? {
        if let url = Bundle.main.url(forResource: "cmm", withExtension: nil) { return url }
        let dev = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("target/release/cmm")
        return FileManager.default.isExecutableFile(atPath: dev.path) ? dev : nil
    }

    static func run<T: Decodable>(_ args: [String], as type: T.Type) async throws -> T {
        guard let bin = binaryURL else { throw CMMError.missingBinary }
        return try await Task.detached(priority: .userInitiated) {
            let p = Process()
            p.executableURL = bin
            p.arguments = ["--json", "--no-color"] + args
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errData = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            // O cmm sai com 1 quando algum item falha, mas ainda imprime o relatório em JSON.
            if let result = try? decode(T.self, from: data) { return result }
            guard p.terminationStatus == 0 else {
                throw CMMError.failed(String(decoding: errData, as: UTF8.self))
            }
            return try decode(T.self, from: data)
        }.value
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        return try dec.decode(T.self, from: data)
    }

    static func scan(_ cat: String, options: [String] = []) async throws -> ScanOutput {
        try await run(["scan", cat] + options, as: ScanOutput.self)
    }

    static func cleanArgs(_ cats: [String], only: [String], permanent: Bool, force: Bool, options: [String]) -> [String] {
        var args = ["clean"] + cats + ["--yes"] + options
        if permanent { args.append("--permanent") }
        if force { args.append("--force") }
        for path in only { args += ["--only", path] }
        return args
    }

    /// Limpa só os caminhos em `only`, que o motor confere de novo contra a análise.
    static func clean(_ cats: [String], only: [String], permanent: Bool = false, force: Bool = false,
                      options: [String] = []) async throws -> CleanOutput {
        try await run(cleanArgs(cats, only: only, permanent: permanent, force: force, options: options),
                      as: CleanOutput.self)
    }

    static func maintenanceTasks() async throws -> [MaintenanceTask] {
        try await run(["maintenance"], as: [MaintenanceTask].self)
    }

    static func maintenance(_ task: String, purgeSize: String = "5GB") async throws -> MaintenanceOutcome {
        try await run(["maintenance", task, "--yes", "--size", purgeSize], as: MaintenanceOutcome.self)
    }

    static func apps() async throws -> [AppInfo] {
        try await run(["apps"], as: [AppInfo].self)
    }

    /// Lista o app e os arquivos relacionados sem remover nada.
    static func uninstallPreview(_ app: String) async throws -> ScanOutput {
        try await run(["uninstall", app, "--dry-run"], as: ScanOutput.self)
    }

    static func uninstallArgs(_ app: String, only: [String], quit: Bool, permanent: Bool) -> [String] {
        var args = ["uninstall", app, "--yes"]
        if quit { args.append("--quit") }
        if permanent { args.append("--permanent") }
        for path in only { args += ["--only", path] }
        return args
    }

    static func uninstall(_ app: String, only: [String], quit: Bool, permanent: Bool) async throws -> UninstallOutput {
        try await run(uninstallArgs(app, only: only, quit: quit, permanent: permanent), as: UninstallOutput.self)
    }

    static func models() async throws -> ScanOutput {
        try await run(["models"], as: ScanOutput.self)
    }

    /// `path` é o caminho que o próprio `cmm models` listou; o motor prefere a correspondência exata.
    static func removeModelArgs(_ path: String, permanent: Bool) -> [String] {
        ["models", "remove", path, "--yes"] + (permanent ? ["--permanent"] : [])
    }

    static func removeModel(_ path: String, permanent: Bool) async throws -> [CleanOutput.Entry] {
        try await run(removeModelArgs(path, permanent: permanent), as: [CleanOutput.Entry].self)
    }

    static func protect(deep: Bool) async throws -> ProtectOutput {
        try await run(["protect"] + (deep ? ["--deep"] : []), as: ProtectOutput.self)
    }

    static func maintenanceElevatedArgs(_ task: String, purgeSize: String) throws -> [String] {
        // Lista fechada de caracteres: estes valores vão para um comando de administrador.
        guard task.range(of: "^[a-z]+$", options: .regularExpression) != nil,
              purgeSize.range(of: "^[0-9]+(KB|MB|GB)$", options: .regularExpression) != nil
        else { throw CMMError.failed("Tarefa de manutenção inválida.") }
        return ["--json", "--no-color", "maintenance", task, "--yes", "--size", purgeSize]
    }

    /// Roda a tarefa como administrador (pede a senha ao usuário).
    static func maintenanceElevated(_ task: String, purgeSize: String = "5GB") async throws -> MaintenanceOutcome {
        let args = try maintenanceElevatedArgs(task, purgeSize: purgeSize)
        guard let bin = binaryURL else { throw CMMError.missingBinary }
        let data = try await Privileged.run(binary: bin.path, args: args)
        do {
            return try decode(MaintenanceOutcome.self, from: data)
        } catch {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw CMMError.failed(text.isEmpty ? error.localizedDescription : text)
        }
    }

    static func elevatedCleanArgs(_ cats: [String], only: [String], permanent: Bool, force: Bool,
                                  options: [String]) throws -> [String] {
        // Estes valores vão para um comando de administrador: só nomes de categoria simples.
        guard !cats.isEmpty, cats.allSatisfy({ $0.range(of: "^[a-z]+$", options: .regularExpression) != nil })
        else { throw CMMError.failed("Categoria inválida.") }
        return ["--json", "--no-color"] + cleanArgs(cats, only: only, permanent: permanent, force: force, options: options)
    }

    /// Limpa itens que exigem administrador (pede a senha ao usuário).
    static func cleanElevated(_ cats: [String], only: [String], permanent: Bool, force: Bool,
                              options: [String]) async throws -> CleanOutput {
        let args = try elevatedCleanArgs(cats, only: only, permanent: permanent, force: force, options: options)
        guard let bin = binaryURL else { throw CMMError.missingBinary }
        let data = try await Privileged.run(binary: bin.path, args: args)
        do {
            return try decode(CleanOutput.self, from: data)
        } catch {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw CMMError.failed(text.isEmpty ? error.localizedDescription : text)
        }
    }
}
