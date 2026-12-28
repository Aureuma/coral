import CoralCore
import Foundation
import Testing

private let home = "/Users/ada"

private func patchedPolicy(_ text: String, model: String, fallback: String?) throws -> Policy {
    let data = try JudgePolicyEdit.patch(
        data: Data(text.utf8), home: home, model: model, fallback: fallback)
    return try Policy(data: data, home: home)
}

@Suite struct JudgePolicyEditTests {
    @Test("replacing model and inserting fallback keeps every other field")
    func replaceAndInsert() throws {
        let text = """
            statement = "Keep me."
            [judge]
            omp = "/opt/tools/bin/omp"
            model = "@judge" # the role
            timeout_seconds = 30
            [[block]]
            reason = "telemetry"
            hosts = ["metrics.example"]
            """
        let policy = try patchedPolicy(
            text, model: "example/fast-1", fallback: "example/slow-1")
        #expect(policy.judge.model == "example/fast-1")
        #expect(policy.judge.fallbackModel == "example/slow-1")
        #expect(policy.judge.omp == "/opt/tools/bin/omp")
        #expect(policy.judge.timeoutSeconds == 30)
        #expect(policy.statement == "Keep me.")
        #expect(policy.block.first?.reason == "telemetry")
        let data = try JudgePolicyEdit.patch(
            data: Data(text.utf8), home: home, model: "example/fast-1", fallback: nil)
        #expect(String(decoding: data, as: UTF8.self).contains("# the role"))
    }

    @Test("removing the fallback deletes only its line, replacing keeps the line")
    func fallbackEdit() throws {
        let text = """
            [judge]
            model = "example/fast-1"
            fallback_model = "example/old-1"
            """
        #expect(try patchedPolicy(text, model: "example/fast-2", fallback: nil).judge.fallbackModel == nil)
        #expect(
            try patchedPolicy(text, model: "example/fast-2", fallback: "example/new-1")
                .judge.fallbackModel == "example/new-1")
        let without = try JudgePolicyEdit.patch(
            data: Data(text.utf8), home: home, model: "example/fast-2", fallback: nil)
        let lines = String(decoding: without, as: UTF8.self).components(separatedBy: "\n")
        #expect(!lines.contains { $0.contains("fallback_model") })
        #expect(lines.contains { $0.contains("example/fast-2") })
    }

    @Test("a missing judge table is appended, a quoted key is patched")
    func appendAndQuoted() throws {
        let appended = try patchedPolicy(
            "statement = \"hi\"\n", model: "example/fast-1", fallback: "example/slow-1")
        #expect(appended.judge.model == "example/fast-1")
        #expect(appended.judge.fallbackModel == "example/slow-1")
        let quoted = try patchedPolicy(
            "[judge]\n\"model\" = \"@judge\"\n", model: "example/fast-1", fallback: nil)
        #expect(quoted.judge.model == "example/fast-1")
    }

    @Test("invalid selectors and a fallback equal to the primary are refused")
    func invalid() {
        let text = "[judge]\nmodel = \"@judge\"\n"
        for bad in ["", "noslash", "a//b", "a/b c", "a/", "/b"] {
            #expect(throws: PolicyError.self) {
                _ = try JudgePolicyEdit.patch(
                    data: Data(text.utf8), home: home, model: bad, fallback: nil)
            }
        }
        #expect(throws: PolicyError.self) {
            _ = try JudgePolicyEdit.patch(
                data: Data(text.utf8), home: home, model: "example/fast-1", fallback: "example/fast-1")
        }
        #expect(JudgePolicyEdit.cleanedSelector("  example/fast-1  ") == "example/fast-1")
        #expect(JudgePolicyEdit.cleanedSelector("@judge") == "@judge")
        #expect(JudgePolicyEdit.cleanedSelector("provider/a/b") == "provider/a/b")
    }

    @Test("a dotted judge table is refused rather than rewritten")
    func dottedRefused() {
        let text = "judge.model = \"@judge\"\n"
        #expect(throws: PolicyError.self) {
            _ = try JudgePolicyEdit.patch(
                data: Data(text.utf8), home: home, model: "example/fast-1", fallback: nil)
        }
    }
}
