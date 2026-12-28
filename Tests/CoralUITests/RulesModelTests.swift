import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private func loadPolicy(_ text: String) throws -> Policy {
    try Policy(data: Data(text.utf8), home: "/Users/ada")
}

private let policyText = """
    statement = "Be kind to local tools."
    shared_hosts = ["tenant.example"]
    mode = "watch"
    [cutoffs]
    block_telemetry = 0.8
    [[about]]
    programs = ["/Applications/Acme.app"]
    text = "Acme draws."
    [[block]]
    reason = "telemetry"
    hosts = ["metrics.example"]
    [[block]]
    reason = "Acme maker"
    programs = ["/Applications/Acme.app"]
    signer = "ACME123456"
    hosts = ["acme.example"]
    ports = ["443", "8443"]
    [[allow]]
    reason = "code host"
    programs = ["/Applications/Acme.app", "/opt/tool"]
    bundle_ids = ["com.example.acme"]
    hosts = ["code.example", "*.cdn.example"]
    [[allow]]
    reason = "signed only"
    signer = "ACME123456"
    hosts = ["signer.example"]
    [[allow]]
    reason = "local"
    programs = ["/usr/bin/devtool"]
    signer = "Apple"
    require_signer = true
    hosts = ["127.0.0.1"]
    ports = ["49152-65535"]
    expires_hours = 23
    [[allow]]
    reason = "wide"
    programs = ["/opt/tool"]
    any_host = true
    over_general_blocks = true
    expires_hours = 1
    """

private func luluRule(
    uuid: String = "rule-1", key: String = "com.example.tool", path: String = "/opt/tool",
    name: String = "tool", host: String = "example.com", port: String = "443",
    action: RuleAction = .allow, kind: Int = 3, disabled: Bool = false, scope: Int? = nil,
    expiration: Int? = nil, pid: Int? = nil, temporary: Bool = false
) -> LuLuRule {
    LuLuRule(
        uuid: uuid, key: key, path: path, name: name, signer: .unsigned, host: host, port: port,
        action: action, kind: kind, disabled: disabled, created: 1_700_000_000, scope: scope,
        expiration: expiration, pid: pid, temporary: temporary)
}

private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

@Suite struct PolicyGroupsTests {
    @Test("general, signer-only and per-program groups in order, shared entries repeated by path")
    func grouping() throws {
        let groups = RulesModel.policyGroups(policy: try loadPolicy(policyText), home: "/Users/ada")
        #expect(groups.map(\.title) == ["All programs", "Signer: ACME123456", "Acme.app", "tool", "devtool"])
        let general = groups[0]
        #expect(general.rows.map(\.title) == ["telemetry"])
        let acme = groups[2]
        #expect(acme.rows.map(\.title) == ["Acme maker", "code host"])
        #expect(acme.caption == "/Applications/Acme.app")
        let tool = groups[3]
        #expect(tool.rows.map(\.title) == ["wide", "code host"])
        #expect(tool.rows.first?.tags.contains("Priority allow") == true)
        #expect(tool.rows.first?.tags.contains("Any host") == true)
        #expect(tool.rows.first?.tags.contains("Expires in 1 hour") == true)
        let codeRows = groups.flatMap(\.rows).filter { $0.title == "code host" }
        #expect(codeRows.count == 2)
        #expect(codeRows[0].id.contains("allow-0") && codeRows[1].id.contains("allow-0"))
    }

    @Test("details carry hosts, ports, paths, signer, bundle ids, expiry and priority")
    func details() throws {
        let policy = try loadPolicy(policyText)
        let code = RulesModel.policyDetail(policy.allow[0], tierWord: "Allow", index: 0)
        #expect(code.hostsLine.contains("code.example"))
        #expect(code.portsLine == "All ports")
        #expect(code.programs == ["/Applications/Acme.app", "/opt/tool"])
        #expect(code.bundleIDs == ["com.example.acme"])
        #expect(code.signer == nil)
        let wide = RulesModel.policyDetail(policy.allow[3], tierWord: "Allow", index: 3)
        #expect(wide.hostsLine == "Every host and address")
        #expect(wide.anyHost && wide.priority)
        #expect(wide.expiresHours == 1)
        let local = RulesModel.policyDetail(policy.allow[2], tierWord: "Allow", index: 2)
        #expect(local.signer == "Apple" && local.requireSigner)
        #expect(local.portsLine == "49152-65535")
        let maker = RulesModel.policyDetail(policy.block[1], tierWord: "Block", index: 1)
        #expect(maker.portsLine == "443, 8443")
        #expect(maker.tierWord == "Block" && maker.index == 1)
    }

    @Test("policy facts carry statement, shared hosts, about, cutoffs, old keys and warnings")
    func facts() throws {
        let facts = RulesModel.policyFacts(try loadPolicy(policyText))
        let byLabel = Dictionary(uniqueKeysWithValues: facts.map { ($0.label, $0.value) })
        #expect(byLabel["Statement"]?.contains("Be kind") == true)
        #expect(byLabel["When nothing decides"] == "leave")
        #expect(byLabel["Shared hosts"] == "tenant.example")
        #expect(byLabel["About texts"]?.contains("Acme draws.") == true)
        #expect(byLabel["Cutoffs"]?.contains("block_telemetry 0.80") == true)
        #expect(byLabel["Old keys without effect"] == "mode")
        #expect(byLabel["Warnings"]?.contains("without a signer") == true)
    }
}

@Suite struct OwnerGroupsTests {
    private var choices: [OwnerChoice] {
        [
            OwnerChoice(
                key: "com.example.harbor", path: "/Applications/Harbor.app/Contents/MacOS/Harbor",
                host: "telemetry.example.net", port: "443", action: .block,
                expiration: 1_700_000_000),
            OwnerChoice(
                key: "com.example.lantern", path: "/Applications/Lantern.app/Lantern",
                host: "backup.example.org", port: "8443", action: .allow,
                expiration: 1_900_000_000),
        ]
    }

    @Test("owner rows are unmistakable: person.fill, color, label, expired marked, grouped by program")
    func groups() {
        let groups = RulesModel.ownerGroups(choices: choices, now: fixedNow, home: "/Users/ada")
        #expect(groups.map(\.title) == ["Harbor", "Lantern"])
        let blocked = groups[0].rows.first
        #expect(blocked?.symbol == "person.fill")
        #expect(blocked?.tint == .red)
        #expect(blocked?.title == "Owner Block")
        #expect(blocked?.tags == ["Expired"])
        #expect(blocked?.subtitle.contains("expired") == true)
        let allowed = groups[1].rows.first
        #expect(allowed?.tint == .green)
        #expect(allowed?.title == "Owner Allow")
        #expect(allowed?.tags.isEmpty == true)
    }

    @Test("owner detail marks expiry and whether LuLu still holds the choice")
    func detail() {
        let choice = choices[0]
        let present = RulesModel.ownerDetail(
            choice,
            luluRules: [
                luluRule(
                    key: choice.key, path: choice.path, host: choice.host, port: choice.port, action: .block)
            ], now: fixedNow)
        #expect(present.expired && present.inLuLuNow == true)
        #expect(RulesModel.ownerDetail(choice, luluRules: [], now: fixedNow).inLuLuNow == false)
        #expect(RulesModel.ownerDetail(choice, luluRules: nil, now: fixedNow).inLuLuNow == nil)
        #expect(present.actionWord == "Owner Block")
    }
}

@Suite struct LuLuGroupsTests {
    @Test("attribution: active Coral only when enabled, unexpired and lifetime resolved")
    func attributionMatrix() {
        let coral: Set<String> = ["corp-1", "corp-2", "corp-3", "corp-4"]
        func word(_ rule: LuLuRule) -> LuLuAttribution {
            RulesModel.attribution(rule, coralRuleIDs: coral, ownerConnections: [], now: fixedNow)
        }
        #expect(word(luluRule(uuid: "corp-1")) == .createdActive)
        #expect(word(luluRule(uuid: "corp-2", disabled: true)) == .createdInactive("disabled"))
        #expect(word(luluRule(uuid: "corp-3", expiration: 1_700_000_000)) == .createdInactive("expired"))
        #expect(word(luluRule(uuid: "corp-4", temporary: true)) == .createdInactive("lifetime unknown"))
        #expect(word(luluRule(uuid: "corp-1", pid: 42, temporary: true)) == .createdActive)
        #expect(word(luluRule(uuid: "other")) == .plain)
        #expect(
            RulesModel.attribution(
                luluRule(uuid: "corp-1"), coralRuleIDs: nil, ownerConnections: [], now: fixedNow)
                == .unknown)
        #expect(word(luluRule(uuid: "")) == .plain)
    }

    @Test("owner connections label LuLu rows person.fill in the action color")
    func ownerRows() {
        let owner = luluRule(uuid: "own-1", host: "telemetry.example.net", action: .block)
        let groups = RulesModel.luluGroups(
            rules: [owner], coralRuleIDs: [], ownerConnections: [OwnerConnection(owner)],
            now: fixedNow, home: "/Users/ada")
        let row = groups.first?.rows.first
        #expect(row?.symbol == "person.fill")
        #expect(row?.tint == .red)
        #expect(row?.detail.contains("Owner Block") == true)
    }

    @Test("groups never merge paths, keys sort, detail words name kind scope and match")
    func grouping() {
        let rules = [
            luluRule(uuid: "a-1", key: "com.example.tool", path: "/opt/b/tool", name: "tool"),
            luluRule(uuid: "a-2", key: "com.example.tool", path: "/opt/a/tool", name: "tool"),
            luluRule(uuid: "b-1", key: "com.example.alpha", path: "/opt/alpha", name: "alpha", kind: 1),
        ]
        let groups = RulesModel.luluGroups(
            rules: rules, coralRuleIDs: ["a-1"], ownerConnections: [], now: fixedNow, home: "/Users/ada")
        #expect(groups.count == 3)
        #expect(groups.map(\.caption) == ["/opt/alpha", "/opt/a/tool", "/opt/b/tool"])
        let created = groups.flatMap(\.rows).first { $0.id == "lulu-a-1" }
        #expect(created?.tags.contains("Created by Coral") == true)
        #expect(created?.badgeSymbol == "doc.badge.plus")
        let detail = RulesModel.luluDetail(
            rules[2], coralRuleIDs: [], ownerConnections: [], now: fixedNow)
        #expect(detail.kindWord == "apple")
        #expect(detail.scopeWord == "process")
        #expect(detail.matchWord == "exact")
        #expect(RulesModel.scopeWord(2) == "also covers child processes")
        #expect(RulesModel.scopeWord(-1) == "unknown(-1)")
        #expect(RulesModel.matchWord(.glob) == "glob")
    }
}

@Suite struct RulesSearchTests {
    @Test("search filters every segment case-insensitively and drops empty groups")
    func search() throws {
        let policy = try loadPolicy(policyText)
        let groups = RulesModel.policyGroups(policy: policy, home: "/Users/ada")
        #expect(
            RulesModel.filtered(groups, search: "ACME").map(\.title)
                == ["Signer: ACME123456", "Acme.app", "tool"])
        #expect(RulesModel.filtered(groups, search: "zzz-nope").isEmpty)
        #expect(RulesModel.filtered(groups, search: "  ").count == groups.count)
        let owners = RulesModel.ownerGroups(
            choices: [
                OwnerChoice(
                    key: "k", path: "/opt/tool", host: "sync.example.com", port: "443", action: .allow)
            ],
            now: fixedNow, home: "/Users/ada")
        #expect(RulesModel.filtered(owners, search: "SYNC").first?.rows.count == 1)
    }
}

private func record(_ json: String) throws -> LogRecord {
    try JSONDecoder().decode(LogRecord.self, from: Data(json.utf8))
}

@Suite struct ActivityJumpTests {
    @Test("jumps link by exact UUID, recent first, empty ids never link")
    func jumps() throws {
        let recent = [
            try record(
                "{\"ts\":2,\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.15\",\"verdict\":\"allow\",\"source\":\"judge\",\"reason\":\"ok\",\"ledger_id\":9,\"rule_uuid\":\"r1\"}"
            ),
            try record(
                "{\"ts\":1,\"time\":\"2026-01-01 09:00:00\",\"version\":\"0.3.15\",\"verdict\":\"block\",\"source\":\"judge\",\"reason\":\"no\",\"saved_rule_uuid\":\"r2\"}"
            ),
        ]
        let saved = [
            LedgerEntry(
                id: 9, rule: luluRule(uuid: "r1"),
                decision: Decision(verdict: .allow, source: .judge, reason: "ok"),
                decided: fixedNow, lastTried: fixedNow, applied: true),
            LedgerEntry(
                id: 10, rule: luluRule(uuid: "r3"),
                decision: Decision(verdict: .block, source: .owner, reason: "mine"),
                decided: fixedNow, lastTried: fixedNow, applied: false),
            LedgerEntry(
                id: 11, rule: luluRule(uuid: ""),
                decision: Decision(verdict: .allow, source: .policy, reason: "ok"),
                decided: fixedNow, lastTried: fixedNow, applied: false),
        ]
        let jumps = RulesModel.activityJumps(recent: recent, saved: saved)
        #expect(jumps["r1"]?.segment == .recent)
        #expect(jumps["r1"]?.rowID.hasPrefix("recent-") == true)
        #expect(jumps["r2"]?.segment == .recent)
        #expect(jumps["r3"] == ActivityJump(segment: .saved, rowID: "saved-10"))
        #expect(jumps[""] == nil)
        #expect(jumps.count == 3)
    }
}

private final class FakeRulesClient: RulesReading, @unchecked Sendable {
    private let state: Locked<RulesSnapshot>

    init(snapshot: RulesSnapshot) { state = Locked(snapshot) }

    func snapshot() async throws -> RulesSnapshot { state.value }
}

@Suite @MainActor struct RulesStoreTests {
    @Test("refreshing rules stores the snapshot")
    func refreshStores() async {
        var snapshot = RulesSnapshot()
        snapshot.policyProblem = "missing policy"
        let store = CoralStore(rulesClient: FakeRulesClient(snapshot: snapshot))
        await store.refreshRules()
        #expect(store.rules?.policyProblem == "missing policy")
        #expect(store.rulesLoading == false)
    }
}
