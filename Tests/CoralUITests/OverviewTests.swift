import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private let now = Date(timeIntervalSince1970: 1_800_000_100)

private func healthyReport(switchOn: Bool = true) -> CoralStatusReport {
    var report = CoralStatusReport()
    report.switchOn = switchOn
    report.installedVersion = CoralVersion.current
    report.listenerPID = 4242
    report.listenerRunning = true
    report.reportTime = now.addingTimeInterval(-3)
    report.reportAgeSeconds = 3
    report.permission = .granted
    report.lastAnswerMilliseconds = 42
    report.jobStatus = .enabled
    report.luluInstalled = true
    report.luluRunningPID = 99
    report.luluPassive = .off
    report.notifications = .authorized
    report.policyLoads = true
    report.onUndecided = .leave
    return report
}

private func presentation(_ report: CoralStatusReport) -> OverviewPresentation {
    OverviewPresentation.make(report: report, now: now)
}

@Suite struct OverviewModelTests {
    @Test("healthy on: no problems, facts carry the last report and answer time")
    func healthyOn() {
        let result = presentation(healthyReport())

        #expect(result.problems.isEmpty)
        #expect(result.switchIsOn)
        #expect(result.facts.contains { $0.label == "Judge" && $0.value == "Last answer 42 ms" })
        #expect(result.facts.contains { $0.label == "Listener" && $0.value.contains("Running, last report") })
        #expect(result.offExplanation == nil)
        #expect(result.missingAccessText == nil)
    }

    @Test("eligible off: can turn on and shows the off sentence")
    func eligibleOff() {
        let result = presentation(healthyReport(switchOn: false))

        #expect(result.canTurnOn)
        #expect(result.offExplanation?.contains("won’t press anything") == true)
    }

    @Test("missing access blocks turning on and points at Permissions & Health")
    func missingAccess() {
        var report = healthyReport(switchOn: false)
        report.permission = .missing
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.section == .health && $0.blocksTurningOn })
        #expect(result.missingAccessText?.contains("LuLu access is missing") == true)
    }

    @Test("a stale report is unknown, never fine, and blocks turning on")
    func staleReport() {
        var report = healthyReport(switchOn: false)
        report.listenerStale = true
        report.reportAgeSeconds = 600
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.text.contains("stale") && $0.blocksTurningOn })
        #expect(result.facts.contains { $0.label == "Judge" && $0.value == "No answer recorded" })
    }

    @Test("a stop blocks turning on, names its reason, and is never cleared by the window")
    func stopped() {
        var report = healthyReport(switchOn: false)
        report.stoppedSince = now.addingTimeInterval(-60)
        report.stopReason = "a press could not be confirmed"
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.text.contains("a press could not be confirmed") })
        #expect(result.problems.contains { $0.text.contains("never clears a stop") })
    }

    @Test("an invalid policy blocks turning on and points at Rules")
    func invalidPolicy() {
        var report = healthyReport(switchOn: false)
        report.policyLoads = false
        report.policyProblem = "the policy file is missing"
        report.onUndecided = nil
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.section == .rules && $0.text.contains("does not load") })
    }

    @Test("passive LuLu blocks turning on")
    func passive() {
        var report = healthyReport(switchOn: false)
        report.luluPassive = .on
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.text.contains("passive mode is on") })
    }

    @Test("no listener report yet blocks turning on")
    func noReport() {
        var report = healthyReport(switchOn: false)
        report.reportTime = nil
        report.reportAgeSeconds = nil
        report.listenerRunning = false
        report.permission = nil
        let result = presentation(report)

        #expect(!result.canTurnOn)
        #expect(result.problems.contains { $0.text.contains("No listener report yet") })
    }

    @Test("a judge outage explains the policy in force and does not block")
    func outage() {
        var leave = healthyReport()
        leave.judgeDownSince = now.addingTimeInterval(-600)
        #expect(
            presentation(leave).problems.contains {
                $0.section == .judge && $0.text.contains("process lifetime") && !$0.text.contains("retries")
            })

        var allowAll = healthyReport()
        allowAll.judgeDownSince = now.addingTimeInterval(-600)
        allowAll.onUndecided = .allowAll
        #expect(
            presentation(allowAll).problems.contains {
                $0.section == .judge && $0.text.contains("process lifetime") && !$0.blocksTurningOn
            })
    }

    @Test("a pending press and an unreadable journal each block turning on")
    func journalStates() {
        var pending = healthyReport(switchOn: false)
        pending.journalIntent = true
        #expect(!presentation(pending).canTurnOn)
        #expect(presentation(pending).problems.contains { $0.text.contains("not yet confirmed") })

        var damaged = healthyReport(switchOn: false)
        damaged.journalDamagedPath = "/tmp/press-journal.json"
        #expect(!presentation(damaged).canTurnOn)
        #expect(presentation(damaged).problems.contains { $0.text.contains("press journal is damaged") })
    }
}

private func record(_ json: String) throws -> LogRecord {
    try JSONDecoder().decode(LogRecord.self, from: Data(json.utf8))
}

@Suite struct RecentAlertWordingTests {
    @Test("verdict words and symbols carry the outcome")
    func verdicts() throws {
        let allow = try record(
            "{\"ts\":1,\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.7\",\"verdict\":\"allow\","
                + "\"source\":\"policy\",\"reason\":\"ok\"}")
        #expect(RecentAlertWording.verdictWord(allow.verdict) == "Allow")
        #expect(RecentAlertWording.symbolName(allow.verdict) == "checkmark.circle")

        let closed = try record(
            "{\"ts\":1,\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.7\","
                + "\"verdict\":\"closed_before_answered\",\"source\":\"listener\",\"reason\":\"gone\"}")
        #expect(RecentAlertWording.verdictWord(closed.verdict) == "Closed before answer")
        #expect(RecentAlertWording.symbolName(closed.verdict) == "minus.circle")
    }

    @Test("program, destination, rule and the row announcement come from the record alone")
    func rowText() throws {
        let created = try record(
            "{\"ts\":1,\"time\":\"2026-01-01 10:01:52\",\"version\":\"0.3.7\",\"verdict\":\"allow\","
                + "\"source\":\"judge\",\"reason\":\"ok\",\"program\":\"/Applications/Example.app/Contents/MacOS/Example\","
                + "\"host\":\"metrics.example.com\",\"port\":443,\"rule_uuid\":\"rule-1\"}")
        #expect(RecentAlertWording.programName(created) == "Example")
        #expect(RecentAlertWording.destination(created) == "metrics.example.com:443")
        #expect(RecentAlertWording.ruleWord(created) == "Created by Coral")
        #expect(RecentAlertWording.timeWord(created) == "10:01:52")
        #expect(
            RecentAlertWording.accessibilityLabel(created)
                == "Allow, Example, metrics.example.com:443, Judge, 2026-01-01 10:01:52, Created by Coral")

        let confirmed = try record(
            "{\"ts\":1,\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.7\",\"verdict\":\"block\","
                + "\"source\":\"owner\",\"reason\":\"ok\",\"name\":\"Harbor\",\"saved_rule_uuid\":\"saved-1\"}"
        )
        #expect(RecentAlertWording.ruleWord(confirmed) == "Confirmed rule")

        let none = try record(
            "{\"ts\":1,\"time\":\"2026-01-01 10:00:00\",\"version\":\"0.3.7\",\"verdict\":\"left\","
                + "\"source\":\"fallback\",\"reason\":\"unsure\",\"rule_uuid\":\"\"}")
        #expect(RecentAlertWording.ruleWord(none) == "No evidence of a rule")
        #expect(RecentAlertWording.sourceWord(none.source) == "Fallback")
    }
}

private final class FakeOverviewClient: OverviewReading, @unchecked Sendable {
    private struct State: Sendable {
        var snapshot: OverviewSnapshot
        var calls: [Bool] = []
    }

    private let state: Locked<State>

    init(snapshot: OverviewSnapshot) {
        state = Locked(State(snapshot: snapshot))
    }

    var calls: [Bool] { state.value.calls }

    func snapshot() async throws -> OverviewSnapshot {
        state.value.snapshot
    }

    func setSwitch(_ on: Bool) async throws -> [String] {
        state.update { $0.calls.append(on) }
        return []
    }
}

private func isolatedSectionDefaults() -> UserDefaults {
    let suite = "coral-section-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

@MainActor private func sectionStore(_ defaults: UserDefaults) -> CoralStore {
    CoralStore(
        client: FakeOverviewClient(
            snapshot: OverviewSnapshot(report: healthyReport(), recent: RecentAlerts())),
        sectionDefaults: defaults)
}

@Suite @MainActor struct CoralStoreTests {
    @Test("refresh stores the snapshot and clears the error")
    func refreshStores() async throws {
        let client = FakeOverviewClient(
            snapshot: OverviewSnapshot(report: healthyReport(), recent: RecentAlerts()))
        let store = CoralStore(client: client)

        await store.refresh()

        #expect(store.snapshot != nil)
        #expect(store.loadError == nil)
        #expect(store.presentation.switchIsOn)
    }

    @Test("turning off calls the client once with false")
    func turnOffCallsClient() async throws {
        let client = FakeOverviewClient(
            snapshot: OverviewSnapshot(report: healthyReport(), recent: RecentAlerts()))
        let store = CoralStore(client: client)

        await store.turnOff()

        #expect(client.calls == [false])
    }

    @Test("turning on rechecks and is blocked by missing access without touching the switch")
    func turnOnBlocked() async throws {
        var report = healthyReport(switchOn: false)
        report.permission = .missing
        let client = FakeOverviewClient(
            snapshot: OverviewSnapshot(report: report, recent: RecentAlerts()))
        let store = CoralStore(client: client)

        let turnedOn = await store.turnOn()

        #expect(!turnedOn)
        #expect(client.calls.isEmpty)
        #expect(store.snapshot?.report.permissionWord == "missing")
    }

    @Test("turning on proceeds when the recheck is eligible")
    func turnOnProceeds() async throws {
        let client = FakeOverviewClient(
            snapshot: OverviewSnapshot(report: healthyReport(switchOn: false), recent: RecentAlerts()))
        let store = CoralStore(client: client)

        let turnedOn = await store.turnOn()

        #expect(turnedOn)
        #expect(client.calls == [true])
    }

    @Test("the store starts on the last section only when the preference is on")
    func startsOnLastSectionOnlyWhenPreferenceOn() {
        let onDefaults = isolatedSectionDefaults()
        onDefaults.set(true, forKey: "startOnLastSection")
        onDefaults.set("rules", forKey: "lastSection")
        #expect(sectionStore(onDefaults).section == .rules)

        let offDefaults = isolatedSectionDefaults()
        offDefaults.set("judge", forKey: "lastSection")
        #expect(sectionStore(offDefaults).section == .overview)
    }

    @Test("changing section persists it for the next start")
    func changingSectionPersists() {
        let defaults = isolatedSectionDefaults()
        defaults.set(true, forKey: "startOnLastSection")
        let store = sectionStore(defaults)

        store.section = .health

        #expect(defaults.string(forKey: "lastSection") == "health")
        #expect(sectionStore(defaults).section == .health)
    }

    @Test("an unknown saved section starts on Overview")
    func unknownSavedSectionStartsOnOverview() {
        let defaults = isolatedSectionDefaults()
        defaults.set(true, forKey: "startOnLastSection")
        defaults.set("bogus", forKey: "lastSection")

        #expect(sectionStore(defaults).section == .overview)
    }
}
