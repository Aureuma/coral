import CoralCore
import Darwin
import Foundation

/// LuLu's saved rules, read from disk and never written.
public struct LuLuRulesFile: RulesSource {
    public static let path = "/Library/Objective-See/LuLu/rules.plist"

    private static let attempts = 5
    private let load: @Sendable () throws -> [UInt8]
    private let pause: @Sendable () -> Void

    public init(path: String = LuLuRulesFile.path) {
        self.init(
            load: { try Self.contents(of: path) },
            pause: { Thread.sleep(forTimeInterval: 0.25) })
    }

    init(load: @escaping @Sendable () throws -> [UInt8], pause: @escaping @Sendable () -> Void) {
        self.load = load
        self.pause = pause
    }

    /// LuLu may be replacing the file, so a failed read is tried again before it counts.
    public func rules() throws -> [LuLuRule] {
        for _ in 1..<Self.attempts {
            do { return try RulesArchive.parse(load()) } catch { pause() }
        }
        return try RulesArchive.parse(load())
    }

    /// Never reads more than the parser accepts, whatever the file's size. Read in chunks with
    /// plain open/read: `FileHandle.read(upToCount:)` with a limit far above the file's size
    /// retained roughly the file's bytes on every call and never gave them back, so a listener
    /// that reads the rules at every press grew by that much per read until the watchdog ended it.
    private static func contents(of path: String) throws -> [UInt8] {
        let file = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 else { throw PrivateFile.failure() }
        defer { close(file) }
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while bytes.count <= RulesArchive.largestFile {
            let count = chunk.withUnsafeMutableBufferPointer { buffer in
                Darwin.read(file, buffer.baseAddress, buffer.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw PrivateFile.failure()
            }
            if count == 0 { break }
            bytes.append(contentsOf: chunk[..<count])
        }
        return bytes
    }
}
