import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private final class FakeJudgeClient: JudgeReading, @unchecked Sendable {
    struct State: Sendable {
        var model = "example/a-1"
        var fallback: String?
        var catalog: [CatalogModel] = []
        var catalogError: String?
        var probeResult: JudgeProbeResult?
        var probeError: String?
        var applyFails = false
        var applied: [(String, String?)] = []
    }

    private let state: Locked<State>

    init() {
        state = Locked(State())
    }

    var applied: [(String, String?)] { state.value.applied }

    func update(_ mutate: (inout State) -> Void) { state.update(mutate) }

    private func policy() -> Policy? {
        var text = "[judge]\nomp = \"/opt/tools/bin/omp\"\nmodel = \"\(state.value.model)\"\n"
        if let fallback = state.value.fallback {
            text += "fallback_model = \"\(fallback)\"\n"
        }
        text += "timeout_seconds = 20\n"
        return try? Policy(data: Data(text.utf8), home: "/Users/ada")
    }

    func snapshot() async throws -> JudgeSnapshot {
        var snapshot = JudgeSnapshot()
        snapshot.policy = policy()
        return snapshot
    }

    func catalog(omp: String) async throws -> [CatalogModel] {
        if let error = state.value.catalogError { throw CommandError(error) }
        return state.value.catalog
    }

    func probe(settings: JudgeSettings) async throws -> JudgeProbeResult {
        if let error = state.value.probeError {
            throw JudgeProbeError(kind: .invalid, message: error)
        }
        guard let result = state.value.probeResult else {
            throw JudgeProbeError(kind: .invalid, message: "no fake result")
        }
        return result
    }

    func apply(model: String, fallback: String?) async throws {
        if state.value.applyFails { throw CommandError("conflict: policy changed on disk") }
        state.update {
            $0.applied.append((model, fallback))
            $0.model = model
            $0.fallback = fallback
        }
    }
}

@MainActor
private func waitForTest(_ store: CoralStore) async -> JudgeTestState {
    for _ in 0..<100 {
        if store.judgeTest != .running { return store.judgeTest }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return store.judgeTest
}

@Suite @MainActor struct JudgeStoreTests {
    @Test("refresh seeds the draft from the saved choices and starts clean")
    func refreshSeedsDraft() async {
        let store = CoralStore(judgeClient: FakeJudgeClient())
        await store.refreshJudge()
        #expect(store.judgeDraftModel == "example/a-1")
        #expect(store.judgeDraftFallback == nil)
        #expect(store.judgeDirty == false)
    }

    @Test("edits mark the draft dirty, clear test results, and revert restores")
    func editAndRevert() async {
        let client = FakeJudgeClient()
        client.update {
            $0.probeResult = JudgeProbeResult(
                selector: "example/a-1", fallbackUsed: false,
                scores: Scores(telemetry: 0.1, forbidden: 0.2, expected: 0.8, known: 0.9))
        }
        let store = CoralStore(judgeClient: client)
        await store.refreshJudge()
        store.runJudgeTest()
        let done = await waitForTest(store)
        #expect(done != .idle)
        store.setJudgeDraft(model: "example/a-1", fallback: "example/b-1")
        #expect(store.judgeDirty)
        #expect(store.judgeTest == .idle)
        store.revertJudgeDraft()
        #expect(store.judgeDirty == false)
        #expect(store.judgeDraftFallback == nil)
    }

    @Test("a failed test question reports its failure")
    func testFails() async {
        let client = FakeJudgeClient()
        client.update { $0.probeError = "The judge took too long to answer." }
        let store = CoralStore(judgeClient: client)
        await store.refreshJudge()
        store.runJudgeTest()
        let state = await waitForTest(store)
        #expect(state == .failed("The judge took too long to answer."))
    }

    @Test("apply writes through the client and reloads the saved choices")
    func applySuccess() async {
        let client = FakeJudgeClient()
        let store = CoralStore(judgeClient: client)
        await store.refreshJudge()
        store.setJudgeDraft(model: "example/b-1", fallback: "example/c-1")
        await store.applyJudge()
        #expect(client.applied.count == 1)
        #expect(client.applied.first?.0 == "example/b-1")
        #expect(client.applied.first?.1 == "example/c-1")
        #expect(store.judgeDirty == false)
        #expect(store.judgeDraftModel == "example/b-1")
        #expect(store.judgeDraftFallback == "example/c-1")
        #expect(store.judgeApplyProblem == nil)
    }

    @Test("a failed apply keeps the draft and reports the problem")
    func applyFails() async {
        let client = FakeJudgeClient()
        client.update { $0.applyFails = true }
        let store = CoralStore(judgeClient: client)
        await store.refreshJudge()
        store.setJudgeDraft(model: "example/b-1", fallback: nil)
        await store.applyJudge()
        #expect(store.judgeApplyProblem?.contains("conflict") == true)
        #expect(store.judgeDraftModel == "example/b-1")
        #expect(store.judgeDirty)
    }

    @Test("catalog loads once per call and a failure is kept without losing selections")
    func catalogStates() async {
        let client = FakeJudgeClient()
        client.update {
            $0.catalog = [CatalogModel(selector: "example/a-1", provider: "example", name: "A One")]
            $0.catalogError = "catalog unavailable"
        }
        let store = CoralStore(judgeClient: client)
        await store.refreshJudge()
        await store.loadJudgeCatalog()
        #expect(store.judgeCatalogProblem?.contains("catalog unavailable") == true)
        #expect(store.judgeDraftModel == "example/a-1")
        client.update { $0.catalogError = nil }
        await store.loadJudgeCatalog()
        #expect(store.judgeCatalog.map(\.selector) == ["example/a-1"])
        #expect(store.judgeCatalogProblem == nil)
    }
}
