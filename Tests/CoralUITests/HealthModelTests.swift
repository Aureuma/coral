import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private let now = Date(timeIntervalSince1970: 1_800_000_100)

private func report(
    permission: ListenStatus.Permission? = .granted, stale: Bool = false,
    lostSince: Date? = nil, notifications: NotificationStatus = .authorized,
    job: ListenerServiceStatus = .enabled, reportRan: Bool = true
) -> CoralStatusReport {
    var value = CoralStatusReport()
    value.switchOn = true
    value.listenerPID = 4242
    value.listenerRunning = true
    value.reportTime = reportRan ? now.addingTimeInterval(-3) : nil
    value.reportAgeSeconds = reportRan ? 3 : nil
    value.listenerStale = stale
    value.permission = permission
    value.permissionLostSince = lostSince
    value.lastAnswerMilliseconds = 42
    value.jobStatus = job
    value.luluInstalled = true
    value.luluRunningPID = 99
    value.luluPassive = .off
    value.notifications = notifications
    value.policyLoads = true
    value.onUndecided = .leave
    return value
}

private func presentation(_ value: CoralStatusReport) -> HealthPresentation {
    HealthPresentation.make(report: value, now: now)
}

@Suite struct HealthPresentationTests {
    @Test("fresh granted is granted, fresh missing is missing with its words")
    func permissionWords() {
        #expect(presentation(report()).permission == .granted)
        #expect(presentation(report()).permissionDetail.contains("fresh listener report"))
        let missing = presentation(report(permission: .missing))
        #expect(missing.permission == .missing)
        #expect(missing.permissionDetail.contains("cannot press anything"))
        let lost = presentation(
            report(permission: .missing, lostSince: now.addingTimeInterval(-600)))
        #expect(lost.permissionDetail.contains("Missing since"))
    }

    @Test("stale or absent reports are unknown, never granted")
    func unknownStates() {
        #expect(presentation(report(stale: true)).permission == .unknown)
        #expect(presentation(report(stale: true)).permissionDetail.contains("stale"))
        let none = presentation(report(permission: nil, reportRan: false))
        #expect(none.permission == .unknown)
        #expect(none.permissionDetail.contains("No listener report yet"))
    }

    @Test("notification and job words follow the report without inventing a pass")
    func facts() {
        #expect(presentation(report()).jobWord == "Enabled")
        #expect(presentation(report(job: .requiresApproval)).jobWord == "Waiting for approval")
        #expect(presentation(report(job: .notFound)).jobWord == "Not found")
        #expect(presentation(report(notifications: .denied)).notificationsWord == "denied")
        #expect(presentation(report(notifications: .unavailable)).notificationsWord == "not available here")
        #expect(presentation(report(notifications: .notDetermined)).notificationsWord == "not decided yet")
        #expect(presentation(report()).luluWord.contains("passive mode off"))
        #expect(presentation(report()).policyWord.contains("on_undecided leave"))
    }

    @Test("step texts mirror the coral permission wording and the pane URLs open only")
    func steps() {
        #expect(HealthPresentation.overrideSteps.joined(separator: " ").contains("turn Coral on Generally"))
        #expect(
            HealthPresentation.overrideSteps.joined(separator: " ")
                .contains("Do not limit Coral to LuLu only"))
        #expect(HealthPresentation.accessibilityNote.contains("no Add button"))
        #expect(HealthPresentation.notificationsDeniedSteps.contains("Allow Notifications"))
        #expect(HealthPresentation.overrideSettingsURL == PermissionCommand.settings)
    }

    @Test("doctor checks sort problems first, stable within each kind")
    func orderedChecks() {
        let ok1 = DoctorCheck(name: "a", message: "ok one")
        let hint = DoctorCheck(name: "b", message: "note", hint: true)
        let problem1 = DoctorCheck(name: "c", message: "bad one", fix: "fix it")
        let ok2 = DoctorCheck(name: "d", message: "ok two")
        let problem2 = DoctorCheck(name: "e", message: "bad two", fix: "fix that")
        let ordered = HealthPresentation.orderedChecks(
            DoctorResult(checks: [ok1, hint, problem1, ok2, problem2], warnings: []))
        #expect(ordered.map(\.name) == ["c", "e", "a", "b", "d"])
    }
}

private final class FakeHealthClient: HealthReading, @unchecked Sendable {
    struct State: Sendable {
        var report: CoralStatusReport
        var result: DoctorResult?
        var doctorError: String?
    }

    private let state: Locked<State>

    init(report: CoralStatusReport) {
        state = Locked(State(report: report))
    }

    func update(_ mutate: (inout State) -> Void) { state.update(mutate) }

    func snapshot() async throws -> HealthSnapshot {
        HealthSnapshot(report: state.value.report)
    }

    func runDoctor() async throws -> DoctorResult {
        if let error = state.value.doctorError { throw CommandError(error) }
        return state.value.result ?? DoctorResult(checks: [], warnings: [])
    }
}

@Suite @MainActor struct HealthStoreTests {
    @Test("refresh stores the report and a doctor run stores its findings")
    func refreshAndRun() async {
        let result = DoctorResult(
            checks: [DoctorCheck(name: "judge call", message: "one live judge call answered")],
            warnings: [])
        let client = FakeHealthClient(report: report())
        client.update { $0.result = result }
        let store = CoralStore(healthClient: client)

        await store.refreshHealth()
        #expect(store.health?.report.permissionWord == "granted")

        store.runDoctor()
        for _ in 0..<100 where store.doctorRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.doctorResult == result)
        #expect(store.doctorProblem == nil)
    }

    @Test("a failed re-run keeps the findings already shown")
    func failedRerunKeepsFindings() async {
        let result = DoctorResult(
            checks: [DoctorCheck(name: "policy", message: "bad", fix: "repair it")], warnings: [])
        let client = FakeHealthClient(report: report())
        client.update { $0.result = result }
        let store = CoralStore(healthClient: client)
        store.runDoctor()
        for _ in 0..<100 where store.doctorRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.doctorResult == result)

        client.update { $0.doctorError = "diagnostics unavailable" }
        store.runDoctor()
        for _ in 0..<100 where store.doctorRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.doctorResult == result)
        #expect(store.doctorProblem?.contains("diagnostics unavailable") == true)
    }
}
