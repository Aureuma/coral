import CoralCore
import CoralMac
import Foundation

/// One read of everything Overview shows: the typed status behind `coral status --json` and
/// the newest listener decisions. A recent-alerts problem rides along so a damaged log does
/// not hide the status.
public struct OverviewSnapshot: Sendable {
    public var report: CoralStatusReport
    public var recent: RecentAlerts
    public var recentProblem: String?

    public init(report: CoralStatusReport, recent: RecentAlerts, recentProblem: String? = nil) {
        self.report = report
        self.recent = recent
        self.recentProblem = recentProblem
    }
}

/// The typed operations Overview calls. No screen parses terminal output.
public protocol OverviewReading: Sendable {
    func snapshot() async throws -> OverviewSnapshot
    /// Sets the one switch through `ListenCommand`. Returns any warning lines it produced.
    func setSwitch(_ on: Bool) async throws -> [String]
}

/// The real client: `CoralStatus.gather` and `ActivityReader` on the installation this
/// process belongs to, with the notification status asked of this app directly instead of
/// through a relayed second process. The switch goes through `ListenCommand.setOn`; turning
/// on passes `clearStop: false`, so the window never clears a stop.
public struct LiveOverviewClient: OverviewReading {
    public init() {}

    public func snapshot() async throws -> OverviewSnapshot {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            let layout = context.layout
            let sources = StatusSources(
                jobStatus: { ListenerService(layout: layout).status(timeout: 2) },
                lulu: SystemLuLuChecker(),
                rules: LuLuRulesFile(path: context.paths.luluRules.path),
                notificationStatus: { await SystemNotifier().status() },
                installedVersion: { InstalledApp(bundle: layout.app)?.version })
            let report = await CoralStatus.gather(
                paths: context.paths, home: context.home, now: Date(), sources: sources)
            var recent = RecentAlerts()
            var recentProblem: String?
            do {
                recent = try ActivityReader.recent(limit: 5, paths: context.paths)
            } catch {
                recentProblem = DisplayText.clean("\(error)")
            }
            return OverviewSnapshot(report: report, recent: recent, recentProblem: recentProblem)
        }.value
    }

    public func setSwitch(_ on: Bool) async throws -> [String] {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            guard FileManager.default.fileExists(atPath: context.paths.database.path) else {
                if on {
                    throw CommandError(
                        "no ledger at \(DisplayText.clean(context.paths.database.path)): "
                            + "run coral install first")
                }
                return []
            }
            let ledger = try Ledger(context.paths.database)
            let output = try ListenCommand.setOn(
                on, paths: context.paths, home: context.home, ledger: ledger,
                journal: JournalFile(paths: context.paths),
                sources: on ? ListenOnSources.live(layout: context.layout) : nil,
                clearStop: false)
            return output.lines.filter { $0.hasPrefix("warning:") }
        }.value
    }
}
