import XCTest
@testable import CleanMac

@MainActor
final class DebrisTests: XCTestCase {
    private typealias Cat = CleanMac.Category

    func testDebrisIsInCleanupAndPreselectedBecauseItIsHarmless() {
        XCTAssertTrue(Cat.cleanup.contains(.debris))
        XCTAssertEqual(Cat.debris.rawValue, "debris")        // o nome que o motor aceita
        XCTAssertTrue(Cat.debris.selectedByDefault)
        XCTAssertNil(Cat.debris.badge)                       // sem selo de "Revisar" nem "Cuidado"
    }

    /// O app chamando o `cmm` real, com HOME e Lixeira falsos dentro do projeto.
    func testScanAndCleanADebrisCacheEndToEnd() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let root = repo.appendingPathComponent("target/cmm-swift-debris-\(UUID().uuidString)")
        let home = root.appendingPathComponent("home"), trash = root.appendingPathComponent("trash")
        let support = home.appendingPathComponent("Library/Application Support/CmmFakeElectronApp")
        let fm = FileManager.default
        try fm.createDirectory(at: support.appendingPathComponent("Cache"), withIntermediateDirectories: true)
        try fm.createDirectory(at: support.appendingPathComponent("Local Storage"), withIntermediateDirectories: true)
        try Data(count: 1_300_000).write(to: support.appendingPathComponent("Cache/data"))
        try Data(count: 50).write(to: support.appendingPathComponent("Preferences"))
        try Data(count: 2000).write(to: support.appendingPathComponent("Local Storage/leveldb"))
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        // O motor só lista caches que não mudaram há alguns minutos (o app não está em uso).
        let old = Date(timeIntervalSinceNow: -3600)
        for rel in ["Cache/data", "Cache"] {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: support.appendingPathComponent(rel).path)
        }

        let oldHome = getenv("HOME").map { String(cString: $0) }
        setenv("HOME", home.path, 1); setenv("CMM_TRASH_DIR", trash.path, 1)
        defer {
            if let oldHome { setenv("HOME", oldHome, 1) }
            unsetenv("CMM_TRASH_DIR")
            try? fm.removeItem(at: root)
        }

        let scan = try await CMM.scan("debris")
        let item = try XCTUnwrap(scan.items.first)
        XCTAssertEqual(scan.items.count, 1)
        XCTAssertTrue(item.path.hasSuffix("CmmFakeElectronApp/Cache"))
        XCTAssertEqual(item.risk, "safe")
        XCTAssertFalse(item.needsRoot)

        // Limpa só o cache: os dados do app (Preferences, Local Storage) ficam intactos.
        let out = try await CMM.clean(["debris"], only: [item.path])
        XCTAssertTrue(out.results.allSatisfy(\.ok))
        XCTAssertFalse(fm.fileExists(atPath: item.path))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("Preferences").path))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("Local Storage/leveldb").path))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: trash.path), ["Cache"])
    }
}

final class ProtectionCopyTests: XCTestCase {
    func testEngineWarningsAreShownInPortuguese() {
        let engine = [
            "This is a heuristic check, not a malware scanner. It looks for known adware names.",
            "No heuristic findings. This does not prove the Mac is malware-free.",
        ]
        let shown = engine.map(ProtectionModel.portuguese)
        XCTAssertTrue(shown[0].hasPrefix("Esta é uma verificação heurística"))
        XCTAssertTrue(shown[1].hasPrefix("Nenhum achado"))
        XCTAssertEqual(ProtectionModel.portuguese("algo novo"), "algo novo")   // o que não conhece passa direto
    }
}
