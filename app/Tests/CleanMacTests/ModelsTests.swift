import XCTest
@testable import CleanMac

@MainActor
final class ModelsTests: XCTestCase {
    private func item(_ group: String, _ path: String, _ size: Int64, note: String?) throws -> ScanItem {
        let noteJSON = note.map { "\"\($0)\"" } ?? "null"
        return try CMM.decode(ScanItem.self, from: Data("""
        {"group":"\(group)","path":"\(path)","size":\(size),"risk":"review","needs_root":false,"note":\(noteJSON)}
        """.utf8))
    }

    private func sample() throws -> [ScanItem] {
        [try item("Local Models — Ollama", "/h/.ollama/models/manifests/llama3", 4000, note: "llama3:8b (5 blobs)"),
         try item("Local Models — Hugging Face", "/h/.cache/huggingface/hub/models--org--foo", 9000,
                  note: "org/foo (unique blob bytes; shared blobs may be counted once per model)"),
         try item("Local Models — LM Studio", "/h/.lmstudio/models/pub/m/file.gguf", 2000, note: "pub/m/file.gguf"),
         try item("Outra coisa", "/x", 1, note: nil)]
    }

    func testParseOriginsNamesAndOrder() throws {
        let models = ModelsModel.parse(try sample())
        XCTAssertEqual(models.map(\.origin), [.huggingFace, .ollama, .lmStudio])   // maior primeiro; grupo estranho ignorado
        XCTAssertEqual(models.map(\.name), ["org/foo", "llama3:8b", "pub/m/file.gguf"])
    }

    func testNameFallsBackToFileName() throws {
        let m = try XCTUnwrap(LocalModel(try item("Local Models — Ollama", "/a/b/c", 1, note: nil)))
        XCTAssertEqual(m.name, "c")
    }

    func testSelectionStates() throws {
        let m = ModelsModel()
        m.models = ModelsModel.parse(try sample())
        XCTAssertEqual(m.state(of: .ollama), .off)
        m.toggle(m.models[0])
        XCTAssertEqual(m.state(of: m.models[0].origin), .on)
        m.toggle(.ollama)
        XCTAssertEqual(m.selected.count, 2)
        XCTAssertEqual(m.selectedSize, 13000)
        m.toggle(.ollama)
        XCTAssertEqual(m.state(of: .ollama), .off)
    }

    func testRemoveArgs() {
        XCTAssertEqual(CMM.removeModelArgs("/p", permanent: false), ["models", "remove", "/p", "--yes"])
        XCTAssertEqual(CMM.removeModelArgs("/p", permanent: true), ["models", "remove", "/p", "--yes", "--permanent"])
    }

    func testRealModelListDecodes() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let items = try await CMM.models().items       // só leitura
        XCTAssertTrue(items.allSatisfy { ModelOrigin(group: $0.group) != nil })
    }

    /// Remove um modelo com nome contido no de outro, usando HOME e Lixeira falsos dentro do projeto.
    func testRemoveExactModelInIsolatedHome() async throws {
        try XCTSkipIf(CMM.binaryURL == nil, "cmm não compilado")
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let root = repo.appendingPathComponent("target/cmm-swift-test-\(UUID().uuidString)")
        let home = root.appendingPathComponent("home"), trash = root.appendingPathComponent("trash")
        let hub = home.appendingPathComponent(".cache/huggingface/hub")
        let fm = FileManager.default
        for (name, kb) in [("foo", 64), ("foo-bar", 128)] {
            let dir = hub.appendingPathComponent("models--org--\(name)")
            try fm.createDirectory(at: dir.appendingPathComponent("blobs"), withIntermediateDirectories: true)
            try fm.createDirectory(at: dir.appendingPathComponent("snapshots/rev1"), withIntermediateDirectories: true)
            try Data(count: kb * 1024).write(to: dir.appendingPathComponent("blobs/b"))
            try fm.createSymbolicLink(atPath: dir.appendingPathComponent("snapshots/rev1/model.bin").path,
                                      withDestinationPath: "../../blobs/b")
        }
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        let oldHome = getenv("HOME").map { String(cString: $0) }
        setenv("HOME", home.path, 1); setenv("CMM_TRASH_DIR", trash.path, 1)
        defer {
            if let oldHome { setenv("HOME", oldHome, 1) }
            unsetenv("CMM_TRASH_DIR")
            try? fm.removeItem(at: root)
        }

        let listed = ModelsModel.parse(try await CMM.models().items)
        XCTAssertEqual(Set(listed.map(\.name)), ["org/foo", "org/foo-bar"])

        let foo = try XCTUnwrap(listed.first { $0.name == "org/foo" })
        let entries = try await CMM.removeModel(foo.id, permanent: false)
        XCTAssertTrue(entries.allSatisfy(\.ok))
        XCTAssertEqual(entries.first?.path, foo.id)
        XCTAssertFalse(fm.fileExists(atPath: hub.appendingPathComponent("models--org--foo").path))
        XCTAssertTrue(fm.fileExists(atPath: hub.appendingPathComponent("models--org--foo-bar").path))
    }
}
