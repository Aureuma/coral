import CoralCore
import CoralTestSupport
import Foundation
import Testing

@testable import CoralMac

private let lulu = ProcessIdentity(pid: 100, startSeconds: 10, startMicroseconds: 0)
private let programPath = "/opt/invented/tool"

private func snapshot(number: UInt64 = 1, pid: Int32 = 4242) -> AlertSnapshot {
    let endpoint = Endpoint(shown: "example.com", address: "192.0.2.10", port: 443, transport: "TCP")
    let window = WindowToken(lulu: lulu, number: number)
    let fingerprint = AlertID.fingerprint(
        pid: pid, path: programPath, endpoint: endpoint, timeStamp: "10:00:01")
    return AlertSnapshot(
        id: AlertID(window: window, fingerprint: fingerprint), pid: pid, name: "tool",
        path: programPath, args: "--fetch", timeStamp: "10:00:01", endpoint: endpoint,
        scope: .process, duration: .always)
}

private func verifiedProgram(pid: Int32 = 4242) -> VerifiedProgram {
    VerifiedProgram(
        program: Program(
            key: programPath, path: programPath, name: "tool", signer: .unsigned),
        process: ProcessIdentity(pid: pid, startSeconds: 10, startMicroseconds: 0),
        file: FileStamp(device: 1, inode: 2, size: 3, modified: 100, changed: 100))
}

private func intentState() -> JournalState {
    JournalState(
        intent: PressIntent(
            operation: "op-1", lulu: lulu, fingerprint: "0123456789abcdef", program: nil,
            path: programPath,
            endpoint: Endpoint(shown: "example.com", address: "192.0.2.10", port: 443, transport: "TCP"),
            action: .block, duration: .once, time: Date(timeIntervalSince1970: 1_800_000_000),
            ruleIDsBefore: ["rule-1"]))
}

/// Asks like a notifier outside the app, or answers as told. Counts every authorization request.
private final class StubNotifier: Notifier, @unchecked Sendable {
    var status: NotificationStatus
    var granted = true
    var refuseMessage: String?
    private(set) var authorizeCalls = 0

    init(status: NotificationStatus) { self.status = status }

    func status() async -> NotificationStatus { status }

    func requestAuthorization() async throws -> Bool {
        authorizeCalls += 1
        if let refuseMessage { throw NotificationError(refuseMessage) }
        status = granted ? .authorized : .denied
        return granted
    }

    func post(_ notice: Notice) async throws {}
}

@Suite struct ListenCommandTests {
    private struct Scratch {
        let folder: TemporaryFolder
        let paths: CoralPaths
        let home: String

        init() throws {
            folder = try TemporaryFolder()
            paths = CoralPaths(home: folder.url, dataDirectory: folder.url.appending(path: "data"))
            home = folder.url.path(percentEncoded: false)
        }

        func open() throws -> Ledger { try Ledger(paths.database) }
    }

    @Test("C14.7: listen on sets the switch, removes paused and the stop file, prints the ledger path")
    func listenOn() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        try ledger.setOn(false)
        try ledger.setSetting("paused", to: "1")
        let journal = JournalFile(paths: scratch.paths)
        try journal.saveStop(
            StopRecord(reason: "conflict", at: Date(timeIntervalSince1970: 1_800_000_000), pid: 7))

        let output = try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)

        #expect(output.lines.first == "listen acting: on")
        #expect(output.lines.contains { $0.contains(scratch.paths.database.path) })
        #expect(try ledger.isOn())
        #expect(try journal.stopRecord() == nil)
    }

    @Test("C14.7: listen off clears the switch only and keeps the stop file")
    func listenOff() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        try ledger.setOn(true)
        let journal = JournalFile(paths: scratch.paths)
        let stop = StopRecord(
            reason: "conflict", at: Date(timeIntervalSince1970: 1_800_000_000), pid: 7)
        try journal.saveStop(stop)

        let output = try ListenCommand.setOn(
            false, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)

        #expect(output.lines.first == "listen acting: off, log-only")
        #expect(output.lines.contains { $0.contains(scratch.paths.database.path) })
        #expect(try !ledger.isOn())
        #expect(try journal.stopRecord() == stop)
    }

    @Test("listen on with clearStop false sets the switch and keeps the stop file")
    func listenOnKeepsStop() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        try ledger.setOn(false)
        let journal = JournalFile(paths: scratch.paths)
        let stop = StopRecord(
            reason: "conflict", at: Date(timeIntervalSince1970: 1_800_000_000), pid: 7)
        try journal.saveStop(stop)

        let output = try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal,
            clearStop: false)

        #expect(output.lines.first == "listen acting: on")
        #expect(try ledger.isOn())
        #expect(try journal.stopRecord() == stop)
    }

    @Test("C14.7: a damaged journal warns once, the switch is still set, the journal bytes stay unchanged")
    func damagedJournalWarns() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        try ledger.setOn(true)
        let journal = JournalFile(paths: scratch.paths)
        let stop = StopRecord(
            reason: "conflict", at: Date(timeIntervalSince1970: 1_800_000_000), pid: 7)
        try journal.saveStop(stop)
        try PrivateFile.write(Data("cut off".utf8), to: scratch.paths.journal)
        let bytesBefore = try Data(contentsOf: scratch.paths.journal)

        let off = try ListenCommand.setOn(
            false, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)
        #expect(off.lines.first == "listen acting: off, log-only")
        #expect(try !ledger.isOn())
        #expect(try journal.stopRecord() == stop)

        let on = try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)
        #expect(on.lines.first == "listen acting: on")
        #expect(try ledger.isOn())
        #expect(try journal.stopRecord() == nil)

        for output in [off, on] {
            let warnings = output.lines.filter { $0.hasPrefix("warning:") }
            #expect(warnings.count == 1)
            #expect(warnings.first?.contains(scratch.paths.journal.path) == true)
            #expect(warnings.first?.contains("is damaged") == true)
            #expect(warnings.first?.contains("stays stopped until it is settled") == true)
        }
        #expect(try Data(contentsOf: scratch.paths.journal) == bytesBefore)
    }

    @Test("C14.7: an unresolved intent warns once, the switch is still set, the journal bytes stay unchanged")
    func intentWarns() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        try ledger.setOn(true)
        let journal = JournalFile(paths: scratch.paths)
        try journal.save(intentState())
        let bytesBefore = try Data(contentsOf: scratch.paths.journal)

        let off = try ListenCommand.setOn(
            false, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)
        #expect(try !ledger.isOn())
        #expect(try JournalFile(paths: scratch.paths).load().intent != nil)

        let on = try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)
        #expect(try ledger.isOn())

        for output in [off, on] {
            let warnings = output.lines.filter { $0.hasPrefix("warning:") }
            #expect(warnings.count == 1)
            #expect(warnings.first?.contains(scratch.paths.journal.path) == true)
            #expect(warnings.first?.contains("unresolved intent") == true)
            #expect(warnings.first?.contains("stays stopped until it is settled") == true)
        }
        #expect(try Data(contentsOf: scratch.paths.journal) == bytesBefore)
    }

    @Test("watches and pressed marks alone print no journal warning")
    func watchesDoNotWarn() throws {
        let scratch = try Scratch()
        let ledger = try scratch.open()
        let journal = JournalFile(paths: scratch.paths)
        try journal.save(
            JournalState(
                watches: [
                    Watch(
                        operation: "op-0", path: programPath, ruleIDsBefore: [],
                        until: Date(timeIntervalSince1970: 1_800_000_120))
                ],
                pressed: [PressedMark(lulu: lulu, fingerprint: "0123456789abcdef")]))

        let output = try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: ledger, journal: journal)

        #expect(output.lines.first == "listen acting: on")
        #expect(output.lines.allSatisfy { !$0.hasPrefix("warning:") })
        #expect(try ledger.isOn())
    }

    private static let switchOnNow = Date(timeIntervalSince1970: 1_800_000_000)

    private func goodSources(
        passive: LuLuPassiveMode = .off, job: ListenerServiceStatus = .enabled,
        judgeFound: Bool = true, alive: Bool = true
    ) -> ListenOnSources {
        ListenOnSources(
            jobStatus: { job }, passiveMode: { passive },
            judgePath: { _ in judgeFound ? "/opt/invented/omp" : nil },
            isProcessAlive: { _ in alive })
    }

    private func writePolicy(
        _ scratch: Scratch, _ text: String = "on_undecided = \"leave\"\n"
    ) throws {
        try PrivateFile.write(Data(text.utf8), to: scratch.paths.policy)
    }

    private func writeReport(
        _ scratch: Scratch, permission: ListenStatus.Permission, ts: Int, lostSince: Int? = nil
    ) throws {
        var report = ListenStatus(pid: 4242, ts: ts, permission: permission)
        report.permissionLostSince = lostSince
        try report.save(to: scratch.paths.status)
    }

    /// A scratch folder where nothing is missing: a loading policy and a fresh granted report.
    private func ready(_ scratch: Scratch) throws {
        try writePolicy(scratch)
        try writeReport(scratch, permission: .granted, ts: 1_800_000_000)
    }

    private func turnOn(_ scratch: Scratch, _ sources: ListenOnSources) throws -> CommandOutput {
        try ListenCommand.setOn(
            true, paths: scratch.paths, home: scratch.home, ledger: try scratch.open(),
            journal: JournalFile(paths: scratch.paths), sources: sources,
            now: Self.switchOnNow)
    }

    @Test("listen on with nothing missing prints only the lines from before")
    func listenOnNothingMissing() throws {
        let scratch = try Scratch()
        try ready(scratch)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 2)
        #expect(output.lines.first == "listen acting: on")
        #expect(output.lines.last?.contains(scratch.paths.database.path) == true)
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names missing LuLu permission alone and still switches on")
    func listenOnPermissionMissing() throws {
        let scratch = try Scratch()
        try writePolicy(scratch)
        try writeReport(scratch, permission: .missing, ts: 1_800_000_000, lostSince: 1_799_999_000)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 4)
        #expect(output.lines[2].contains("permission: missing since"))
        #expect(output.lines[2].contains("run coral permission"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on says not granted yet when access was never granted, no loss time")
    func listenOnPermissionNotGrantedYet() throws {
        let scratch = try Scratch()
        try writePolicy(scratch)
        try writeReport(scratch, permission: .missing, ts: 1_800_000_000)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 4)
        #expect(output.lines[2] == "permission: not granted yet - run coral permission")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names LuLu passive mode alone and still switches on")
    func listenOnPassiveAlone() throws {
        let scratch = try Scratch()
        try ready(scratch)
        let output = try turnOn(scratch, goodSources(passive: .on))
        #expect(output.lines.count == 4)
        #expect(output.lines[2].contains("passive mode is on (no alerts are shown)"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names a missing policy alone and still switches on")
    func listenOnPolicyMissingAlone() throws {
        let scratch = try Scratch()
        try writeReport(scratch, permission: .granted, ts: 1_800_000_000)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 4)
        #expect(output.lines[2].hasPrefix("policy: does not load:"))
        #expect(output.lines[2].contains("missing policy file"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names an invalid policy alone and still switches on")
    func listenOnPolicyInvalidAlone() throws {
        let scratch = try Scratch()
        try writePolicy(scratch, "no_such_key = true\n")
        try writeReport(scratch, permission: .granted, ts: 1_800_000_000)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 4)
        #expect(output.lines[2].hasPrefix("policy: does not load:"))
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names a listener that is not running alone and still switches on")
    func listenOnListenerDeadAlone() throws {
        let scratch = try Scratch()
        try ready(scratch)
        let output = try turnOn(scratch, goodSources(alive: false))
        #expect(output.lines.count == 4)
        #expect(output.lines[2].contains("listener: not running (last report pid 4242"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names an unregistered background job alone and still switches on")
    func listenOnJobMissingAlone() throws {
        let scratch = try Scratch()
        try ready(scratch)
        let output = try turnOn(scratch, goodSources(job: .notRegistered))
        #expect(output.lines.count == 4)
        #expect(output.lines[2] == "background job: not registered - run coral install")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names an unknown background job status alone and still switches on")
    func listenOnJobUnknownAlone() throws {
        let scratch = try Scratch()
        try ready(scratch)
        let output = try turnOn(scratch, goodSources(job: .unknown))
        #expect(output.lines.count == 4)
        #expect(output.lines[2] == "background job: status unknown")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on names a judge program not found at its configured place and still switches on")
    func listenOnJudgeMissingAlone() throws {
        let scratch = try Scratch()
        try writePolicy(
            scratch, "on_undecided = \"leave\"\n\n[judge]\nomp = \"/opt/invented/my-omp\"\n")
        try writeReport(scratch, permission: .granted, ts: 1_800_000_000)
        let output = try turnOn(scratch, goodSources(judgeFound: false))
        #expect(output.lines.count == 4)
        #expect(output.lines[2].contains("judge program /opt/invented/my-omp not found"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on with everything missing names each thing, points to doctor, still switches on")
    func listenOnEverythingMissing() throws {
        let scratch = try Scratch()
        let output = try turnOn(
            scratch, goodSources(passive: .on, job: .notRegistered, judgeFound: false))
        #expect(output.lines.count == 9)
        #expect(output.lines.first == "listen acting: on")
        #expect(
            output.lines[2] == "permission: unknown (no listener report) - run coral permission")
        #expect(output.lines[3].contains("passive mode is on (no alerts are shown)"))
        #expect(output.lines[4].hasPrefix("policy: does not load:"))
        #expect(output.lines[5] == "listener: not running")
        #expect(output.lines[6] == "background job: not registered - run coral install")
        #expect(output.lines[7].contains("judge program omp not found"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen on with a stale report says what was last reported and guesses nothing")
    func listenOnStaleReport() throws {
        let scratch = try Scratch()
        try writePolicy(scratch)
        try writeReport(scratch, permission: .granted, ts: 1_800_000_000 - 1000)
        let output = try turnOn(scratch, goodSources())
        #expect(output.lines.count == 5)
        #expect(output.lines[2].contains("permission: granted at last report"))
        #expect(output.lines[2].contains("(stale)"))
        #expect(output.lines[3].contains("listener: stale report from pid 4242"))
        #expect(output.lines.last == "run coral doctor for the full check")
        #expect(try scratch.open().isOn())
    }

    @Test("listen off prints as before even when sources would find everything missing")
    func listenOffIgnoresSources() throws {
        let scratch = try Scratch()
        let output = try ListenCommand.setOn(
            false, paths: scratch.paths, home: scratch.home, ledger: try scratch.open(),
            journal: JournalFile(paths: scratch.paths),
            sources: goodSources(passive: .on, job: .notFound, judgeFound: false),
            now: Self.switchOnNow)
        #expect(output.lines.count == 2)
        #expect(output.lines.first == "listen acting: off, log-only")
        #expect(try !scratch.open().isOn())
    }

    @Test("C14.24: check dumps a full verified window and changes nothing in it")
    func checkFull() async {
        let clock = FakeClock()
        let windows = FakeWindowDriver(clock: clock)
        let snap = snapshot()
        windows.state.update { $0.windows = [.full(snap)] }
        let verifier = FakeProgramVerifier(clock: clock)
        verifier.state.update { $0.outcomes[snap.pid] = .verified(verifiedProgram(pid: snap.pid)) }

        let output = await ListenCommand.check(
            windows: windows, verifier: verifier, luluVerified: { _ in true })

        let text = output.lines.joined(separator: "\n")
        #expect(output.failures.isEmpty)
        #expect(text.contains("permission for LuLu: granted"))
        #expect(text.contains("LuLu (pid 100): verified"))
        #expect(text.contains("window 1: full"))
        #expect(text.contains("example.com:443 (TCP) address 192.0.2.10"))
        #expect(text.contains(programPath))
        #expect(text.contains("pid 4242"))
        #expect(text.contains("program check: verified (unsigned)"))
        #expect(text.contains("would do:"))
        #expect(output.lines.last == "check changed nothing in the window")
        #expect(windows.state.value.changes.isEmpty)
    }

    @Test("C14.24: check reports details closed for a collapsed window and opens nothing")
    func checkCollapsed() async {
        let clock = FakeClock()
        let windows = FakeWindowDriver(clock: clock)
        let token = WindowToken(lulu: lulu, number: 2)
        windows.state.update {
            $0.windows = [.collapsed(token, name: "tool", endpoint: "example.com")]
        }
        let verifier = FakeProgramVerifier(clock: clock)

        let output = await ListenCommand.check(
            windows: windows, verifier: verifier, luluVerified: { _ in true })

        let text = output.lines.joined(separator: "\n")
        #expect(output.failures.isEmpty)
        #expect(text.contains("window 2: details closed"))
        #expect(text.contains("endpoint: example.com"))
        #expect(text.contains("program check: not checked (details closed)"))
        #expect(text.contains("this check opens nothing"))
        #expect(output.lines.last == "check changed nothing in the window")
        #expect(windows.state.value.changes.isEmpty)
    }

    @Test("C14.24: check reports an unreadable window and an unverified program, exits 0")
    func checkRefused() async {
        let clock = FakeClock()
        let windows = FakeWindowDriver(clock: clock)
        let snap = snapshot(number: 1)
        let other = WindowToken(lulu: lulu, number: 3)
        windows.state.update {
            $0.windows = [.full(snap), .unreadable(other, "window is too deep")]
        }
        let verifier = FakeProgramVerifier(clock: clock)
        verifier.state.update {
            $0.outcomes[snap.pid] = .unverified(
                "running code differs from the file",
                process: ProcessIdentity(pid: snap.pid, startSeconds: 10, startMicroseconds: 0))
        }

        let output = await ListenCommand.check(
            windows: windows, verifier: verifier, luluVerified: { _ in false })

        let text = output.lines.joined(separator: "\n")
        #expect(output.failures.isEmpty)
        #expect(text.contains("LuLu (pid 100): not verified"))
        #expect(text.contains("window 3: unreadable: window is too deep"))
        #expect(text.contains("program check: not verified: running code differs from the file"))
        #expect(text.contains("would do: press nothing"))
        #expect(output.lines.last == "check changed nothing in the window")
        #expect(windows.state.value.changes.isEmpty)
    }

    @Test("C14.24: check without permission prompts for nothing and still exits 0")
    func checkNoPermission() async {
        let clock = FakeClock()
        let windows = FakeWindowDriver(clock: clock)
        windows.state.update { $0.permitted = false }
        let verifier = FakeProgramVerifier(clock: clock)

        let output = await ListenCommand.check(
            windows: windows, verifier: verifier, luluVerified: { _ in true })

        let text = output.lines.joined(separator: "\n")
        #expect(output.failures.isEmpty)
        #expect(text.contains("permission for LuLu: not granted"))
        #expect(text.contains("no permission for LuLu"))
        #expect(output.lines.last == "check changed nothing in the window")
        // requestPermission is the only recorded change the fake can make without a window.
        #expect(windows.state.value.changes.isEmpty)
    }

    @Test("C14.24: check with LuLu-only granted but Accessibility off dumps nothing")
    func checkClassicDenied() async {
        let clock = FakeClock()
        let windows = FakeWindowDriver(clock: clock)
        windows.state.update {
            $0.permitted = true
            $0.classicPermitted = false
            $0.windows = [.full(snapshot())]
        }
        let verifier = FakeProgramVerifier(clock: clock)

        let output = await ListenCommand.check(
            windows: windows, verifier: verifier, luluVerified: { _ in true })

        let text = output.lines.joined(separator: "\n")
        #expect(output.failures.isEmpty)
        #expect(text.contains("permission for LuLu: granted"))
        #expect(text.contains("Accessibility: off"))
        #expect(text.contains("not readable until Coral is on under Accessibility"))
        #expect(!text.contains("window 1: full"))
        #expect(output.lines.last == "check changed nothing in the window")
        #expect(windows.state.value.changes.isEmpty)
    }

    @Test("permission in the app prompts once for LuLu and says whether it is granted")
    func permissionGrantedAndNot() throws {
        let clock = FakeClock()
        let driver = FakeWindowDriver(clock: clock)
        let granted = try PermissionCommand.run(driver: driver, perAppSupported: true)
        #expect(granted.lines == ["LuLu access: granted.", "Accessibility: on."])
        #expect(driver.state.value.changes == [.requestPermission])

        let refused = FakeWindowDriver(clock: clock)
        refused.state.update { $0.permitted = false }
        #expect(
            try PermissionCommand.run(driver: refused, perAppSupported: true).lines
                == ["LuLu access: not granted yet.", "Accessibility: off."])
    }

    @Test("C14.25: permission below macOS 27.3 refuses with the spec text and prompts for nothing")
    func permissionUnsupported() {
        let driver = FakeWindowDriver(clock: FakeClock())
        let error = #expect(throws: CommandError.self) {
            try PermissionCommand.run(driver: driver, perAppSupported: false)
        }
        #expect(error?.description == PermissionCommand.unsupportedText)
        #expect(driver.state.value.changes.isEmpty)
    }

    @Test("C14.4: notify status reports the state and never prompts")
    func notifyStatusNeverPrompts() async {
        for (status, word) in [
            (NotificationStatus.notDetermined, "notifications: not determined"),
            (.denied, "notifications: denied"),
            (.authorized, "notifications: authorized"),
            (.unavailable, "notifications: not available outside Coral.app"),
        ] {
            let notifier = StubNotifier(status: status)
            let output = await NotifyCommand.status(notifier: notifier)
            #expect(output.lines == [word])
            #expect(notifier.authorizeCalls == 0)
            #expect(notifier.status == status)
        }
    }

    @Test("notify on asks and reports the answer; outside the app it refuses without asking")
    func notifyOn() async throws {
        let allowed = StubNotifier(status: .notDetermined)
        let output = try await NotifyCommand.on(notifier: allowed)
        #expect(output.lines == ["notifications: authorized"])
        #expect(allowed.authorizeCalls == 1)

        let denied = StubNotifier(status: .notDetermined)
        denied.granted = false
        #expect(try await NotifyCommand.on(notifier: denied).lines == ["notifications: denied"])

        let outside = StubNotifier(status: .unavailable)
        outside.refuseMessage = "notifications can only be allowed from inside Coral.app"
        do {
            _ = try await NotifyCommand.on(notifier: outside)
            Issue.record("expected a refusal")
        } catch let error as CommandError {
            #expect(error.description == "notifications can only be allowed from inside Coral.app")
        }
    }
}
