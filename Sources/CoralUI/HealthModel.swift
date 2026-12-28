import CoralCore
import CoralMac
import Foundation

/// What the fresh listener report last confirmed about LuLu Access. Anything else —
/// stale, missing or damaged reports included — is unknown, never granted.
public enum PermissionState: String, Equatable, Sendable {
    case granted, missing, unknown

    public var word: String {
        switch self {
        case .granted: "Granted"
        case .missing: "Missing"
        case .unknown: "Unknown"
        }
    }
}

/// Everything Permissions & Health derives from one status report, in plain words.
/// The step texts mirror `coral permission` exactly, including the macOS 27.3 rules:
/// Coral is turned on Generally (never limited to LuLu only), and the Accessibility
/// pane has no Add button and is not where Coral is turned on.
public struct HealthPresentation: Equatable, Sendable {
    public var permission: PermissionState
    public var permissionDetail: String
    public var notifications: NotificationStatus
    public var notificationsWord: String
    public var jobStatus: ListenerServiceStatus
    public var jobWord: String
    public var listenerWord: String
    public var luluWord: String
    public var policyWord: String
    public var judgeWord: String

    public init() {
        permission = .unknown
        permissionDetail = ""
        notifications = .unavailable
        notificationsWord = ""
        jobStatus = .unknown
        jobWord = ""
        listenerWord = ""
        luluWord = ""
        policyWord = ""
        judgeWord = ""
    }

    public static let overrideSteps = [
        "In System Settings > Privacy & Security > System & App Protection Override:",
        "1. Add Coral with + and choose the installed Coral app if it is not listed, then turn Coral on Generally. Do not limit Coral to LuLu only: on macOS 27.3 that breaks deep alert reading.",
        "2. Choose At Any Time, then Done.",
    ]

    public static let accessibilityNote =
        "The Accessibility pane on macOS 27.3 has no Add button and lists only designated apps; "
        + "Coral is not added there. It is turned on under System & App Protection Override above."

    public static let notificationsDeniedSteps =
        "In System Settings > Notifications > Coral, turn on Allow Notifications."

    public static let notificationsEnableSteps =
        "Enable notifications for Coral, then choose Allow when Coral asks."

    public static let loginItemsSteps =
        "In System Settings > General > Login Items, allow Coral's background item."

    /// Opens the Override pane only; it never toggles a grant.
    public static let overrideSettingsURL = PermissionCommand.settings
    public static let notificationsSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.NotificationsSettings")!
    public static let loginItemsSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.LoginItems")!

    public static func make(report: CoralStatusReport, now: Date) -> HealthPresentation {
        var presentation = HealthPresentation()
        let fresh = report.reportTime != nil && !report.listenerStale
        switch report.permissionWord {
        case "granted":
            presentation.permission = .granted
            presentation.permissionDetail = "Confirmed by a fresh listener report."
        case "missing":
            presentation.permission = .missing
            if let lost = report.permissionLostSince {
                presentation.permissionDetail =
                    "Missing since \(DisplayText.time(lost)). Coral cannot press anything until access is back."
            } else {
                presentation.permissionDetail =
                    "Coral cannot press anything until access is granted again."
            }
        default:
            presentation.permission = .unknown
            if report.reportTime == nil {
                presentation.permissionDetail = "No listener report yet, so access is unknown."
            } else if report.listenerStale {
                presentation.permissionDetail =
                    "Last report \(DisplayText.time(report.reportTime ?? now)) is stale, so access is unknown."
            } else {
                presentation.permissionDetail = "The listener has not reported access yet."
            }
        }
        presentation.notifications = report.notifications
        presentation.notificationsWord = NotificationWord.make(report.notifications)
        presentation.jobStatus = report.jobStatus
        presentation.jobWord = jobWord(report.jobStatus)
        presentation.listenerWord = listenerWord(report)
        presentation.luluWord = luluWord(report)
        presentation.policyWord = policyWord(report)
        presentation.judgeWord = judgeWord(report, fresh: fresh)
        return presentation
    }

    /// Problems first, otherwise the order doctor reported them in.
    public static func orderedChecks(_ result: DoctorResult) -> [DoctorCheck] {
        result.checks.filter(\.problem) + result.checks.filter { !$0.problem }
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

    private static func listenerWord(_ report: CoralStatusReport) -> String {
        guard let reportTime = report.reportTime else { return "No report yet" }
        let time = DisplayText.time(reportTime)
        let age = CoralStatus.ageText(seconds: report.reportAgeSeconds ?? 0)
        if report.listenerStale { return "Last report \(time) (\(age) ago), stale" }
        if report.listenerRunning { return "Running, last report \(time) (\(age) ago)" }
        return "Not running, last report \(time)"
    }

    private static func luluWord(_ report: CoralStatusReport) -> String {
        if !report.luluInstalled { return "Not installed" }
        var text = report.luluRunningPID == nil ? "Not running" : "Running"
        switch report.luluPassive {
        case .on: text += ", passive mode on"
        case .off: text += ", passive mode off"
        case .unknown: text += ", passive mode unknown"
        }
        return text
    }

    private static func policyWord(_ report: CoralStatusReport) -> String {
        guard report.policyLoads else { return "Does not load" }
        switch report.onUndecided {
        case .allowAll: return "Loads, on_undecided allow_all"
        case .leave: return "Loads, on_undecided leave"
        case nil: return "Loads"
        }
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
}
