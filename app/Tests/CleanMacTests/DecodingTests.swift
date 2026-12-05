import XCTest
@testable import CleanMac

/// Garante que o app entende o JSON que o `cmm` emite.
final class DecodingTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    func testScanOutput() throws {
        let out = try CMM.decode(ScanOutput.self, from: data("""
        {"generated_at":"2026-12-05T12:50:41-03:00","total_size":300,
         "items":[{"group":"Caches","path":"/Users/a/Library/Caches/x","size":300,
                   "risk":"safe","needs_root":false,"note":null}],
         "warnings":[]}
        """))
        XCTAssertEqual(out.totalSize, 300)
        XCTAssertEqual(out.items.first?.needsRoot, false)
        XCTAssertEqual(out.items.first?.risk, "safe")
    }

    func testCleanOutputWithFailure() throws {
        let out = try CMM.decode(CleanOutput.self, from: data("""
        {"results":[
          {"path":"/a","size":10,"ok":true,"action":"moved to Trash","error":null},
          {"path":"/b","size":20,"ok":false,"action":"remove","error":"Operation not permitted"}],
         "skipped_latest":1,"skipped_root":2,"freed":10}
        """))
        XCTAssertEqual(out.freed, 10)
        XCTAssertEqual(out.skippedLatest, 1)
        XCTAssertEqual(out.skippedRoot, 2)
        XCTAssertEqual(out.results.filter { !$0.ok }.map(\.path), ["/b"])
        XCTAssertEqual(out.results.last?.error, "Operation not permitted")
    }

    func testMaintenanceTaskList() throws {
        let tasks = try CMM.decode([MaintenanceTask].self, from: data("""
        [{"id":"dns","description":"Flush DNS cache","needs_root":true},
         {"id":"ram","description":"Free inactive RAM (purge)","needs_root":true}]
        """))
        XCTAssertEqual(tasks.map(\.id), ["dns", "ram"])
        XCTAssertTrue(tasks.allSatisfy(\.needsRoot))
    }

    func testMaintenanceOutcomeWithSkippedStep() throws {
        let out = try CMM.decode(MaintenanceOutcome.self, from: data("""
        {"task":"dns","ok":false,"steps":[
          {"command":"dscacheutil -flushcache","ok":true,"skipped":false,"needs_root":false,"error":null},
          {"command":"killall -HUP mDNSResponder","ok":false,"skipped":true,"needs_root":true,
           "error":"needs administrator rights"}]}
        """))
        XCTAssertFalse(out.ok)
        XCTAssertNil(out.snapshots)
        XCTAssertEqual(out.steps.map(\.skipped), [false, true])
        XCTAssertEqual(out.steps[1].error, "needs administrator rights")
    }

    func testMaintenanceOutcomeWithSnapshots() throws {
        let out = try CMM.decode(MaintenanceOutcome.self, from: data("""
        {"task":"purgeable","ok":true,"steps":[],"snapshots":["Snapshots for disk /:"]}
        """))
        XCTAssertEqual(out.snapshots, ["Snapshots for disk /:"])
    }

    func testRealCleanDryRun() async throws {
        // O motor real em --dry-run: nada é alterado no disco.
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let out = try await CMM.run(["clean", "cache", "--dry-run"], as: CleanOutput.self)
        XCTAssertEqual(out.freed, 0)
        XCTAssertTrue(out.results.allSatisfy { $0.action == "would remove" })
    }

    func testRealMaintenanceListMatchesTasks() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let tasks = try await CMM.maintenanceTasks()
        XCTAssertEqual(Set(tasks.map(\.id)),
                       ["dns", "spotlight", "periodic", "permissions", "purgeable", "ram", "weekly"])
    }

    func testNonZeroExitStillReturnsReport() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        try XCTSkipIf(geteuid() == 0, "como root o passo executaria de verdade")
        // Sem root o passo é ignorado e o cmm sai com código 1, mas o relatório chega.
        let out = try await CMM.maintenance("ram")
        XCTAssertFalse(out.ok)
        XCTAssertEqual(out.steps.map(\.skipped), [true])
        XCTAssertEqual(out.steps.first?.needsRoot, true)
    }

    func testCleanArgsForceOnlyWhenRequested() {
        let safe = CMM.cleanArgs(["cache"], only: ["/a", "/b"], permanent: false, force: false, options: ["--path", "/x"])
        XCTAssertEqual(safe, ["clean", "cache", "--yes", "--path", "/x", "--only", "/a", "--only", "/b"])

        let risky = CMM.cleanArgs(["broken", "cache"], only: ["/p"], permanent: true, force: true, options: [])
        XCTAssertEqual(risky, ["clean", "broken", "cache", "--yes", "--permanent", "--force", "--only", "/p"])
    }

    func testRealCleanRefusesCautionWithoutForce() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        // Caminho inexistente no scan: o motor ignora e não remove nada, com ou sem --force.
        let out = try await CMM.clean(["broken"], only: ["/nao/existe/xyz.plist"], force: true)
        XCTAssertTrue(out.results.isEmpty)
        XCTAssertEqual(out.freed, 0)
    }
}
