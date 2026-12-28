import CoralCore
import CoralMac
import Foundation

/// One thing Overview shows and, where it has one, the section that fixes it.
public struct OverviewProblem: Equatable, Sendable, Identifiable {
    public var text: String
    public var section: CoralSection?
    /// True when this problem keeps the switch from turning on.
    public var blocksTurningOn: Bool

    public var id: String { text }

    public init(text: String, section: CoralSection?, blocksTurningOn: Bool) {
        self.text = text
        self.section = section
        self.blocksTurningOn = blocksTurningOn
    }
}

/// One neutral fact row: a label and what is known, never a guessed green.
public struct OverviewFact: Equatable, Sendable, Identifiable {
    public var label: String
    public var value: String

    public var id: String { label }

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// Everything Overview derives from one status report. Pure, so every state is testable
/// without a window, a job or a listener.
public struct OverviewPresentation: Equatable, Sendable {
    /// Nil when the ledger could not be read and the switch state is unknown.
    public var switchOn: Bool?
    public var problems: [OverviewProblem] = []
    public var facts: [OverviewFact] = []
    /// The dedicated missing-access banner text, when the fresh listener report says
    /// LuLu access is missing. The same fact also appears in `problems`.
    public var missingAccessText: String?

    public init() {}

    public var switchIsOn: Bool { switchOn == true }

    public var canTurnOn: Bool {
        switchOn == false && problems.allSatisfy { !$0.blocksTurningOn }
    }

    /// The off sentence, shown only with a fresh listener report behind it.
    public var offExplanation: String? {
        guard switchOn == false else { return nil }
        return "Off. Coral can still check alerts and ask the judge. It won’t press anything."
    }

    public static func make(report: CoralStatusReport, now: Date) -> OverviewPresentation {
        var presentation = OverviewPresentation()
        presentation.switchOn = report.switchOn
        let fresh = report.reportTime != nil && !report.listenerStale
        let reportTime = DisplayText.time(report.reportTime ?? now)
        let reportAge = CoralStatus.ageText(seconds: report.reportAgeSeconds ?? 0)

        func problem(_ text: String, _ section: CoralSection?, blocks: Bool = false) {
            presentation.problems.append(
                OverviewProblem(text: text, section: section, blocksTurningOn: blocks))
        }

        if let ledgerProblem = report.ledgerProblem {
            problem("The switch cannot be read (the ledger: \(ledgerProblem)).", .help, blocks: true)
        } else if report.ledgerMissing {
            problem(
                "There is no ledger yet, so the switch is off. Run coral install first.", .help, blocks: true)
        }
        if let stopProblem = report.stopProblem {
            problem("The stop record cannot be read: \(stopProblem).", .help, blocks: true)
        }
        if let stoppedSince = report.stoppedSince {
            problem(
                "Stopped at \(DisplayText.time(stoppedSince)): \(report.stopReason ?? "no reason recorded"). "
                    + "Investigate first. The window never clears a stop; only you running "
                    + "coral listen on in a terminal does.",
                .help, blocks: true)
        }
        if let damaged = report.journalDamagedPath {
            problem(
                "The press journal is damaged (\(DisplayText.clean(damaged))). Look at the alert "
                    + "in LuLu, then remove the file.",
                .activity, blocks: true)
        } else if report.journalIntent {
            problem(
                "A press is not yet confirmed. Coral stays stopped until the press journal settles.",
                .activity, blocks: true)
        }
        if let locked = report.screenLockedSince, fresh {
            problem(
                "Screen locked since \(DisplayText.time(locked)). Coral cannot press anything while locked.",
                .health)
        }
        if let problemText = report.listenerProblem {
            problem(
                "Listener report is damaged: \(problemText). Live facts are unknown.", .health, blocks: true)
        } else if report.reportTime == nil {
            problem(
                "No listener report yet. Until a fresh report arrives, live facts are unknown.", .health,
                blocks: true)
        } else if report.listenerStale {
            problem(
                "Last report \(reportTime) (\(reportAge) ago) is stale, so live facts are unknown. "
                    + "Never a green status, just the last word the listener had.",
                .health, blocks: true)
        }
        if fresh, !report.listenerRunning {
            problem("The listener is not running (last report at \(reportTime)).", .health, blocks: true)
        }
        switch report.permissionWord {
        case "granted":
            break
        case "missing":
            let text = "LuLu access is missing. Grant it in Permissions & Health, then refresh."
            presentation.missingAccessText = text
            problem(text, .health, blocks: true)
        default:
            problem(
                "LuLu access is unknown until a fresh listener report confirms it.", .health, blocks: true)
        }
        switch report.jobStatus {
        case .enabled:
            break
        case .requiresApproval:
            problem(
                "The background job is waiting for approval under System Settings > General > Login Items.",
                .health, blocks: true)
        case .notRegistered, .notFound:
            problem("The background job is not installed. Run coral install first.", .help, blocks: true)
        case .unknown:
            problem("The background job status is unknown.", .health, blocks: true)
        }
        if !report.luluInstalled {
            problem("LuLu is not installed, so there are no alerts to answer.", .health, blocks: true)
        } else if report.luluRunningPID == nil {
            problem("LuLu is not running.", .health, blocks: true)
        }
        if report.luluPassive == .on {
            problem(
                "LuLu passive mode is on (no alerts are shown). Turn passive mode off in LuLu, then refresh.",
                .health, blocks: true)
        } else if report.luluPassive == .unknown, report.luluInstalled {
            problem(
                "LuLu passive mode could not be read. Check it in LuLu and turn it off.", .health,
                blocks: true)
        }
        if let policyProblem = report.policyProblem {
            problem("The policy does not load: \(policyProblem)", .rules, blocks: true)
        }
        if let rulesProblem = report.rulesProblem {
            problem("LuLu's rules cannot be read: \(rulesProblem)", .rules)
        }
        if report.notifications != .authorized {
            problem(
                "Notifications are \(NotificationWord.make(report.notifications)). Coral can still act; "
                    + "fix this in Permissions & Health.",
                .health)
        }
        if let installed = report.installedVersion, installed != CoralVersion.current {
            problem(
                "The installed app is \(DisplayText.clean(installed)) and this window is "
                    + "\(CoralVersion.current). Quit and reinstall from Updates & Help.",
                .help)
        }
        if let down = report.judgeDownSince, fresh {
            var text = "Judge unreachable since \(DisplayText.time(down))"
            if let error = report.judgeError { text += ": \(error)" }
            text += ". "
            switch report.onUndecided {
            case .allowAll:
                text += "Under allow_all, undecided alerts may be allowed for the process lifetime."
            case .leave, nil:
                text += "Under leave, alerts wait and Coral retries."
            }
            problem(text, .judge)
        }

        presentation.facts.append(OverviewFact(label: "Background job", value: jobWord(report.jobStatus)))
        presentation.facts.append(OverviewFact(label: "Listener", value: listenerWord(report, fresh: fresh)))
        presentation.facts.append(
            OverviewFact(label: "Judge", value: judgeWord(report, fresh: fresh)))
        presentation.facts.append(
            OverviewFact(label: "Policy", value: policyWord(report)))
        if !report.openAlerts.isEmpty {
            presentation.facts.append(
                OverviewFact(
                    label: "Open alerts",
                    value:
                        "\(report.openAlerts.count) waiting\(report.unclearTwins > 0 ? ", \(report.unclearTwins) held because two identical alerts cannot be told apart" : "")"
                ))
        }
        return presentation
    }

    private static func jobWord(_ status: ListenerServiceStatus) -> String {
        switch status {
        case .enabled: "Enabled"
        case .requiresApproval: "Waiting for approval"
        case .notRegistered: "Not registered"
        case .notFound: "Not found"
        case .unknown: "Unknown"
        }
    }

    private static func listenerWord(_ report: CoralStatusReport, fresh: Bool) -> String {
        guard let reportTime = report.reportTime else { return "No report yet" }
        let time = DisplayText.time(reportTime)
        let age = CoralStatus.ageText(seconds: report.reportAgeSeconds ?? 0)
        if report.listenerStale { return "Last report \(time) (\(age) ago), stale" }
        if report.listenerRunning { return "Running, last report \(time) (\(age) ago)" }
        return "Not running, last report \(time)"
    }

    private static func judgeWord(_ report: CoralStatusReport, fresh: Bool) -> String {
        if let down = report.judgeDownSince, fresh {
            return "Unreachable since \(DisplayText.time(down))"
        }
        guard fresh, let milliseconds = report.lastAnswerMilliseconds else {
            return "No answer recorded"
        }
        return "Last answer \(milliseconds) ms"
    }

    private static func policyWord(_ report: CoralStatusReport) -> String {
        guard report.policyLoads else { return "Does not load" }
        switch report.onUndecided {
        case .allowAll: return "Loads, on_undecided allow_all"
        case .leave: return "Loads, on_undecided leave"
        case nil: return "Loads"
        }
    }
}

enum NotificationWord {
    static func make(_ status: NotificationStatus) -> String {
        switch status {
        case .notDetermined: "not decided yet"
        case .denied: "denied"
        case .authorized: "authorized"
        case .unavailable: "not available here"
        @unknown default: "unknown"
        }
    }
}

/// Row wording for one listener decision, shared by Overview's last five.
public enum RecentAlertWording {
    public static func verdictWord(_ verdict: LogRecord.Verdict) -> String {
        switch verdict {
        case .allow: "Allow"
        case .block: "Block"
        case .left: "Left"
        case .closed: "Closed"
        case .closedBeforeAnswered: "Closed before answer"
        case .unconfirmed: "Not confirmed"
        case .confirmationMismatch: "Rule mismatch"
        case .notice: "Notice"
        }
    }

    public static func symbolName(_ verdict: LogRecord.Verdict) -> String {
        switch verdict {
        case .allow: "checkmark.circle"
        case .block: "xmark.octagon"
        case .left: "hand.raised"
        case .closed, .closedBeforeAnswered: "minus.circle"
        case .unconfirmed, .confirmationMismatch: "exclamationmark.triangle"
        case .notice: "info.circle"
        }
    }

    public static func sourceWord(_ source: LogRecord.Source) -> String {
        switch source {
        case .policy: "Policy"
        case .owner: "Owner rule"
        case .judge: "Judge"
        case .fallback: "Fallback"
        case .listener: "Listener"
        case .programEnded: "Program ended"
        }
    }

    public static func programName(_ record: LogRecord) -> String {
        if let name = record.name, !name.isEmpty { return name }
        if let program = record.program, !program.isEmpty {
            return URL(filePath: program).lastPathComponent
        }
        return "Unknown program"
    }

    public static func destination(_ record: LogRecord) -> String {
        let host = record.host ?? record.ip ?? "—"
        guard let port = record.port else { return host }
        return "\(host):\(port)"
    }

    public static func ruleWord(_ record: LogRecord) -> String {
        if let ruleUUID = record.ruleUUID, !ruleUUID.isEmpty { return "Created by Coral" }
        if let saved = record.savedRuleUUID, !saved.isEmpty { return "Confirmed rule" }
        return "No evidence of a rule"
    }

    public static func timeWord(_ record: LogRecord) -> String {
        record.time.split(separator: " ").last.map(String.init) ?? record.time
    }

    public static func accessibilityLabel(_ record: LogRecord) -> String {
        [
            verdictWord(record.verdict), programName(record), destination(record),
            sourceWord(record.source), record.time, ruleWord(record),
        ].joined(separator: ", ")
    }
}
