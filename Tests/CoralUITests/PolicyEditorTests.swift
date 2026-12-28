import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private let home = "/Users/ada"

private func policy(_ text: String) throws -> Policy {
    try Policy(data: Data(text.utf8), home: home)
}

private let baseText = """
    statement = "Be kind."
    [judge]
    omp = "/opt/tools/bin/omp"
    model = "@judge"
    timeout_seconds = 20
    [[block]]
    reason = "telemetry"
    hosts = ["metrics.example"]
    """

@Suite struct PolicyEditorDiffTests {
    @Test("diff names judge changes, undecided, statement and entry counts")
    func diffLines() throws {
        let current = try policy(baseText)
        let changed = try policy(
            baseText
                .replacingOccurrences(of: "Be kind.", with: "Be strict.")
                .replacingOccurrences(of: "\"@judge\"", with: "\"example/fast-1\"")
                .replacingOccurrences(of: "timeout_seconds = 20", with: "timeout_seconds = 45")
                + "\n[[allow]]\nreason = \"code\"\nprograms = [\"/opt/tool\"]\nhosts = [\"code.example\"]\n")
        let lines = PolicyEditorModel.diffLines(from: current, to: changed)
        #expect(lines.contains { $0.hasPrefix("Judge model:") })
        #expect(lines.contains { $0.hasPrefix("Judge timeout:") })
        #expect(lines.contains { $0.hasPrefix("Statement:") })
        #expect(lines.contains { $0 == "Allow entries: 0 -> 1" })
        #expect(PolicyEditorModel.diffLines(from: current, to: current).isEmpty)
    }

    @Test("fallback appear and disappear are named with None")
    func fallbackDiff() throws {
        let current = try policy(baseText)
        let withFallback = try policy(
            baseText.replacingOccurrences(
                of: "timeout_seconds", with: "fallback_model = \"example/slow-1\"\ntimeout_seconds"))
        #expect(
            PolicyEditorModel.diffLines(from: current, to: withFallback)
                .contains("Fallback model: None -> example/slow-1"))
        #expect(
            PolicyEditorModel.diffLines(from: withFallback, to: current)
                .contains("Fallback model: example/slow-1 -> None"))
    }
}

@Suite struct LivePolicyEditorClientTests {
    private func scratch() throws -> (TemporaryFolder, CoralPaths, String) {
        let folder = try TemporaryFolder()
        let homeURL = folder.url
        let paths = CoralPaths(home: homeURL)
        try FileManager.default.createDirectory(
            at: paths.policy.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (folder, paths, homeURL.path(percentEncoded: false))
    }

    @Test("missing file loads the starter draft; check parses it")
    func missingLoadsStarter() throws {
        let (folder, paths, homePath) = try scratch()
        defer { _ = folder }
        let snapshot = try LivePolicyEditorClient.load(paths: paths, home: homePath)
        #expect(snapshot.loadedText == nil)
        #expect(snapshot.text == StarterPolicy.text)
        let checked = try LivePolicyEditorClient.check(
            text: snapshot.text, paths: paths, home: homePath)
        #expect(checked.policy.statement.contains("Allow what a program needs"))
        #expect(checked.lines.contains { $0.contains("on_undecided") })
    }

    @Test("apply writes through the validated path, keeps a numbered backup, reparses")
    func applyWritesAndBacksUp() throws {
        let (folder, paths, homePath) = try scratch()
        defer { _ = folder }
        try PrivateFile.write(Data(baseText.utf8), to: paths.policy)
        let edited = baseText.replacingOccurrences(of: "\"@judge\"", with: "\"example/fast-1\"")
        try LivePolicyEditorClient.apply(
            text: edited, expected: baseText, paths: paths, home: homePath)
        let reloaded = try LivePolicyEditorClient.load(paths: paths, home: homePath)
        #expect(reloaded.policy?.judge.model == "example/fast-1")
        let policyFolder = paths.policy.deletingLastPathComponent()
        let names =
            (try? FileManager.default.contentsOfDirectory(atPath: policyFolder.path(percentEncoded: false)))
            ?? []
        #expect(names.contains("policy.toml.backup-1"))
        #expect(!names.contains { $0.contains(".tmp") })
    }

    @Test("invalid draft and stale expected text are refused with the file unchanged")
    func refusals() throws {
        let (folder, paths, homePath) = try scratch()
        defer { _ = folder }
        try PrivateFile.write(Data(baseText.utf8), to: paths.policy)
        #expect(throws: CommandError.self) {
            _ = try LivePolicyEditorClient.check(
                text: "model = [\n", paths: paths, home: homePath)
        }
        #expect(throws: CommandError.self) {
            try LivePolicyEditorClient.apply(
                text: baseText, expected: "someone else's edit", paths: paths, home: homePath)
        }
        #expect(throws: CommandError.self) {
            try LivePolicyEditorClient.apply(
                text: "not = [valid", expected: baseText, paths: paths, home: homePath)
        }
        let after = try LivePolicyEditorClient.load(paths: paths, home: homePath)
        #expect(after.text == baseText)
    }

    @Test("an unparseable file on disk loads its text with the problem named")
    func invalidOnDisk() throws {
        let (folder, paths, homePath) = try scratch()
        defer { _ = folder }
        try PrivateFile.write(Data("statement = 1\n".utf8), to: paths.policy)
        let snapshot = try LivePolicyEditorClient.load(paths: paths, home: homePath)
        #expect(snapshot.policy == nil)
        #expect(snapshot.problem?.contains("statement") == true)
        #expect(snapshot.loadedText == "statement = 1\n")
    }
}

private final class FakePolicyEditorClient: PolicyEditorReading, @unchecked Sendable {
    struct State: Sendable {
        var text: String
        var applyFails = false
        var applied: [String] = []
    }

    private let state: Locked<State>

    init(text: String) {
        state = Locked(State(text: text))
    }

    var applied: [String] { state.value.applied }

    func update(_ mutate: (inout State) -> Void) { state.update(mutate) }

    func load() async throws -> PolicyEditorSnapshot {
        let text = state.value.text
        return PolicyEditorSnapshot(
            text: text, loadedText: text, policy: try? policy(text), problem: nil, path: "/tmp/policy.toml")
    }

    func check(text: String) async throws -> PolicyCheckResult {
        PolicyCheckResult(lines: ["ok"], policy: try policy(text))
    }

    func apply(text: String, expected: String?) async throws {
        if state.value.applyFails { throw CommandError("conflict on disk") }
        state.update {
            $0.applied.append(text)
            $0.text = text
        }
    }
}

private struct NoopJudgeClient: JudgeReading {
    func snapshot() async throws -> JudgeSnapshot { JudgeSnapshot() }
    func catalog(omp: String) async throws -> [CatalogModel] { [] }
    func probe(settings: JudgeSettings) async throws -> JudgeProbeResult {
        throw JudgeProbeError(kind: .invalid, message: "unused")
    }
    func apply(model: String, fallback: String?) async throws {}
}

private struct NoopRulesClient: RulesReading {
    func snapshot() async throws -> RulesSnapshot { RulesSnapshot() }
}

@Suite @MainActor struct PolicyEditorStoreTests {
    @Test("load seeds draft, check then edit clears the check, apply reloads clean")
    func lifecycle() async throws {
        let client = FakePolicyEditorClient(text: baseText)
        let store = CoralStore(
            rulesClient: NoopRulesClient(), judgeClient: NoopJudgeClient(),
            policyEditorClient: client)
        await store.loadPolicyEditor()
        #expect(store.policyDraft == baseText)
        #expect(store.policyEditorDirty == false)

        store.setPolicyDraft(baseText.replacingOccurrences(of: "\"@judge\"", with: "\"example/fast-1\""))
        #expect(store.policyEditorDirty)
        #expect(store.policyEditorCanApply == false)
        await store.checkPolicyEditor()
        #expect(store.policyEditorCanApply)
        store.setPolicyDraft(baseText)
        #expect(store.policyEditorCanApply == false)
        #expect(store.policyCheckLines == nil)

        store.setPolicyDraft(baseText.replacingOccurrences(of: "\"@judge\"", with: "\"example/fast-1\""))
        await store.checkPolicyEditor()
        await store.applyPolicyEditor()
        #expect(client.applied.count == 1)
        #expect(store.policyEditorDirty == false)
        #expect(store.policyDraft?.contains("example/fast-1") == true)
    }

    @Test("a failed apply keeps the draft and the problem")
    func applyFailureKeepsDraft() async throws {
        let client = FakePolicyEditorClient(text: baseText)
        client.update { $0.applyFails = true }
        let store = CoralStore(
            rulesClient: NoopRulesClient(), judgeClient: NoopJudgeClient(),
            policyEditorClient: client)
        await store.loadPolicyEditor()
        store.setPolicyDraft(baseText.replacingOccurrences(of: "\"@judge\"", with: "\"example/fast-1\""))
        await store.checkPolicyEditor()
        await store.applyPolicyEditor()
        #expect(store.policyEditorProblem?.contains("conflict") == true)
        #expect(store.policyDraft?.contains("example/fast-1") == true)
        store.discardPolicyDraft()
        #expect(store.policyDraft == baseText)
        #expect(store.policyEditorProblem == nil)
    }
}
