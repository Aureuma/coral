import CoralCore
import Foundation

/// The fast local seams `listen on` reads after switching on. Everything is read only and
/// nothing here asks the judge or waits. Faked in tests.
public struct ListenOnSources: Sendable {
    public var jobStatus: @Sendable () -> ListenerServiceStatus
    public var passiveMode: @Sendable () -> LuLuPassiveMode
    /// Finds a judge program by the configured name or path; nil when not found.
    public var judgePath: @Sendable (_ name: String) -> String?
    public var isProcessAlive: @Sendable (Int32) -> Bool

    public init(
        jobStatus: @escaping @Sendable () -> ListenerServiceStatus,
        passiveMode: @escaping @Sendable () -> LuLuPassiveMode,
        judgePath: @escaping @Sendable (_ name: String) -> String?,
        isProcessAlive: @escaping @Sendable (Int32) -> Bool = CoralStatus.systemProcessAlive
    ) {
        self.jobStatus = jobStatus
        self.passiveMode = passiveMode
        self.judgePath = judgePath
        self.isProcessAlive = isProcessAlive
    }

    /// The real seams for the installation in `layout`: the background job as `status` and
    /// `doctor` ask it, LuLu's passive mode from its preferences file alone, and the judge
    /// program by doctor's search.
    public static func live(layout: InstallLayout) -> ListenOnSources {
        ListenOnSources(
            jobStatus: { ListenerService(layout: layout).status(timeout: 2) },
            passiveMode: { SystemLuLuChecker.passiveMode(in: SystemLuLuChecker.folder) },
            judgePath: {
                CoralDoctor.resolveProgram(
                    $0, pathEnvironment: ProcessInfo.processInfo.environment["PATH"])
            })
    }
}

/// `coral listen on|off` and `coral listen check` (§8.1 of spec-core, §§11–12 of spec-live).
public enum ListenCommand {
    /// Sets the one switch in the ledger. `on` also removes the stop file, unless `clearStop`
    /// is false: the window passes false so a stop that arrives after its review survives, and
    /// only the CLI `listen on` passes true. The journal is never
    /// touched: an open intent is worked off at listener start and can stop Coral again, and a
    /// damaged journal keeps Coral stopped. Both print one warning line in those cases and still
    /// set the switch. Prints the ledger path that was switched.
    ///
    /// Switching on always sets the switch. With `sources` it then prints one plain line for
    /// each thing that keeps Coral from answering right now (the listener's last permission
    /// report, LuLu's passive mode, the policy, the listener and its background job, and the
    /// judge program at its configured place), in the wording `status` and `doctor` use, and
    /// ends with a line pointing to `coral doctor` when anything is missing. The checks are
    /// fast and local only: nothing asks the judge, and a stale listener report is named as
    /// last reported, never guessed at. `listen off` ignores `sources` and prints as before.
    public static func setOn(
        _ on: Bool, paths: CoralPaths, home: String, ledger: any LedgerStore, journal: any Journal,
        sources: ListenOnSources? = nil, now: Date = Date(), clearStop: Bool = true
    ) throws -> CommandOutput {
        let journalPath = DisplayText.clean(paths.journal.path(percentEncoded: false))
        var warning: String?
        do {
            if try journal.load().intent != nil {
                warning =
                    "warning: the press journal at \(journalPath) holds an unresolved intent; "
                    + "Coral stays stopped until it is settled"
            }
        } catch {
            warning =
                "warning: the press journal at \(journalPath) is damaged; "
                + "Coral stays stopped until it is settled"
        }
        try ledger.setOn(on)
        if on, clearStop { try journal.removeStop() }
        let line = on ? "listen acting: on" : "listen acting: off, log-only"
        var lines = [
            line,
            "ledger: \(DisplayText.clean(paths.database.path(percentEncoded: false)))",
        ]
        if let warning { lines.append(warning) }
        if on, let sources {
            let problems = onProblems(paths: paths, home: home, sources: sources, now: now)
            lines.append(contentsOf: problems)
            if !problems.isEmpty {
                lines.append("run coral doctor for the full check")
            }
        }
        return CommandOutput(lines: lines)
    }

    /// One line per thing that keeps Coral from answering right now, in a fixed order:
    /// permission as last reported, LuLu's passive mode, the policy, the listener and its
    /// background job, then the judge program. Empty when nothing is missing.
    static func onProblems(
        paths: CoralPaths, home: String, sources: ListenOnSources, now: Date
    ) -> [String] {
        var lines: [String] = []
        let report: ListenStatus?
        var reportProblem: String?
        do {
            report = try ListenStatus.load(from: paths.status)
        } catch {
            report = nil
            reportProblem = DisplayText.clean("\(error)")
        }
        let stale = report?.isStale(at: now) ?? false
        let reportTime = report.map { DisplayText.time(Date(timeIntervalSince1970: TimeInterval($0.ts))) }
        // Permission, as the listener last reported it. A stale report says what it last
        // said and that it is stale; nothing here guesses the present state.
        if let report {
            switch report.permission {
            case .granted:
                if stale {
                    lines.append(
                        "permission: granted at last report \(reportTime ?? "unknown") (stale) "
                            + "- run coral permission")
                }
            case .missing:
                if stale {
                    if let lost = report.permissionLostSince {
                        lines.append(
                            "permission: missing since "
                                + "\(DisplayText.time(Date(timeIntervalSince1970: TimeInterval(lost)))) "
                                + "(last report \(reportTime ?? "unknown")) - run coral permission")
                    } else {
                        lines.append(
                            "permission: not granted yet at last report "
                                + "\(reportTime ?? "unknown") - run coral permission")
                    }
                } else if let lost = report.permissionLostSince {
                    lines.append(
                        "permission: missing since "
                            + "\(DisplayText.time(Date(timeIntervalSince1970: TimeInterval(lost)))) "
                            + "- run coral permission")
                } else {
                    lines.append("permission: not granted yet - run coral permission")
                }
            case .unknown:
                lines.append(
                    stale
                        ? "permission: unknown at last report \(reportTime ?? "unknown") "
                            + "- run coral permission"
                        : "permission: unknown - run coral permission")
            }
        } else if reportProblem != nil {
            lines.append("permission: unknown (listener report is damaged) - run coral permission")
        } else {
            lines.append("permission: unknown (no listener report) - run coral permission")
        }
        switch sources.passiveMode() {
        case .off:
            break
        case .on:
            lines.append(
                "LuLu: passive mode is on (no alerts are shown) - turn passive mode off in "
                    + "LuLu's Modes settings")
        case .unknown:
            lines.append(
                "LuLu: passive mode could not be read - check passive mode in LuLu's Modes "
                    + "settings and turn it off")
        }
        let reading = loadPolicy(paths: paths, home: home)
        if let problem = reading.problem {
            lines.append("policy: does not load: \(DisplayText.clean(problem))")
        }
        if let reportProblem {
            lines.append("listener: report is damaged: \(reportProblem)")
        } else if let report {
            if stale {
                let age = CoralStatus.ageText(
                    seconds: max(0, Int(now.timeIntervalSince1970) - report.ts))
                lines.append(
                    "listener: stale report from pid \(report.pid) at \(reportTime ?? "unknown") "
                        + "(\(age) ago)")
            } else if !sources.isProcessAlive(report.pid) {
                lines.append(
                    "listener: not running (last report pid \(report.pid) at "
                        + "\(reportTime ?? "unknown"))")
            }
        } else {
            lines.append("listener: not running")
        }
        switch sources.jobStatus() {
        case .enabled:
            break
        case .requiresApproval:
            lines.append(
                "background job: waiting for approval - approve Coral under System Settings "
                    + "> General > Login Items")
        case .notRegistered:
            lines.append("background job: not registered - run coral install")
        case .notFound:
            lines.append("background job: not found (not registered) - run coral install")
        case .unknown:
            lines.append("background job: status unknown")
        }
        let ompName = reading.policy?.judge.omp ?? "omp"
        if sources.judgePath(ompName) == nil {
            lines.append(
                "judge program \(DisplayText.clean(ompName)) not found - install the judge (omp) "
                    + "or set [judge] omp in the policy")
        }
        return lines
    }

    /// Read-only dump of every open LuLu window. Permission is only checked, never asked for, and
    /// no window is opened, changed or pressed, so the result is always exit 0.
    public static func check(
        windows: any WindowDriver,
        verifier: any ProgramVerifier,
        luluVerified: @escaping @Sendable (Int32) -> Bool
    ) async -> CommandOutput {
        var lines: [String] = []
        let permitted = windows.isPermitted()
        let classic = windows.isClassicPermitted()
        lines.append("permission for LuLu: \(permitted ? "granted" : "not granted")")
        lines.append("Accessibility: \(classic ? "on" : "off")")
        if !permitted {
            lines.append("LuLu windows: no permission for LuLu")
            lines.append("check changed nothing in the window")
            return CommandOutput(lines: lines)
        }
        if !classic {
            lines.append("LuLu windows: not readable until Coral is on under Accessibility")
            lines.append("check changed nothing in the window")
            return CommandOutput(lines: lines)
        }
        let list: WindowList
        switch windows.list() {
        case .success(let listed):
            list = listed
        case .failure(let failure):
            lines.append("LuLu windows: \(unavailableText(failure))")
            lines.append("check changed nothing in the window")
            return CommandOutput(lines: lines)
        }
        let verified = luluVerified(list.lulu.pid)
        lines.append("LuLu (pid \(list.lulu.pid)): \(verified ? "verified" : "not verified")")
        if list.windows.isEmpty { lines.append("LuLu windows: none") }
        for token in list.windows {
            switch windows.read(token) {
            case .invalid:
                lines.append("window \(token.number): invalid")
                lines.append("  would do: press nothing")
            case .reading(.unreadable(_, let reason)):
                lines.append(
                    "window \(token.number): unreadable: \(DisplayText.clean(reason))")
                lines.append("  program check: not checked")
                lines.append("  would do: press nothing")
            case .reading(.collapsed(_, let name, let endpoint)):
                lines.append("window \(token.number): details closed")
                lines.append(
                    "  program: \"\(DisplayText.quotable(name))\" "
                        + "endpoint: \(DisplayText.clean(endpoint))")
                lines.append("  program check: not checked (details closed)")
                lines.append(
                    "  would do: when switched on and untouched, open the details once, "
                        + "read the full alert and decide; this check opens nothing")
            case .reading(.full(let snapshot)):
                lines.append(
                    contentsOf: await fullLines(
                        snapshot, verifier: verifier, luluVerified: verified, listedAt: list.listedAt))
            }
        }
        lines.append("check changed nothing in the window")
        return CommandOutput(lines: lines)
    }

    private static func fullLines(
        _ snapshot: AlertSnapshot, verifier: any ProgramVerifier, luluVerified: Bool, listedAt: UInt64
    ) async -> [String] {
        var lines = ["window \(snapshot.id.window.number): full"]
        var endpoint =
            "\(DisplayText.clean(snapshot.endpoint.shown)):\(snapshot.endpoint.port) "
            + "(\(DisplayText.clean(snapshot.endpoint.transport)))"
        if let address = snapshot.endpoint.address {
            endpoint += " address \(DisplayText.clean(address))"
        }
        lines.append(
            "  program: \"\(DisplayText.quotable(snapshot.name, limit: 40))\" "
                + "pid \(snapshot.pid) path \"\(DisplayText.quotable(snapshot.path))\" "
                + "args \"\(DisplayText.quotable(snapshot.args))\"")
        lines.append("  endpoint: \(endpoint)")
        lines.append(
            "  scope: \(scopeWord(snapshot.scope)) duration: \(durationWord(snapshot.duration)) "
                + "time stamp: \(DisplayText.clean(snapshot.timeStamp))")
        let request = VerificationRequest(
            pid: snapshot.pid, path: snapshot.path, windowFirstSeen: listedAt)
        switch await verifier.verify(request) {
        case .verified(let checked):
            lines.append(
                "  program check: verified (\(DisplayText.signer(checked.program.signer)))")
            lines.append(
                luluVerified
                    ? "  would do: decide from the policy and press Allow or Block "
                        + "if every guard still passes"
                    : "  would do: press nothing until LuLu verifies")
        case .unverified(let reason, _):
            lines.append(
                "  program check: not verified: \(DisplayText.clean(reason))")
            lines.append("  would do: press nothing; the listener tries again")
        case .startedAfterAlert:
            lines.append(
                "  program check: not verified: the process started after the alert appeared")
            lines.append("  would do: leave this alert for good")
        }
        return lines
    }

    private static func unavailableText(_ failure: WindowsUnavailable) -> String {
        switch failure {
        case .noPermission: "no permission for LuLu"
        case .noLuLu: "LuLu is not running"
        case .untrustedLuLu(let reason): "LuLu is not verified: \(DisplayText.clean(reason))"
        case .unreadable(let reason): "unreadable: \(DisplayText.clean(reason))"
        }
    }

    private static func scopeWord(_ scope: RuleScope) -> String {
        switch scope {
        case .process: "process"
        case .processAndChildren: "process + kids"
        case .remoteEndpoint: "remote endpoint"
        }
    }

    private static func durationWord(_ duration: ShownDuration) -> String {
        switch duration {
        case .always: return "always"
        case .processLifetime: return "process lifetime"
        case .once: return "once"
        case .expires(let hours, let minutes):
            let h = hours.map(String.init) ?? "?"
            let m = minutes.map(String.init) ?? "?"
            return "expires in \(h)h \(m)m"
        }
    }
}
