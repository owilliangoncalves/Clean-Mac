import XCTest
@testable import CleanMac

@MainActor
final class MaintenanceTests: XCTestCase {
    func testShellQuoteEscapesSingleQuotes() {
        XCTAssertEqual(Privileged.shellQuote("a b"), "'a b'")
        XCTAssertEqual(Privileged.shellQuote("it's"), "'it'\\''s'")
    }

    func testCommandCarriesRealUserAndQuotesEverything() {
        let cmd = Privileged.command(binary: "/Applications/Clean Mac.app/Contents/Resources/cmm",
                                     args: ["--json", "maintenance", "dns"], user: "maria", uid: 501)
        XCTAssertEqual(cmd, "SUDO_USER='maria' SUDO_UID=501 '/Applications/Clean Mac.app/Contents/Resources/cmm' '--json' 'maintenance' 'dns' 2>&1 || true")
    }

    func testHostileValuesStayInsideQuotes() {
        let cmd = Privileged.command(binary: "/x/cmm", args: ["a'; rm -rf /; echo '"], user: "u", uid: 1)
        XCTAssertTrue(cmd.contains("'a'\\''; rm -rf /; echo '\\'''"))
        XCTAssertEqual(Privileged.appleScriptQuote("a\"b\\c"), "a\\\"b\\\\c")
    }

    func testScriptCompiles() throws {
        let script = Privileged.script(for: Privileged.command(binary: "/x/it's \"cmm\"", args: ["maintenance", "dns"],
                                                                user: "u", uid: 501))
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("cmm-\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: out) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        p.arguments = ["-o", out.path, "-e", script]      // só compila, não executa
        let err = Pipe(); p.standardError = err
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    func testElevatedArgsAcceptKnownAndRejectInjection() throws {
        XCTAssertEqual(try CMM.maintenanceElevatedArgs("purgeable", purgeSize: "10GB"),
                       ["--json", "--no-color", "maintenance", "purgeable", "--yes", "--size", "10GB"])
        XCTAssertThrowsError(try CMM.maintenanceElevatedArgs("dns; rm -rf /", purgeSize: "5GB"))
        XCTAssertThrowsError(try CMM.maintenanceElevatedArgs("dns", purgeSize: "5GB; reboot"))
        XCTAssertThrowsError(try CMM.maintenanceElevatedArgs("", purgeSize: "5GB"))
        XCTAssertThrowsError(try CMM.maintenanceElevatedArgs("DNS", purgeSize: "5gb"))
    }

    func testOutcomeDecodesWithCarriageReturns() throws {
        // `do shell script` devolve a saída com CR no lugar de LF.
        let json = "{\r  \"task\": \"ram\",\r  \"ok\": true,\r  \"steps\": [\r    {\"command\": \"purge\", \"ok\": true, \"skipped\": false, \"needs_root\": true, \"error\": null}\r  ]\r}"
        let out = try CMM.decode(MaintenanceOutcome.self, from: Data(json.utf8))
        XCTAssertTrue(out.ok)
        XCTAssertEqual(out.steps.first?.command, "purge")
    }

    func testEveryRealTaskHasPortugueseInfo() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let tasks = try await CMM.maintenanceTasks()
        XCTAssertFalse(tasks.isEmpty)
        for task in tasks {
            let info = MaintenanceInfo.of(task)
            XCTAssertNotEqual(info.title, task.description, "sem texto em português para \(task.id)")
            XCTAssertFalse(info.detail.isEmpty)
        }
    }

    func testRequestOnlyConfirmsTasksWithWarning() throws {
        let m = MaintenanceModel()
        let spotlight = try CMM.decode(MaintenanceTask.self, from: Data(#"{"id":"spotlight","description":"x","needs_root":true}"#.utf8))
        m.request(spotlight)
        XCTAssertEqual(m.pending?.id, "spotlight")      // tem aviso: espera confirmação, não executa
        XCTAssertFalse(m.isRunning)
    }
}

@MainActor
final class ProtectionTests: XCTestCase {
    private func finding(_ path: String, _ severity: String, _ kind: String = "application") throws -> ProtectFinding {
        try CMM.decode(ProtectFinding.self, from: Data(#"{"path":"\#(path)","kind":"\#(kind)","severity":"\#(severity)","note":"n"}"#.utf8))
    }

    func testSortsBySeverityThenPath() throws {
        let list = ProtectionModel.sorted([try finding("/b", "low"), try finding("/z", "high"),
                                           try finding("/a", "low"), try finding("/m", "medium")])
        XCTAssertEqual(list.map(\.path), ["/z", "/m", "/a", "/b"])
    }

    func testCounts() throws {
        let m = ProtectionModel()
        m.findings = [try finding("/a", "high"), try finding("/b", "low"), try finding("/c", "low")]
        XCTAssertEqual(m.count("high"), 1)
        XCTAssertEqual(m.count("low"), 2)
        XCTAssertEqual(m.count("medium"), 0)
    }

    func testDecodeOutput() throws {
        let out = try CMM.decode(ProtectOutput.self, from: Data(#"{"findings":[],"warnings":["aviso"]}"#.utf8))
        XCTAssertTrue(out.findings.isEmpty)
        XCTAssertEqual(out.warnings, ["aviso"])
    }

    func testRealProtectIsReadOnly() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let out = try await CMM.protect(deep: false)
        XCTAssertFalse(out.warnings.isEmpty)
    }
}
