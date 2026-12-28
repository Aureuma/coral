import CoralCore
import Foundation

/// One chat model the configured judge program offers, as `omp models --json` lists it.
public struct CatalogModel: Hashable, Sendable {
    public var selector: String
    public var provider: String
    public var name: String

    public init(selector: String, provider: String, name: String) {
        self.selector = selector
        self.provider = provider
        self.name = name
    }
}

/// The judge program's model catalog, asked of the configured executable itself (never a
/// provider API), under the gateway's restricted environment, bounded in size and time.
/// Stderr is discarded; failures say only that the catalog could not be read.
public enum ModelCatalog {
    static let maximumBytes = 8 * 1024 * 1024
    static let timeout: TimeInterval = 15

    /// Chat models only, deduplicated by selector, sorted by provider then selector.
    public static func parse(_ data: Data) throws -> [CatalogModel] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw CommandError("the judge program returned a model catalog that could not be read")
        }
        let entries: [[String: Any]]
        if let dictionary = object as? [String: Any], let models = dictionary["models"] as? [[String: Any]] {
            entries = models
        } else if let models = object as? [[String: Any]] {
            entries = models
        } else {
            throw CommandError("the judge program returned a model catalog that could not be read")
        }
        var seen: Set<String> = []
        var models: [CatalogModel] = []
        for entry in entries {
            guard entry["kind"] as? String == "chat",
                let rawSelector = entry["selector"] as? String
            else { continue }
            let selector = DisplayText.clean(rawSelector)
            guard !selector.isEmpty, seen.insert(selector).inserted else { continue }
            let providerText = (entry["provider"] as? String).map { DisplayText.clean($0) } ?? ""
            let provider =
                providerText.isEmpty
                ? String(selector.split(separator: "/").first ?? "")
                : providerText
            let nameText = (entry["name"] as? String).map { DisplayText.clean($0) } ?? ""
            let idText = (entry["id"] as? String).map { DisplayText.clean($0) } ?? ""
            models.append(
                CatalogModel(
                    selector: selector, provider: provider,
                    name: nameText.isEmpty ? (idText.isEmpty ? selector : idText) : nameText))
        }
        return models.sorted {
            $0.provider != $1.provider ? $0.provider < $1.provider : $0.selector < $1.selector
        }
    }

    /// Runs `omp models --json` once with the restricted environment the gateway uses,
    /// working directory `/`, at most 8 MiB of output in 15 seconds.
    public static func load(omp: String) async throws -> [CatalogModel] {
        guard let path = JudgeGateway.resolveOmp(omp, pathEnv: JudgeGateway.cleanPath) else {
            throw CommandError(
                "judge program not found: \(DisplayText.clean(omp)); install omp or set [judge] omp")
        }
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = ["models", "--json"]
        process.environment = JudgeGateway.cleanEnvironment(
            from: ProcessInfo.processInfo.environment)
        process.currentDirectoryURL = URL(filePath: "/")
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let box = CatalogBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.resume = { result in continuation.resume(with: result) }
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty { return }
                    box.append(chunk)
                    if box.exceedsLimit {
                        process.terminate()
                        box.finish(
                            with: .failure(
                                CommandError("the judge program returned a model catalog that was too large"))
                        )
                    }
                }
                process.terminationHandler = { _ in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    if box.exceedsLimit { return }
                    if process.terminationStatus == 0 {
                        do {
                            box.finish(with: .success(try parse(box.data)))
                        } catch {
                            box.finish(with: .failure(error))
                        }
                    } else {
                        box.finish(
                            with: .failure(
                                CommandError(
                                    "the judge program could not list its models (exit \(process.terminationStatus))"
                                )))
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                    guard !box.isFinished else { return }
                    process.terminate()
                    box.finish(
                        with: .failure(CommandError("the judge program took too long to list its models")))
                }
                do {
                    try process.run()
                } catch {
                    box.finish(
                        with: .failure(
                            CommandError(
                                "the judge program could not be started: \(DisplayText.clean(omp))")))
                }
            }
        } onCancel: {
            process.terminate()
            box.finish(with: .failure(CancellationError()))
        }
    }

    /// Thread-safe once-only result box for the catalog process callbacks.
    private final class CatalogBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = Data()
        private var finished = false
        var resume: (@Sendable (Result<[CatalogModel], any Error>) -> Void)?

        var data: Data {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        var exceedsLimit: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stored.count > maximumBytes
        }

        var isFinished: Bool {
            lock.lock()
            defer { lock.unlock() }
            return finished
        }

        func append(_ chunk: Data) {
            lock.lock()
            stored.append(chunk)
            lock.unlock()
        }

        func finish(with result: Result<[CatalogModel], any Error>) {
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            let resume = self.resume
            lock.unlock()
            resume?(result)
        }
    }
}
