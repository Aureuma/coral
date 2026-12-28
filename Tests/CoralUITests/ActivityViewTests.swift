import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private func record(_ json: String) throws -> LogRecord {
    try JSONDecoder().decode(LogRecord.self, from: Data(json.utf8))
}

private func recent(
    verdict: String = "allow", source: String = "policy", name: String = "Example Editor",
    program: String = "/Applications/Example Editor.app/Contents/MacOS/Editor",
    host: String = "metrics.example.com", port: Int = 443, ts: Int = 1, extra: String = ""
) throws -> LogRecord {
    try record(
        "{\"ts\":\(ts),\"time\":\"2026-01-01 10:01:52\",\"version\":\"0.3.9\",\"verdict\":\"\(verdict)\","
            + "\"source\":\"\(source)\",\"reason\":\"allowed\",\"program\":\"\(program)\","
            + "\"name\":\"\(name)\",\"host\":\"\(host)\",\"port\":\(port)\(extra)}")
}

private func entry(
    id: Int64 = 7, uuid: String = "saved-1", verdict: Verdict = .allow, source: Source = .judge,
    applied: Bool = false, name: String = "Example Editor",
    path: String = "/Applications/Example Editor.app/Contents/MacOS/Editor",
    host: String = "metrics.example.com", port: String = "443", scores: Scores? = nil
) -> LedgerEntry {
    LedgerEntry(
        id: id,
        rule: LuLuRule(
            uuid: uuid, key: "com.example.editor", path: path, name: name, signer: .unsigned,
            host: host, port: port, action: .allow, created: 1000),
        decision: Decision(verdict: verdict, source: source, reason: "saved", scores: scores),
        decided: Date(timeIntervalSince1970: 1_800_000_100),
        lastTried: Date(timeIntervalSince1970: 1_800_000_200),
        applied: applied)
}

private func currentRule(uuid: String) -> [String: LuLuRule] {
    [
        uuid: LuLuRule(
            uuid: uuid, key: "k", path: "/opt/x", name: "x", host: "h.example.com", port: "443",
            action: .block)
    ]
}

@Suite struct ActivityRecentRowTests {
    @Test("verdict words, symbols and groups cover every listener outcome")
    func verdicts() throws {
        let cases: [(String, String, String, ActivityVerdictGroup)] = [
            ("allow", "Allow", "checkmark.circle", .allow),
            ("block", "Block", "xmark.octagon", .block),
            ("left", "Left", "hand.raised", .left),
            ("closed", "Closed", "minus.circle", .closed),
            ("closed_before_answered", "Closed before answer", "minus.circle", .closed),
            ("unconfirmed", "Not confirmed", "exclamationmark.triangle", .uncertain),
            ("confirmation_mismatch", "Rule mismatch", "exclamationmark.triangle", .uncertain),
        ]
        for (raw, word, symbol, group) in cases {
            let row = ActivityModel.recentRows([try recent(verdict: raw)]).first
            #expect(row?.verdictWord == word)
            #expect(row?.verdictSymbol == symbol)
            #expect(row?.verdictGroup == group)
        }
    }

    @Test("every source reads in its own word")
    func sources() throws {
        let cases: [(String, ActivitySource, String)] = [
            ("policy", .policy, "Policy"), ("judge", .judge, "Judge"),
            ("owner", .ownerRule, "Owner rule"), ("fallback", .fallback, "Fallback"),
            ("listener", .listener, "Listener"),
            ("program_ended", .programEnded, "Program ended"),
        ]
        for (raw, source, word) in cases {
            let row = ActivityModel.recentRows([try recent(source: raw)]).first
            #expect(row?.source == source)
            #expect(row?.source.word == word)
        }
    }

    @Test("the narrow second line carries source, time and rule status")
    func detailLine() throws {
        let row = ActivityModel.recentRows(
            [try recent(extra: ",\"rule_uuid\":\"rule-1\"")]).first
        #expect(row?.detailLine == "Policy · 10:01:52 · Created by Coral")
        #expect(row?.accessibilityLabel.contains("Created by Coral") == true)
        let none = ActivityModel.recentRows(
            [try recent(verdict: "left", source: "fallback")]).first
        #expect(none?.detailLine == "Fallback · 10:01:52 · No evidence")
        #expect(none?.ruleWord == "No evidence of a rule")
    }

    @Test("rule evidence: created, confirmed from a saved id alone, none, and empty ids absent")
    func ruleEvidence() throws {
        #expect(
            ActivityModel.evidence(try recent(extra: ",\"rule_uuid\":\"rule-1\"")) == .created)
        #expect(
            ActivityModel.evidence(try recent(extra: ",\"saved_rule_uuid\":\"saved-1\""))
                == .confirmed)
        #expect(
            ActivityModel.evidence(
                try recent(extra: ",\"rule_uuid\":\"\",\"saved_rule_uuid\":\"saved-1\""))
                == .confirmed)
        #expect(ActivityModel.evidence(try recent()) == .none)
        #expect(ActivityModel.evidence(try recent()).symbol == "minus")
        #expect(
            ActivityModel.evidence(try recent(extra: ",\"rule_uuid\":\"rule-1\"")).symbol
                == "doc.badge.plus")
    }

    @Test("identical twin lines stay separately selectable and a selection survives the rows")
    func twins() throws {
        let twin = try recent()
        let rows = ActivityModel.recentRows([twin, twin])
        #expect(rows.count == 2)
        #expect(rows[0].id != rows[1].id)
        #expect(ActivityModel.restoredSelection(rows[1].id, in: rows) == rows[1].id)
        #expect(ActivityModel.restoredSelection("gone", in: rows) == rows[0].id)
        #expect(ActivityModel.restoredSelection(nil, in: []) == nil)
    }
}

@Suite struct ActivitySavedRowTests {
    @Test("stored ask reads as Left and applied stays apart from the verdict")
    func askAndApplied() {
        let left = ActivityModel.savedRows(
            [entry(verdict: .leave, source: .owner, applied: true)],
            coralRuleIDs: [], currentRules: [:]
        ).first
        #expect(left?.verdictWord == "Left")
        #expect(left?.verdictSymbol == "hand.raised")
        #expect(left?.source.word == "Owner rule")
        #expect(left?.applied == true)
        #expect(left?.accessibilityLabel.hasSuffix(", Applied") == true)
        #expect(left?.id == "saved-7")

        let plain = ActivityModel.savedRows(
            [entry()], coralRuleIDs: [], currentRules: [:]
        ).first
        #expect(plain?.applied == false)
        #expect(plain?.accessibilityLabel.hasSuffix(", Not applied") == true)
        #expect(plain?.destination == "metrics.example.com:443")
    }

    @Test("saved rule evidence follows the recorded ids and the current rules")
    func evidenceMatrix() {
        func evidence(
            _ item: LedgerEntry, coral: Set<String>?, current: [String: LuLuRule]?
        ) -> RuleEvidence {
            ActivityModel.evidence(item, coralRuleIDs: coral, currentRules: current)
        }
        #expect(evidence(entry(uuid: ""), coral: [""], current: [:]) == .none)
        #expect(evidence(entry(), coral: ["saved-1"], current: [:]) == .created)
        #expect(evidence(entry(), coral: [], current: currentRule(uuid: "saved-1")) == .confirmed)
        #expect(evidence(entry(), coral: [], current: [:]) == .absentNow)
        #expect(evidence(entry(), coral: [], current: nil) == .unknown)
        #expect(evidence(entry(), coral: nil, current: [:]) == .unknown)
        #expect(evidence(entry(), coral: [], current: [:]).symbol == "doc")
        #expect(evidence(entry(), coral: [], current: nil).symbol == "questionmark.circle")
    }

    @Test("an unnamed saved rule takes its program name from the path")
    func unnamedProgram() {
        let row = ActivityModel.savedRows(
            [entry(name: "", path: "/opt/example/tool")],
            coralRuleIDs: [], currentRules: [:]
        ).first
        #expect(row?.programName == "tool")
        #expect(row?.programPath == "/opt/example/tool")
    }
}

@Suite struct ActivityFilterTests {
    private func rows() throws -> [ActivityRow] {
        ActivityModel.recentRows([
            try recent(verdict: "allow", source: "judge", ts: 3),
            try recent(
                verdict: "block", source: "policy", name: "Harbor Calendar",
                program: "/Applications/Harbor.app/Contents/MacOS/Harbor",
                host: "telemetry.example.net", ts: 2),
            try recent(
                verdict: "closed_before_answered", source: "listener", host: "updates.example.org",
                ts: 1),
        ])
    }

    @Test("program and host texts match name, path and destination case-insensitively")
    func texts() throws {
        let all = try rows()
        var filter = ActivityFilter()
        filter.program = "EXAMPLE"
        #expect(ActivityModel.filtered(all, filter).count == 2)
        filter.program = "contents/macos/harbor"
        #expect(ActivityModel.filtered(all, filter).map(\.programName) == ["Harbor Calendar"])
        filter = ActivityFilter()
        filter.host = "EXAMPLE.NET"
        #expect(ActivityModel.filtered(all, filter).map(\.hostOnly) == ["telemetry.example.net"])
        filter.host = ":443"
        #expect(ActivityModel.filtered(all, filter).count == 3)
    }

    @Test("verdict and source combine with AND, closed and uncertain gather their outcomes")
    func combined() throws {
        let all = try rows()
        var filter = ActivityFilter()
        filter.verdict = .allow
        filter.source = .judge
        #expect(ActivityModel.filtered(all, filter).count == 1)
        filter.source = .policy
        #expect(ActivityModel.filtered(all, filter).isEmpty)
        filter = ActivityFilter()
        filter.verdict = .closed
        #expect(ActivityModel.filtered(all, filter).first?.verdictWord == "Closed before answer")
        filter.verdict = .uncertain
        #expect(ActivityModel.filtered(all, filter).isEmpty)
    }

    @Test("clearing restores the defaults and each segment offers only its own choices")
    func clearAndOptions() {
        var filter = ActivityFilter()
        filter.program = "x"
        filter.host = "y"
        filter.verdict = .block
        filter.source = .judge
        #expect(filter.isActive)
        filter.clear()
        #expect(!filter.isActive)
        #expect(filter.verdict == .all && filter.source == .all)
        #expect(
            ActivityVerdictFilter.options(for: .saved) == [.all, .allow, .block, .left])
        #expect(
            ActivitySourceFilter.options(for: .saved)
                == [.all, .policy, .judge, .ownerRule, .fallback])
        #expect(ActivityVerdictFilter.options(for: .recent).count == 6)
        #expect(ActivitySourceFilter.options(for: .recent).count == 7)
    }
}

@Suite struct ActivityPagingTests {
    @Test("pages hold one hundred and the range text names what is shown")
    func pages() {
        let rows = (0..<250).map { index in
            ActivityRow(
                id: "row-\(index)", segment: .recent, verdictWord: "Allow",
                verdictSymbol: "checkmark.circle", verdictGroup: .allow, programName: "Tool",
                programPath: "/opt/tool", hostOnly: "example.com",
                destination: "example.com:443", source: .policy, timeWord: "10:00:00",
                fullTimeWord: "2026-01-01 10:00:00", ruleWord: "No evidence of a rule",
                ruleSymbol: "minus", accessibilityLabel: "Allow")
        }
        #expect(ActivityModel.pageCount(total: 250) == 3)
        #expect(ActivityModel.pageRows(rows, page: 0).count == 100)
        #expect(ActivityModel.pageRows(rows, page: 2).count == 50)
        #expect(ActivityModel.clampedPage(99, total: 250) == 2)
        #expect(ActivityModel.clampedPage(-1, total: 250) == 0)
        #expect(ActivityModel.rangeText(total: 250, page: 0) == "1 to 100 of 250")
        #expect(ActivityModel.rangeText(total: 250, page: 2) == "201 to 250 of 250")
        #expect(ActivityModel.rangeText(total: 0, page: 0) == "No decisions")
        #expect(ActivityModel.pageIndex(containing: "row-150", in: rows) == 1)
        #expect(ActivityModel.pageIndex(containing: "missing", in: rows) == 0)
    }
}

@Suite struct ActivityLayoutTests {
    @Test("the reflow reads the detail pane width, inspector included")
    func layouts() {
        #expect(
            ActivityLayout.make(detailWidth: 1400, inspectorShown: true)
                == ActivityLayout(wideTable: true, inlineInspector: true))
        #expect(
            ActivityLayout.make(detailWidth: 840, inspectorShown: true)
                == ActivityLayout(wideTable: false, inlineInspector: true))
        #expect(
            ActivityLayout.make(detailWidth: 840, inspectorShown: false)
                == ActivityLayout(wideTable: true, inlineInspector: false))
        #expect(
            ActivityLayout.make(detailWidth: 540, inspectorShown: true)
                == ActivityLayout(wideTable: false, inlineInspector: false))
        #expect(
            ActivityLayout.make(detailWidth: 1000, inspectorShown: true)
                == ActivityLayout(wideTable: false, inlineInspector: true))
        #expect(
            ActivityLayout.make(detailWidth: 1100, inspectorShown: true)
                == ActivityLayout(wideTable: true, inlineInspector: true))
        #expect(
            ActivityLayout.make(detailWidth: 739, inspectorShown: true).inlineInspector == false)
        #expect(
            ActivityLayout.make(detailWidth: 740, inspectorShown: true).inlineInspector == true)
    }
}

@Suite struct ActivityInspectorOpenTests {
    @Test("Return and double-click open trailing inline, as a sheet below the threshold, or not at all")
    func inspectorOpenActions() {
        #expect(
            ActivityModel.inspectorOpenAction(
                hasSelection: true, filterFocused: false, inlineInspector: true) == .inline)
        #expect(
            ActivityModel.inspectorOpenAction(
                hasSelection: true, filterFocused: false, inlineInspector: false) == .sheet)
        #expect(
            ActivityModel.inspectorOpenAction(
                hasSelection: false, filterFocused: false, inlineInspector: true) == .none)
        #expect(
            ActivityModel.inspectorOpenAction(
                hasSelection: true, filterFocused: true, inlineInspector: true) == .none)
        #expect(
            ActivityModel.inspectorOpenAction(
                hasSelection: false, filterFocused: true, inlineInspector: false) == .none)
    }
}

@Suite struct ActivityScoreWordingTests {
    @Test("scores print as two decimals and clamp only for the bar")
    func scores() {
        #expect(ActivityModel.scoreWord(0.05) == "0.05")
        #expect(ActivityModel.scoreWord(0.9) == "0.90")
        #expect(ActivityModel.scoreWord(1) == "1.00")
        #expect(ActivityModel.scoreWord(0.999) == "1.00")
        #expect(ActivityModel.scoreWord(-0.05) == "-0.05")
        #expect(ActivityModel.clampedScore(1.4) == 1)
        #expect(ActivityModel.clampedScore(-0.2) == 0)
    }
}

private final class FakeActivityClient: ActivityReading, @unchecked Sendable {
    private struct State: Sendable {
        var snapshot: ActivitySnapshot
        var history: [LedgerHistory] = []
        var failsHistory = false
        var snapshotCalls = 0
        var historyCalls = 0
    }

    private let state: Locked<State>

    init(snapshot: ActivitySnapshot) {
        state = Locked(State(snapshot: snapshot))
    }

    var snapshotCalls: Int { state.value.snapshotCalls }
    var historyCalls: Int { state.value.historyCalls }

    func setFailsHistory(_ value: Bool) { state.update { $0.failsHistory = value } }

    func snapshot() async throws -> ActivitySnapshot {
        state.update { $0.snapshotCalls += 1 }
        return state.value.snapshot
    }

    func history(_ entryID: Int64) async throws -> [LedgerHistory] {
        state.update { $0.historyCalls += 1 }
        if state.value.failsHistory { throw CommandError("history unreadable") }
        return state.value.history
    }
}

private final class FakeOverviewClient: OverviewReading, @unchecked Sendable {
    func snapshot() async throws -> OverviewSnapshot {
        OverviewSnapshot(report: CoralStatusReport(), recent: RecentAlerts())
    }

    func setSwitch(_ on: Bool) async throws -> [String] { [] }
}

@Suite @MainActor struct ActivityStoreTests {
    @Test("refreshing activity stores the snapshot and drops cached histories")
    func refreshDropsHistories() async throws {
        var snapshot = ActivitySnapshot()
        snapshot.saved = [entry()]
        let client = FakeActivityClient(snapshot: snapshot)
        let store = CoralStore(client: FakeOverviewClient(), activityClient: client)

        await store.refreshActivity()
        await store.loadHistory(7)
        #expect(store.histories[7] != nil)

        await store.refreshActivity()
        #expect(store.activity?.saved.count == 1)
        #expect(store.histories[7] == nil)
        #expect(client.snapshotCalls == 2)
    }

    @Test("history failure is kept per entry, a forced retry clears it, then it stays cached")
    func historyLifecycle() async {
        let client = FakeActivityClient(snapshot: ActivitySnapshot())
        client.setFailsHistory(true)
        let store = CoralStore(client: FakeOverviewClient(), activityClient: client)

        await store.loadHistory(7)
        #expect(client.historyCalls == 1)
        #expect(store.historyProblems[7] != nil)
        #expect(store.histories[7] == nil)

        client.setFailsHistory(false)
        await store.loadHistory(7, force: true)
        #expect(client.historyCalls == 2)
        #expect(store.histories[7] != nil)
        #expect(store.historyProblems[7] == nil)

        await store.loadHistory(7)
        #expect(client.historyCalls == 2)
        #expect(store.histories[7] != nil)
    }
}
