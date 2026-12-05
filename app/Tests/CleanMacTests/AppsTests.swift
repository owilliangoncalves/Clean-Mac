import XCTest
@testable import CleanMac

@MainActor
final class AppsTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-05T12:00:00Z")!

    private func apps(_ json: String) throws -> [AppInfo] { try CMM.decode([AppInfo].self, from: Data(json.utf8)) }

    private func sample() throws -> [AppInfo] {
        try apps("""
        [{"name":"Xcode","bundle_id":"com.apple.dt.Xcode","version":"27.2","executable":"Xcode","path":"/Applications/Xcode.app","size":4000,"last_used":"2026-12-04 10:00:00 +0000","system":false},
         {"name":"Docker","bundle_id":"com.docker.docker","version":null,"executable":null,"path":"/Applications/Docker.app","size":2000,"last_used":"2025-01-10 08:00:00 +0000","system":false},
         {"name":"Antigo","bundle_id":null,"version":"1.0","executable":"Antigo","path":"/Applications/Antigo.app","size":9000,"last_used":null,"system":false}]
        """)
    }

    func testDecodeAndDates() throws {
        let list = try sample()
        XCTAssertEqual(list.map(\.name), ["Xcode", "Docker", "Antigo"])
        XCTAssertNil(list[1].version)
        XCTAssertNil(list[2].bundleId)
        XCTAssertNotNil(list[0].lastUsedDate)
        XCTAssertNil(list[2].lastUsedDate)
    }

    func testIsUnused() throws {
        let list = try sample()
        XCTAssertFalse(list[0].isUnused(days: 30, now: now))   // usado ontem
        XCTAssertTrue(list[1].isUnused(days: 180, now: now))   // quase 2 anos
        XCTAssertTrue(list[2].isUnused(days: 365, now: now))   // sem data conta como não usado
    }

    func testFilterSearchMatchesNameAndBundleId() throws {
        let list = try sample()
        XCTAssertEqual(AppsModel.filter(list, search: "doc", unusedOnly: false, days: 180, sort: .name, now: now).map(\.name), ["Docker"])
        XCTAssertEqual(AppsModel.filter(list, search: "apple.dt", unusedOnly: false, days: 180, sort: .name, now: now).map(\.name), ["Xcode"])
        XCTAssertTrue(AppsModel.filter(list, search: "zzz", unusedOnly: false, days: 180, sort: .name, now: now).isEmpty)
    }

    func testFilterUnusedOnly() throws {
        let out = AppsModel.filter(try sample(), search: "", unusedOnly: true, days: 180, sort: .size, now: now)
        XCTAssertEqual(out.map(\.name), ["Antigo", "Docker"])
    }

    func testSorting() throws {
        let list = try sample()
        XCTAssertEqual(AppsModel.filter(list, search: "", unusedOnly: false, days: 180, sort: .size, now: now).map(\.name), ["Antigo", "Xcode", "Docker"])
        XCTAssertEqual(AppsModel.filter(list, search: "", unusedOnly: false, days: 180, sort: .name, now: now).map(\.name), ["Antigo", "Docker", "Xcode"])
        // sem data primeiro, depois o mais antigo
        XCTAssertEqual(AppsModel.filter(list, search: "", unusedOnly: false, days: 180, sort: .lastUsed, now: now).map(\.name), ["Antigo", "Docker", "Xcode"])
    }

    func testUninstallArgs() {
        XCTAssertEqual(CMM.uninstallArgs("/Applications/X.app", only: ["/a", "/b"], quit: true, permanent: false),
                       ["uninstall", "/Applications/X.app", "--yes", "--quit", "--only", "/a", "--only", "/b"])
        XCTAssertEqual(CMM.uninstallArgs("/Applications/X.app", only: ["/a"], quit: false, permanent: true),
                       ["uninstall", "/Applications/X.app", "--yes", "--permanent", "--only", "/a"])
    }

    func testUninstallTargetName() {
        XCTAssertEqual(UninstallTarget(id: "/Applications/Visual Studio Code.app").name, "Visual Studio Code")
    }

    private func item(_ path: String, group: String, root: Bool = false) throws -> ScanItem {
        try CMM.decode(ScanItem.self, from: Data("""
        {"group":"\(group)","path":"\(path)","size":10,"risk":"review","needs_root":\(root),"note":null}
        """.utf8))
    }

    func testUninstallSelection() throws {
        let m = UninstallModel(target: UninstallTarget(id: "/Applications/X.app"))
        m.apply([try item("/Applications/X.app", group: "Application"),
                 try item("/Users/a/Library/Caches/x", group: "Application Files"),
                 try item("/Library/PrivilegedHelperTools/x", group: "Application Files", root: true)])
        XCTAssertEqual(m.selected, ["/Applications/X.app", "/Users/a/Library/Caches/x"])
        XCTAssertEqual(m.appItem?.path, "/Applications/X.app")
        XCTAssertEqual(m.related.count, 2)

        m.toggle(m.items[0])                       // o app não desmarca
        XCTAssertTrue(m.selected.contains("/Applications/X.app"))
        m.toggle(m.items[2])                       // item de administrador não marca
        XCTAssertFalse(m.selected.contains("/Library/PrivilegedHelperTools/x"))
        m.toggle(m.items[1])                       // item comum alterna
        XCTAssertEqual(m.selected, ["/Applications/X.app"])
        XCTAssertEqual(m.selectedSize, 10)
    }

    func testRealAppsListAndPreviewAreReadOnly() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let list = try await CMM.apps()
        XCTAssertFalse(list.isEmpty)
        XCTAssertTrue(list.allSatisfy { !$0.system })
        let app = try XCTUnwrap(list.first)
        // --dry-run: só lista, não remove nada.
        let preview = try await CMM.uninstallPreview(app.path)
        XCTAssertEqual(preview.items.filter { $0.group == "Application" }.map(\.path), [app.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: app.path))
    }
}
