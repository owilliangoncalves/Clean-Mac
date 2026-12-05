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

    func testDebrisReviewItemsAreListedButNotPreselected() throws {
        let debris = CategoryResult(category: .debris, items: [
            try item("/d/cache", 10), try item("/d/telegram", 400, risk: "review"),
        ])
        let m = model(Cat.cleanup, results: [debris])
        m.applyDefaultSelection()
        XCTAssertEqual(m.selectedPaths, ["/d/cache"])      // a mídia do Telegram é escolha do usuário
        m.toggle(debris.items[1])
        XCTAssertEqual(m.selectedPaths, ["/d/cache", "/d/telegram"])
    }

    func testAdminItemsAreSelectableButNeverPreselected() throws {
        let sys = CategoryResult(category: .system, items: [try item("/Library/Logs/x", 40, root: true)])
        let cache = CategoryResult(category: .cache, items: [try item("/c1", 10)])
        let m = model(Cat.cleanup, results: [sys, cache])
        m.applyDefaultSelection()
        XCTAssertEqual(m.selectedPaths, ["/c1"])          // system é "seguro", mas pede senha: fica de fora
        XCTAssertTrue(m.canSelect(sys))
        XCTAssertFalse(m.hasAdmin)
        m.toggle(sys)
        XCTAssertTrue(m.selectedPaths.contains("/Library/Logs/x"))
        XCTAssertTrue(m.hasAdmin)
        XCTAssertTrue(m.includesSystem)
        XCTAssertEqual(m.selectedSize, 50)
    }

    func testBinariesOnlyTheThinnableOnesAreSelectable() throws {
        let ok = try item("/Applications/Free.app/Contents/MacOS/Free", 300, risk: "review")
        let store = try item("/Applications/Store.app/Contents/MacOS/Store", 700, risk: "caution")
        let bins = CategoryResult(category: .binaries, items: [ok, store])
        let m = model(Cat.review, results: [bins])
        XCTAssertTrue(m.canSelect(bins))
        m.toggle(bins)                                       // marcar a categoria não pega o que é só listagem
        XCTAssertEqual(m.selectedPaths, [ok.path])
        XCTAssertEqual(m.selectedSize, 300)
        XCTAssertFalse(m.isSelectable(store, in: .binaries)) // a caixa do item fica desabilitada
        XCTAssertTrue(m.isSelectable(ok, in: .binaries))
    }

    func testListingOnlyCannotBeSelected() throws {
        let bins = CategoryResult(category: .binaries, items: [try item("/Applications/A.app/Contents/MacOS/A", 700, risk: "caution")])
        let m = model(Cat.review, results: [bins])
        XCTAssertFalse(m.canSelect(bins))
        m.toggle(bins)
        XCTAssertEqual(m.cleanableSize, 0)
        XCTAssertEqual(m.lockedSize, 700)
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

    func testElevatedCleanArgs() throws {
        let args = try CMM.elevatedCleanArgs(["system", "languages"], only: ["/a b", "/c"], permanent: true, force: true, options: ["--keep-language", "pt"])
        XCTAssertEqual(args, ["--json", "--no-color", "clean", "system", "languages", "--yes", "--keep-language", "pt",
                              "--permanent", "--force", "--only", "/a b", "--only", "/c"])
        XCTAssertThrowsError(try CMM.elevatedCleanArgs(["system; reboot"], only: [], permanent: false, force: false, options: []))
        XCTAssertThrowsError(try CMM.elevatedCleanArgs([], only: ["/a"], permanent: false, force: false, options: []))
        XCTAssertThrowsError(try CMM.elevatedCleanArgs(["System"], only: [], permanent: false, force: false, options: []))
    }

    func testFullDiskAccessCheck() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("cmm-fda-\(UUID().uuidString)")
        let open = root.appendingPathComponent("aberto"), locked = root.appendingPathComponent("trancado")
        try fm.createDirectory(at: open, withIntermediateDirectories: true)
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path); try? fm.removeItem(at: root) }

        XCTAssertNil(FullDiskAccess.check(probes: [root.appendingPathComponent("nao-existe").path]))
        XCTAssertEqual(FullDiskAccess.check(probes: [open.path]), true)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        try XCTSkipIf(getuid() == 0, "root lê qualquer pasta")
        XCTAssertEqual(FullDiskAccess.check(probes: [open.path, locked.path]), false)   // uma negada basta
    }
}

@MainActor
final class ProgressAndSummaryTests: XCTestCase {
    private func model() -> CleanupModel {
        let defaults = UserDefaults(suiteName: "cmm-tests-\(UUID().uuidString)")!
        return CleanupModel(categories: [.cache, .logs, .ai], store: OptionsStore(defaults: defaults))
    }

    func testProgressCountsOnlyFinishedCategories() {
        let m = model()
        m.scanStatus = [.cache: .done(items: 3, size: 100), .logs: .scanning, .ai: .done(items: 0, size: 0)]
        XCTAssertEqual(m.finishedCategories, 2)
        XCTAssertEqual(m.foundSoFar, 100)
        m.scanStatus[.logs] = .done(items: 1, size: 50)
        XCTAssertEqual(m.finishedCategories, 3)
        XCTAssertEqual(m.foundSoFar, 150)
    }

    func testOverviewIsTheFirstSection() {
        XCTAssertEqual(AppSection.allCases.first, .overview)
        XCTAssertEqual(AppSection.overview.title, "Resumo")
    }

    func testDiskReadIsSane() {
        let d = Disk.read()
        XCTAssertGreaterThan(d.total, 0)
        XCTAssertLessThanOrEqual(d.free, d.total)
    }
}

final class MenuBarGlyphTests: XCTestCase {
    func testGlyphIsATemplateImageOfMenuBarSize() {
        let image = MenuBarGlyph.image()
        XCTAssertTrue(image.isTemplate)               // o macOS pinta conforme a barra clara ou escura
        XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
    }

    func testGlyphDrawsSomethingAndLeavesCornersClear() throws {
        let px = 72
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        MenuBarGlyph.image().draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        var opaque = 0
        for y in 0..<px { for x in 0..<px where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { opaque += 1 } }
        XCTAssertGreaterThan(opaque, px * px / 12)    // há desenho de verdade
        XCTAssertLessThan(opaque, px * px / 2)        // e sobra transparência ao redor
        XCTAssertEqual(rep.colorAt(x: px - 1, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01)   // canto vazio
    }
}

final class GlyphTests: XCTestCase {
    private typealias Cat = CleanMac.Category

    /// Os ícones são gerados, não versionados: sem a pasta, não há o que conferir.
    private func requireGlyphs() throws {
        try XCTSkipIf(Glyph.directory == nil, "Gere os ícones antes: app/icon/make-glyphs.sh (o build-app.sh já faz isso)")
    }

    func testEveryCategoryHasEngravedIcons() throws {
        try requireGlyphs()
        for cat in Cat.allCases {
            XCTAssertTrue(Glyph.exists(cat.glyph), "falta o ícone da categoria \(cat.rawValue)")
        }
    }

    func testEveryMaintenanceTaskHasAnIcon() throws {
        try requireGlyphs()
        // Os ids vêm do motor; esta é a lista fixa que o app conhece (MaintenanceInfo).
        for id in ["dns", "spotlight", "periodic", "permissions", "purgeable", "ram", "weekly"] {
            XCTAssertTrue(Glyph.exists(id), "falta o ícone da tarefa \(id)")
        }
    }

    func testModelOriginsAndGeneralIconsExist() throws {
        try requireGlyphs()
        for origin in ModelOrigin.allCases { XCTAssertTrue(Glyph.exists(origin.glyph), "falta \(origin.glyph)") }
        for name in ["broom", "apps", "models", "spotlight", "quarantine", "leftovers"] {
            XCTAssertTrue(Glyph.exists(name), "falta o ícone \(name)")
        }
    }

    func testEverySidebarSectionHasAnIcon() throws {
        try requireGlyphs()
        for section in AppSection.allCases {
            XCTAssertTrue(Glyph.exists(section.glyph), "falta o ícone da seção \(section.rawValue)")
        }
    }

    func testMissingIconIsReportedNotCrashed() {
        XCTAssertFalse(Glyph.exists("nao-existe"))
        XCTAssertNil(Glyph.image("nao-existe", points: 38, scale: 2))
    }

    func testPixelSizeCoversTheRequestedSize() {
        XCTAssertEqual(Glyph.pixelSize(points: 24, scale: 2), 64)     // 48 px
        XCTAssertEqual(Glyph.pixelSize(points: 38, scale: 2), 128)    // 76 px
        XCTAssertEqual(Glyph.pixelSize(points: 38, scale: 3), 128)    // 114 px
        XCTAssertEqual(Glyph.pixelSize(points: 104, scale: 2), 256)   // 208 px
        XCTAssertEqual(Glyph.pixelSize(points: 400, scale: 2), 256)   // além do maior: usa o maior
    }

    func testMaintenanceInfoCoversEveryIconedTask() {
        for id in ["dns", "spotlight", "periodic", "permissions", "purgeable", "ram", "weekly"] {
            let task = try? CMM.decode(MaintenanceTask.self, from: Data(#"{"id":"\#(id)","description":"x","needs_root":true}"#.utf8))
            XCTAssertNotNil(task)
            XCTAssertNotEqual(MaintenanceInfo.of(task!).title, "x")
        }
    }
}
