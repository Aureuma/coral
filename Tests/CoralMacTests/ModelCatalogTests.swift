import CoralCore
import CoralTestSupport
import Foundation
import Testing

@testable import CoralMac

private let catalogJSON = """
    {"models":[
      {"selector":"zeta/one","provider":"zeta","kind":"chat","id":"one","name":"One"},
      {"selector":"alpha/two","provider":"alpha","kind":"chat","id":"two","name":"Two"},
      {"selector":"alpha/two","provider":"alpha","kind":"chat","id":"two","name":"Two Again"},
      {"selector":"alpha/emb","provider":"alpha","kind":"embedding","id":"emb","name":"Embed"},
      {"provider":"alpha","kind":"chat","id":"none","name":"No Selector"},
      {"selector":"beta/three","kind":"chat","id":"three"}
    ]}
    """

@Suite struct ModelCatalogTests {
    @Test("parsing keeps chat models, dedupes by selector and sorts by provider")
    func parse() throws {
        let models = try ModelCatalog.parse(Data(catalogJSON.utf8))
        #expect(models.map(\.selector) == ["alpha/two", "beta/three", "zeta/one"])
        #expect(models.first?.name == "Two")
        #expect(models[1].provider == "beta")
        #expect(models[1].name == "three")
    }

    @Test("unreadable catalog data throws instead of reading as empty")
    func parseGarbage() {
        #expect(throws: CommandError.self) { try ModelCatalog.parse(Data("not json".utf8)) }
        #expect(throws: CommandError.self) { try ModelCatalog.parse(Data("{}".utf8)) }
    }

    @Test("loading through a fake judge program parses its answer")
    func loadFake() async throws {
        let folder = try TemporaryFolder()
        let script = folder.url.appending(path: "fake-omp")
        try Data("#!/bin/sh\ncat <<'EOF'\n\(catalogJSON)\nEOF\n".utf8).write(to: script)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: script.path(percentEncoded: false))
        let models = try await ModelCatalog.load(omp: script.path(percentEncoded: false))
        #expect(models.map(\.selector) == ["alpha/two", "beta/three", "zeta/one"])
    }

    @Test("a missing judge program fails to load")
    func loadMissing() async {
        await #expect(throws: CommandError.self) {
            _ = try await ModelCatalog.load(omp: "/nonexistent/omp-nope-xyz")
        }
    }
}
