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
}
