import CoralCore
import Foundation
import Testing

@testable import CoralMac

private struct FakeJudge: Judge {
    var outcome: JudgeOutcome

    func judge(_ queries: [JudgeQuery]) async -> [JudgeOutcome] {
        queries.map { _ in outcome }
    }

    func prepare() async {}
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var settingsSeen: [JudgeSettings] = []

    func record(_ settings: JudgeSettings) {
        lock.lock()
        settingsSeen.append(settings)
        lock.unlock()
    }
}

private func probeSettings(model: String = "example/fast-1", fallback: String? = nil) -> JudgeSettings {
    var settings = JudgeSettings()
    settings.model = model
    settings.fallbackModel = fallback
    return settings
}

private let scores = Scores(telemetry: 0.1, forbidden: 0.2, expected: 0.8, known: 0.9)

@Suite struct JudgeProbeTests {
    @Test("the primary answers and is reported with its selector")
    func primaryAnswers() async throws {
        let recorder = Recorder()
        let result = try await JudgeProbe.test(settings: probeSettings(fallback: "example/slow-1")) {
            settings in
            recorder.record(settings)
            return FakeJudge(outcome: .scores(scores))
        }
        #expect(result.selector == "example/fast-1")
        #expect(result.fallbackUsed == false)
        #expect(result.scores == scores)
        #expect(recorder.settingsSeen.count == 1)
        #expect(recorder.settingsSeen.first?.fallbackModel == nil)
    }

    @Test("a failed primary falls back and reports the fallback selector")
    func fallbackAnswers() async throws {
        let recorder = Recorder()
        let result = try await JudgeProbe.test(settings: probeSettings(fallback: "example/slow-1")) {
            settings in
            recorder.record(settings)
            if settings.model == "example/fast-1" {
                return FakeJudge(outcome: .failed("failed to start judge omp: no such file"))
            }
            return FakeJudge(outcome: .scores(scores))
        }
        #expect(result.selector == "example/slow-1")
        #expect(result.fallbackUsed == true)
        #expect(recorder.settingsSeen.count == 2)
        #expect(recorder.settingsSeen.last?.model == "example/slow-1")
    }

    @Test("no fallback keeps the primary failure, categorized without raw output")
    func noFallback() async {
        do {
            _ = try await JudgeProbe.test(settings: probeSettings()) { _ in
                FakeJudge(outcome: .dropped("request timed out"))
            }
            #expect(Bool(false))
        } catch let error as JudgeProbeError {
            #expect(error.kind == .timeout)
        } catch {
            #expect(Bool(false))
        }
    }

    @Test("failure messages categorize launch, access and invalid answers")
    func categorize() {
        #expect(JudgeProbeError.categorize("failed to start judge omp-x: no such file").kind == .launch)
        #expect(JudgeProbeError.categorize("permission denied by the system").kind == .access)
        #expect(JudgeProbeError.categorize("the answer was not JSON").kind == .invalid)
        #expect(JudgeProbe.exampleQuery.host == "example.com")
        #expect(JudgeProbe.exampleQuery.port == 443)
    }
}
