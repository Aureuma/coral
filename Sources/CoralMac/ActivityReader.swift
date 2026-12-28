import CoralCore
import Darwin
import Foundation

/// Recent listener decisions, newest first, with the malformed lines skipped on the way.
public struct RecentAlerts: Equatable, Sendable {
    public var records: [LogRecord] = []
    public var damagedLines = 0

    public init() {}
}

/// Reads the tail of `listen-log.jsonl` and its rotated `.1` through `LogRecord`. Notices are
/// excluded. A trailing line with no newline is a partial write and is dropped, never counted.
/// Reading never writes, creates or rotates a file.
public enum ActivityReader {
    /// The newest `limit` decisions across the current log and, only if the current one runs
    /// short, its rotated predecessor.
    public static func recent(limit: Int, paths: CoralPaths) throws -> RecentAlerts {
        let current = paths.decisionLog
        return try recent(limit: limit, current: current, rotated: RotatingFile(url: current).oldURL)
    }

    public static func recent(limit: Int, current: URL, rotated: URL) throws -> RecentAlerts {
        guard limit > 0 else { return RecentAlerts() }
        var result = try tail(url: current, limit: limit)
        if result.records.count < limit {
            let older = try tail(url: rotated, limit: limit - result.records.count)
            result.records += older.records
            result.damagedLines += older.damagedLines
        }
        return result
    }

    /// Every decision in the current log and its rotated predecessor, newest first, with the
    /// malformed lines counted across both. For screens that filter and page the whole set.
    public static func all(paths: CoralPaths) throws -> RecentAlerts {
        let current = paths.decisionLog
        return try all(current: current, rotated: RotatingFile(url: current).oldURL)
    }

    public static func all(current: URL, rotated: URL) throws -> RecentAlerts {
        var result = try tail(url: current, limit: nil)
        let older = try tail(url: rotated, limit: nil)
        result.records += older.records
        result.damagedLines += older.damagedLines
        return result
    }

    private static func tail(url: URL, limit: Int?) throws -> RecentAlerts {
        var result = RecentAlerts()
        let file = Darwin.open(url.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard file >= 0 else {
            if errno == ENOENT { return result }
            throw PrivateFile.failure()
        }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw PrivateFile.failure() }
        var remaining = Int(info.st_size)
        guard remaining > 0 else { return result }
        var lastByte: UInt8 = 0
        guard pread(file, &lastByte, 1, Int64(remaining - 1)) == 1 else {
            throw PrivateFile.failure()
        }
        let endsWithNewline = lastByte == UInt8(ascii: "\n")
        var suffix = Data()
        let decoder = JSONDecoder()
        while remaining > 0 {
            let count = min(64 * 1024, remaining)
            remaining -= count
            var chunk = Data(count: count)
            let read = chunk.withUnsafeMutableBytes { buffer in
                Darwin.pread(file, buffer.baseAddress!, count, Int64(remaining))
            }
            guard read == count else { throw PrivateFile.failure() }
            suffix = chunk + suffix
            let parsed = parse(suffix, endsWithNewline: endsWithNewline, limit: limit, decoder: decoder)
            result = parsed
            if let limit, parsed.records.count >= limit { return result }
            if remaining == 0 { return result }
        }
        return result
    }

    private static func parse(
        _ suffix: Data, endsWithNewline: Bool, limit: Int?, decoder: JSONDecoder
    ) -> RecentAlerts {
        var result = RecentAlerts()
        var data = suffix
        if !endsWithNewline, let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) {
            data = data[...lastNewline]
        } else if !endsWithNewline {
            return result
        }
        let lines = data.split(separator: UInt8(ascii: "\n"))
        for line in lines.reversed() {
            if let limit, result.records.count >= limit { break }
            guard let record = try? decoder.decode(LogRecord.self, from: Data(line)) else {
                result.damagedLines += 1
                continue
            }
            if record.verdict == .notice { continue }
            result.records.append(record)
        }
        return result
    }
}
