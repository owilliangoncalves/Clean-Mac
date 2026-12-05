import XCTest
@testable import CleanMac

private typealias Cat = CleanMac.Category

@MainActor
final class CleanupModelTests: XCTestCase {
    private func item(_ path: String, _ size: Int64, root: Bool = false, risk: String = "safe") throws -> ScanItem {
        try CMM.decode(ScanItem.self, from: Data("""
        {"group":"g","path":"\(path)","size":\(size),"risk":"\(risk)","needs_root":\(root),"note":null}
        """.utf8))
    }

    private func model(_ cats: [Cat], results: [CategoryResult]) -> CleanupModel {
        let defaults = UserDefaults(suiteName: "cmm-tests-\(UUID().uuidString)")!
        let m = CleanupModel(categories: cats, store: OptionsStore(defaults: defaults))
        m.results = results
        return m
    }

    func testOptionsArgs() {
        var o = ScanOptions()
        XCTAssertEqual(o.args, ["--downloads-older-days", "30", "--downloads-min-size", "10MB",
                                "--large-min-size", "500MB", "--large-older-days", "180", "--large-limit", "50"])
        o.largePath = "/Volumes/X"
        o.xcodeArchives = true
        o.includeLatestBackups = true
        o.keepLanguages = " pt, pt_BR ,, "
        XCTAssertTrue(o.args.contains("--xcode-archives"))
        XCTAssertTrue(o.args.contains("--include-latest"))
        XCTAssertFalse(o.args.contains("--include-simulators"))
        XCTAssertEqual(Array(o.args.suffix(4)), ["--keep-language", "pt", "--keep-language", "pt_BR"])
        XCTAssertEqual(o.args[o.args.firstIndex(of: "--path")! + 1], "/Volumes/X")
    }

    func testOptionsArePersisted() {
        let defaults = UserDefaults(suiteName: "cmm-tests-\(UUID().uuidString)")!
        let a = OptionsStore(defaults: defaults)
        a.options.largeMinSize = "2GB"
        XCTAssertEqual(OptionsStore(defaults: defaults).options.largeMinSize, "2GB")
    }

    func testMergeKeepsPathInFirstCategoryOnly() throws {
        let shared = try item("/Users/a/Downloads/big.iso", 900)
        let merged = CleanupModel.merge(
            [.downloads: [shared, try item("/Users/a/Downloads/b.zip", 50)], .large: [shared]],
            order: [.downloads, .large])
        XCTAssertEqual(merged.map(\.category), [.downloads])
        XCTAssertEqual(merged.first?.items.count, 2)
    }

    func testDefaultSelectionOnlySafeCategories() throws {
        let m = model(Cat.cleanup + Cat.review, results: [
            CategoryResult(category: .cache, items: [try item("/c1", 10), try item("/c2", 20)]),
            CategoryResult(category: .downloads, items: [try item("/d1", 99)]),
            CategoryResult(category: .large, items: [try item("/l1", 500)]),
        ])
        m.applyDefaultSelection()
        XCTAssertEqual(m.selectedPaths, ["/c1", "/c2"])
        XCTAssertEqual(m.selectedSize, 30)
        XCTAssertFalse(m.hasCaution)
    }

    func testRootItemsAndListingOnlyCannotBeSelected() throws {
        let sys = CategoryResult(category: .system, items: [try item("/Library/Logs/x", 40, root: true)])
        let bins = CategoryResult(category: .binaries, items: [try item("/Applications/A.app/Contents/MacOS/A", 700, risk: "caution")])
        let m = model(Cat.cleanup + Cat.review, results: [sys, bins])
        m.applyDefaultSelection()
        XCTAssertTrue(m.selectedPaths.isEmpty)
        XCTAssertFalse(m.canSelect(sys))
        XCTAssertFalse(m.canSelect(bins))
        m.toggle(sys)
        m.toggle(bins)
        XCTAssertTrue(m.selectedPaths.isEmpty)
        XCTAssertEqual(m.cleanableSize, 0)
        XCTAssertEqual(m.lockedSize, 740)
    }

    func testCategoryCheckStates() throws {
        let r = CategoryResult(category: .large, items: [try item("/a", 1), try item("/b", 2)])
        let m = model(Cat.review, results: [r])
        XCTAssertEqual(m.state(of: r), .off)
        m.toggle(r.items[0])
        XCTAssertEqual(m.state(of: r), .mixed)
        m.toggle(r)                       // completa a seleção
        XCTAssertEqual(m.state(of: r), .on)
        m.toggle(r)                       // limpa tudo
        XCTAssertEqual(m.state(of: r), .off)
    }

    func testCautionDetectedFromSelectedItems() throws {
        let r = CategoryResult(category: .broken, items: [try item("/p", 5, risk: "caution")])
        let m = model(Cat.cleanup, results: [r])
        XCTAssertFalse(m.hasCaution)
        m.toggle(r)
        XCTAssertTrue(m.hasCaution)
    }
}
