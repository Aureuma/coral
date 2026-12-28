import CoralCore
import CoralTestSupport
import Foundation
import Testing

@testable import CoralMac

private let start = Date(timeIntervalSince1970: 1_000_000)

private func rule(uuid: String = "rule-1", host: String = "example.com") -> LuLuRule {
    LuLuRule(
        uuid: uuid, key: "com.example.tool", path: "/opt/example/tool", name: "tool",
        signer: .developer("Example Signer/One"), host: host, port: "443", action: .allow,
        kind: 3, created: 1000)
}

private func decision(
    _ verdict: Verdict = .allow, _ source: Source = .judge, scores: Scores? = nil
) -> Decision {
    Decision(verdict: verdict, source: source, reason: "because", scores: scores)
}

@Suite struct LedgerReaderTests {
    @Test("entries come newest first with tied times broken by id, applied kept apart from the verdict")
    func entriesOrder() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        let firstID: Int64
        let secondID: Int64
        do {
            let ledger = try Ledger(file)
            firstID = try ledger.record(rule(host: "one.example.com"), decision(), at: start)
            secondID = try ledger.record(
                rule(uuid: "rule-2", host: "two.example.com"), decision(.block, .policy), at: start)
            try ledger.markApplied(firstID, savedRuleID: "saved-1")
        }

        let entries = try LedgerReader.entries(at: file)

        #expect(entries.map(\.id) == [secondID, firstID])
        #expect(entries.first?.decision.verdict == .block)
        #expect(entries.last?.applied == true)
        #expect(entries.last?.rule.uuid == "saved-1")
        #expect(entries.first?.applied == false)
    }

    @Test("history reads in insertion order with scores and applied marks")
    func historyOrder() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        let scores = Scores(telemetry: 0.1, forbidden: 0.2, expected: 0.3, known: 0.4)
        let id: Int64
        do {
            let ledger = try Ledger(file)
            id = try ledger.record(rule(), decision(scores: scores), at: start)
            try ledger.markApplied(id, savedRuleID: "saved-1")
        }

        let history = try LedgerReader.history(entryID: id, at: file)

        #expect(history.count == 2)
        #expect(history.first?.applied == false)
        #expect(history.last?.applied == true)
        #expect(history.first?.decision.scores == scores)
    }

    @Test("a missing ledger reads as empty and is not created")
    func missing() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")

        #expect(try LedgerReader.entries(at: file).isEmpty)
        #expect(try LedgerReader.history(entryID: 1, at: file).isEmpty)
        #expect(try LedgerReader.coralRuleIDs(at: file).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test("a damaged ledger throws instead of reading as empty")
    func damaged() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a database at all".utf8).write(to: file)

        #expect(throws: LedgerError.self) { try LedgerReader.entries(at: file) }
    }

    @Test("reading changes nothing in the file")
    func readsDoNotWrite() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        let id: Int64
        do {
            let ledger = try Ledger(file)
            id = try ledger.record(rule(), decision(), at: start)
        }
        let before = try Data(contentsOf: file)

        _ = try LedgerReader.entries(at: file)
        _ = try LedgerReader.history(entryID: id, at: file)
        _ = try LedgerReader.coralRuleIDs(at: file)

        #expect(try Data(contentsOf: file) == before)
    }

    @Test("owner choices read back in entry order with their expiries, and nothing else")
    func ownerChoicesRead() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        var expiring = rule(host: "blocked.example.com")
        expiring.expiration = 1_700_000_000
        do {
            let ledger = try Ledger(file)
            _ = try ledger.record(rule(host: "judged.example.com"), decision(), at: start)
            _ = try ledger.record(
                expiring, Decision(verdict: .block, source: .owner, reason: "mine"), at: start)
            _ = try ledger.record(
                rule(host: "allowed.example.com"),
                Decision(verdict: .allow, source: .owner, reason: "mine too"), at: start)
        }

        let choices = try LedgerReader.ownerChoices(at: file)

        #expect(choices.count == 2)
        #expect(choices.first?.action == .block)
        #expect(choices.first?.host == "blocked.example.com")
        #expect(choices.first?.expiration == 1_700_000_000)
        #expect(choices.last?.action == .allow)
        #expect(choices.last?.host == "allowed.example.com")
    }

    @Test("a ledger from before coral_rules still gives its applied rule ids")
    func beforeCoralRulesTable() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "data/coral.db")
        do {
            let ledger = try Ledger(file)
            let id = try ledger.record(rule(), decision(), at: start)
            try ledger.markApplied(id, savedRuleID: "saved-old")
        }
        let db = try Database(file.path(percentEncoded: false))
        try db.run("DROP TABLE coral_rules")

        #expect(try LedgerReader.coralRuleIDs(at: file) == ["saved-old"])
        #expect(try LedgerReader.entries(at: file).count == 1)
    }
}
