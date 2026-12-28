import CoralCore
import Foundation

/// The answer to one Test Question: which selector answered, whether the fallback had to,
/// and the four scores.
public struct JudgeProbeResult: Equatable, Sendable {
    public var selector: String
    public var fallbackUsed: Bool
    public var scores: Scores

    public init(selector: String, fallbackUsed: Bool, scores: Scores) {
        self.selector = selector
        self.fallbackUsed = fallbackUsed
        self.scores = scores
    }
}

/// Why a Test Question did not answer, in words an owner can act on. No raw provider
/// output is carried through; the gateway's own short message is kept cleaned and capped.
public struct JudgeProbeError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Kind: String, Equatable, Sendable {
        case launch, access, timeout, invalid
    }

    public var kind: Kind
    public var message: String

    public var description: String { message }

    public init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }

    static func categorize(_ raw: String) -> JudgeProbeError {
        let cleaned = String(DisplayText.clean(raw).prefix(200))
        let lowered = cleaned.lowercased()
        if lowered.hasPrefix("failed to start") || lowered.contains("no such file") {
            return JudgeProbeError(
                kind: .launch, message: "The judge program could not be started. \(cleaned)")
        }
        if lowered.contains("timed out") || lowered.contains("timeout") {
            return JudgeProbeError(
                kind: .timeout, message: "The judge took too long to answer. \(cleaned)")
        }
        if lowered.contains("permission") || lowered.contains("access")
            || lowered.contains("denied") || lowered.contains("not authorized")
            || lowered.contains("unauthorized")
        {
            return JudgeProbeError(
                kind: .access, message: "The judge could not be reached with its access. \(cleaned)")
        }
        return JudgeProbeError(
            kind: .invalid, message: "The judge gave no usable answer. \(cleaned)")
    }
}

/// One Test Question against the fixed `coral doctor` example, through the same gateway
/// the listener uses. The primary runs first with no fallback of its own; only when it
/// does not answer does the configured fallback try, so the answering selector is known.
/// This tests scoring only: it creates no decision or LuLu rule and never presses.
public enum JudgeProbe {
    public static let exampleQuery = JudgeQuery(
        program: "coral doctor", path: "coral doctor", signer: .unsigned, host: "example.com",
        port: 443, statement: "", about: "")

    public static func test(
        settings: JudgeSettings,
        makeJudge: (JudgeSettings) -> any Judge = { JudgeGateway(settings: $0) }
    ) async throws -> JudgeProbeResult {
        var primary = settings
        primary.fallbackModel = nil
        let first = try await run(primary, fallbackUsed: false, makeJudge: makeJudge)
        switch first {
        case .answered(let result):
            return result
        case .failed(let error):
            guard let fallback = settings.fallbackModel, !fallback.isEmpty else { throw error }
            var second = settings
            second.model = fallback
            second.fallbackModel = nil
            let attempt = try await run(second, fallbackUsed: true, makeJudge: makeJudge)
            switch attempt {
            case .answered(let result):
                return result
            case .failed(let fallbackError):
                throw fallbackError
            }
        }
    }

    private enum Attempt {
        case answered(JudgeProbeResult)
        case failed(JudgeProbeError)
    }

    private static func run(
        _ settings: JudgeSettings, fallbackUsed: Bool,
        makeJudge: (JudgeSettings) -> any Judge
    ) async throws -> Attempt {
        let judge = makeJudge(settings)
        let outcomes = await withTaskCancellationHandler {
            await judge.judge([exampleQuery])
        } onCancel: {
            if let gateway = judge as? JudgeGateway {
                Task { await gateway.shutdown() }
            }
        }
        if let gateway = judge as? JudgeGateway { await gateway.shutdown() }
        if Task.isCancelled { throw CancellationError() }
        switch outcomes.first {
        case .scores(let scores):
            return .answered(
                JudgeProbeResult(
                    selector: settings.model, fallbackUsed: fallbackUsed, scores: scores))
        case .failed(let message):
            return .failed(JudgeProbeError.categorize(message))
        case .dropped(let message):
            return .failed(JudgeProbeError.categorize(message))
        case nil:
            return .failed(
                JudgeProbeError(
                    kind: .invalid, message: "The judge gave no usable answer."))
        }
    }
}
