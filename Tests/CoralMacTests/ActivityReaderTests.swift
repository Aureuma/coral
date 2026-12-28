import CoralTestSupport
import Foundation
import Testing

@testable import CoralMac

private func line(verdict: String, program: String, ts: Int, source: String = "policy") -> String {
    "{\"ts\":\(ts),\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.6\",\"verdict\":\"\(verdict)\","
        + "\"source\":\"\(source)\",\"reason\":\"recorded\",\"program\":\"\(program)\","
        + "\"name\":\"Tool\",\"host\":\"example.com\",\"port\":443}"
}

@Suite struct ActivityReaderTests {
    @Test("newest first across rotation, notices excluded, limit spans both files")
    func acrossRotation() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let rotated = folder.url.appending(path: "listen-log.jsonl.1")
        try Data((line(verdict: "closed", program: "/opt/newer", ts: 30) + "\n").utf8)
            .write(to: current)
        try Data(
            (line(verdict: "notice", program: "/opt/notice", ts: 25, source: "listener") + "\n"
                + line(verdict: "allow", program: "/opt/older", ts: 20) + "\n").utf8
        ).write(to: rotated)

        let recent = try ActivityReader.recent(limit: 5, current: current, rotated: rotated)

        #expect(recent.records.map(\.program) == ["/opt/newer", "/opt/older"])
        #expect(recent.damagedLines == 0)
    }

    @Test("malformed complete lines are counted and valid lines stay")
    func damagedLines() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let text =
            line(verdict: "allow", program: "/opt/good", ts: 10) + "\nnot json\n"
            + line(verdict: "closed_before_answered", program: "/opt/later", ts: 20) + "\n"
        try Data(text.utf8).write(to: current)
        let rotated = current.appendingPathExtension("1")

        let recent = try ActivityReader.recent(limit: 5, current: current, rotated: rotated)

        #expect(recent.records.map(\.program) == ["/opt/later", "/opt/good"])
        #expect(recent.damagedLines == 1)
    }

    @Test("a partial trailing line is dropped without counting as damaged")
    func partialTail() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let text = line(verdict: "allow", program: "/opt/good", ts: 10) + "\n{\"ts\":11,\"verdict\":\"blo"
        try Data(text.utf8).write(to: current)
        let rotated = current.appendingPathExtension("1")

        let recent = try ActivityReader.recent(limit: 5, current: current, rotated: rotated)

        #expect(recent.records.map(\.program) == ["/opt/good"])
        #expect(recent.damagedLines == 0)
    }

    @Test("missing files read as empty and a zero limit reads nothing")
    func missing() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let rotated = current.appendingPathExtension("1")

        #expect(try ActivityReader.recent(limit: 5, current: current, rotated: rotated) == RecentAlerts())
        #expect(try ActivityReader.recent(limit: 0, current: current, rotated: rotated) == RecentAlerts())
    }

    @Test("the paths form reads the decision log of a CoralPaths data folder")
    func pathsForm() throws {
        let folder = try TemporaryFolder()
        let paths = CoralPaths(home: folder.url, dataDirectory: folder.url.appending(path: "data"))
        try FileManager.default.createDirectory(
            at: paths.data, withIntermediateDirectories: true)
        try Data((line(verdict: "block", program: "/opt/blocked", ts: 40) + "\n").utf8)
            .write(to: paths.decisionLog)

        let recent = try ActivityReader.recent(limit: 5, paths: paths)

        #expect(recent.records.map(\.verdict) == [.block])
    }

    @Test("all reads both files whole, newest first, damaged summed across the rotation")
    func allAcrossRotation() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let rotated = folder.url.appending(path: "listen-log.jsonl.1")
        try Data(
            (line(verdict: "allow", program: "/opt/newer", ts: 30) + "\nbroken\n").utf8
        ).write(to: current)
        try Data(
            (line(verdict: "notice", program: "/opt/notice", ts: 25, source: "listener") + "\n"
                + line(verdict: "block", program: "/opt/older", ts: 20) + "\n{\"ts\":19,\"verdict\":\"blo")
                .utf8
        ).write(to: rotated)

        let all = try ActivityReader.all(current: current, rotated: rotated)

        #expect(all.records.map(\.program) == ["/opt/newer", "/opt/older"])
        #expect(all.damagedLines == 1)
    }

    @Test("all on missing files reads as empty")
    func allMissing() throws {
        let folder = try TemporaryFolder()
        let current = folder.url.appending(path: "listen-log.jsonl")
        let rotated = current.appendingPathExtension("1")

        #expect(try ActivityReader.all(current: current, rotated: rotated) == RecentAlerts())
    }
}
