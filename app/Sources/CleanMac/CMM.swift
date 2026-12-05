import Foundation

struct ScanItem: Decodable, Identifiable {
    let group: String
    let path: String
    let size: Int64
    let risk: String
    let needsRoot: Bool
    var id: String { path }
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
            guard p.terminationStatus == 0 else {
                throw CMMError.failed(String(decoding: errData, as: UTF8.self))
            }
            let dec = JSONDecoder()
            dec.keyDecodingStrategy = .convertFromSnakeCase
            return try dec.decode(T.self, from: data)
        }.value
    }

    static func scan(_ cat: String) async throws -> ScanOutput {
        try await run(["scan", cat], as: ScanOutput.self)
    }

    static func clean(_ cats: [String]) async throws -> CleanOutput {
        try await run(["clean"] + cats + ["--yes"], as: CleanOutput.self)
    }
}
