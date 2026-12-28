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

/// One read of everything Activity shows. Each source carries its own problem, so a
/// damaged log or ledger never hides the other timeline. `coralRuleIDs` and
/// `currentRules` stay nil when their source could not be read; rule evidence that
/// needs them then reads as unknown instead of guessed.
public struct ActivitySnapshot: Sendable {
    public var recent = RecentAlerts()
    public var recentProblem: String?
    public var saved: [LedgerEntry] = []
    public var savedProblem: String?
    /// True when there is no ledger file at all, as opposed to an empty or damaged one.
    public var savedMissing = false
    public var coralRuleIDs: Set<String>?
    public var currentRules: [String: LuLuRule]?
    public var currentRulesProblem: String?

    public init() {}
}

/// The typed operations Activity calls, through the same readers the commands use.
public protocol ActivityReading: Sendable {
    func snapshot() async throws -> ActivitySnapshot
    func history(_ entryID: Int64) async throws -> [LedgerHistory]
}

/// The real Activity client: every listener event through `ActivityReader`, saved
/// decisions and their history read-only through `LedgerReader`, and the current LuLu
/// rule ids for evidence. Nothing here writes, creates or presses.
public struct LiveActivityClient: ActivityReading {
    public init() {}

    public func snapshot() async throws -> ActivitySnapshot {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            let paths = context.paths
            var snapshot = ActivitySnapshot()
            do {
                snapshot.recent = try ActivityReader.all(paths: paths)
            } catch {
                snapshot.recentProblem = DisplayText.clean("\(error)")
            }
            let exists = FileManager.default.fileExists(
                atPath: paths.database.path(percentEncoded: false))
            snapshot.savedMissing = !exists
            if exists {
                do {
                    snapshot.saved = try LedgerReader.entries(at: paths.database)
                } catch {
                    snapshot.savedProblem = DisplayText.clean("\(error)")
                }
                do {
                    snapshot.coralRuleIDs = try LedgerReader.coralRuleIDs(at: paths.database)
                } catch {
                    snapshot.coralRuleIDs = nil
                }
            }
            do {
                let rules = try LuLuRulesFile(path: paths.luluRules.path).rules()
                var byID: [String: LuLuRule] = [:]
                for rule in rules where byID[rule.uuid] == nil { byID[rule.uuid] = rule }
                snapshot.currentRules = byID
            } catch {
                snapshot.currentRules = nil
                snapshot.currentRulesProblem = DisplayText.clean("\(error)")
            }
            return snapshot
        }.value
    }

    public func history(_ entryID: Int64) async throws -> [LedgerHistory] {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            return try LedgerReader.history(entryID: entryID, at: context.paths.database)
        }.value
    }
}

/// One read of everything Rules shows, each source with its own problem so one unreadable
/// source never reads as an empty success. Attribution stays nil when its data could not
/// be read, which the model reports as Unknown. Everything here only reads.
public struct RulesSnapshot: Sendable {
    public var policy: Policy?
    public var policyProblem: String?
    public var policyHome = ""
    public var ownerChoices: [OwnerChoice] = []
    public var ownerProblem: String?
    /// True when there is no ledger file at all, as opposed to an empty or damaged one.
    public var ownerMissing = false
    public var luluRules: [LuLuRule]?
    public var luluProblem: String?
    public var coralRuleIDs: Set<String>?
    /// The connections LuLu's own rules record as the owner's choices; nil with the
    /// attribution data above.
    public var ownerConnections: Set<OwnerConnection>?
    /// Recorded-event links by exact rule UUID, for the LuLu inspector.
    public var activityJumps: [String: ActivityJump] = [:]

    public init() {}
}

/// The typed operations Rules calls, through the same readers the commands use.
public protocol RulesReading: Sendable {
    func snapshot() async throws -> RulesSnapshot
}

/// The real Rules client: the policy file through the same loader `coral policy` uses,
/// owner choices and Coral's rule ids read-only from the ledger, LuLu's rules read-only
/// from its archive, and recorded-event links from the same activity readers. Nothing
/// here writes a policy file, a ledger or a LuLu rule.
public struct LiveRulesClient: RulesReading {
    public init() {}

    public func snapshot() async throws -> RulesSnapshot {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            let paths = context.paths
            var snapshot = RulesSnapshot()
            snapshot.policyHome = context.home
            do {
                snapshot.policy = try CommandSupport.loadPolicy(at: paths.policy, home: context.home)
            } catch {
                snapshot.policyProblem = DisplayText.clean("\(error)")
            }
            let exists = FileManager.default.fileExists(
                atPath: paths.database.path(percentEncoded: false))
            snapshot.ownerMissing = !exists
            var savedEntries: [LedgerEntry] = []
            if exists {
                do {
                    snapshot.ownerChoices = try LedgerReader.ownerChoices(at: paths.database)
                } catch {
                    snapshot.ownerProblem = DisplayText.clean("\(error)")
                }
                do {
                    snapshot.coralRuleIDs = try LedgerReader.coralRuleIDs(at: paths.database)
                } catch {
                    snapshot.coralRuleIDs = nil
                }
                do {
                    savedEntries = try LedgerReader.entries(at: paths.database)
                } catch {
                    savedEntries = []
                }
            }
            do {
                let rules = try LuLuRulesFile(path: paths.luluRules.path).rules()
                snapshot.luluRules = rules
                if let coralRuleIDs = snapshot.coralRuleIDs {
                    snapshot.ownerConnections = Set(
                        RulesArchive.ownerChoices(rules, savedByCoral: coralRuleIDs)
                            .map(OwnerConnection.init))
                }
            } catch {
                snapshot.luluProblem = DisplayText.clean("\(error)")
            }
            var recent: [LogRecord] = []
            do {
                recent = try ActivityReader.all(paths: paths).records
            } catch {
                recent = []
            }
            snapshot.activityJumps = RulesModel.activityJumps(recent: recent, saved: savedEntries)
            return snapshot
        }.value
    }
}

/// One read of the Judge screen's facts: the loaded policy (or why it does not load) and
/// whether the listener last reported a judge outage.
public struct JudgeSnapshot: Sendable {
    public var policy: Policy?
    public var policyProblem: String?
    /// When the fresh listener report says the judge became unreachable.
    public var judgeDownSince: Date?
    public var judgeError: String?

    public init() {}
}

/// The typed operations Judge calls. Applying a draft goes through `JudgePolicyEdit` and
/// `PolicyCommand.use`, the same validated replacement `coral policy use` performs.
public protocol JudgeReading: Sendable {
    func snapshot() async throws -> JudgeSnapshot
    func catalog(omp: String) async throws -> [CatalogModel]
    func probe(settings: JudgeSettings) async throws -> JudgeProbeResult
    func apply(model: String, fallback: String?) async throws
}

/// The real Judge client. Nothing here presses, decides or writes anywhere but the one
/// validated policy replacement on Apply.
public struct LiveJudgeClient: JudgeReading {
    public init() {}

    public func snapshot() async throws -> JudgeSnapshot {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            var snapshot = JudgeSnapshot()
            do {
                snapshot.policy = try CommandSupport.loadPolicy(
                    at: context.paths.policy, home: context.home)
            } catch {
                snapshot.policyProblem = DisplayText.clean("\(error)")
            }
            if let status = try? ListenStatus.load(from: context.paths.status),
                !status.isStale(at: Date()), let down = status.judgeDownSince
            {
                snapshot.judgeDownSince = Date(timeIntervalSince1970: TimeInterval(down))
                snapshot.judgeError = status.judgeError.map { DisplayText.clean($0) }
            }
            return snapshot
        }.value
    }

    public func catalog(omp: String) async throws -> [CatalogModel] {
        try await ModelCatalog.load(omp: omp)
    }

    public func probe(settings: JudgeSettings) async throws -> JudgeProbeResult {
        try await JudgeProbe.test(settings: settings)
    }

    public func apply(model: String, fallback: String?) async throws {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            let paths = context.paths
            guard let current = try PrivateFile.readPolicy(paths.policy) else {
                throw CommandSupport.missingPolicy(at: paths.policy)
            }
            let patched: Data
            do {
                patched = try JudgePolicyEdit.patch(
                    data: current, home: context.home, model: model, fallback: fallback)
            } catch let error as PolicyError {
                throw CommandError(DisplayText.clean(error.description))
            }
            let draft = paths.policy.deletingLastPathComponent()
                .appending(path: ".judge-draft-\(UUID().uuidString).tmp")
            defer { try? PrivateFile.remove(draft) }
            try PrivateFile.write(patched, to: draft)
            _ = try PolicyCommand.use(paths, file: draft, home: context.home)
        }.value
    }
}

/// The three versions Updates & Help shows, read without installing or checking
/// anything online: the running version from the one version source, the installed
/// bundle's version, and the Homebrew copy's version from its keg path.
public struct HelpSnapshot: Sendable {
    public var running: String
    public var installed: String?
    public var homebrew: String?

    public init(running: String, installed: String?, homebrew: String?) {
        self.running = running
        self.installed = installed
        self.homebrew = homebrew
    }
}

/// The typed operation Updates & Help calls. There is no update check to poll and no
/// install action: the screen only reads versions already on this Mac.
public protocol HelpReading: Sendable {
    func snapshot() async throws -> HelpSnapshot
}

/// The real Help client: filesystem reads only, through the same bundle and Homebrew
/// copy readers `coral install` uses.
public struct LiveHelpClient: HelpReading {
    public init() {}

    public func snapshot() async throws -> HelpSnapshot {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            return HelpSnapshot(
                running: CoralVersion.current,
                installed: InstalledApp(bundle: context.layout.app)?.version,
                homebrew: HomebrewCopy.find()?.version)
        }.value
    }
}

/// One read of everything Permissions & Health shows: the typed status report behind
/// `coral status --json`, read the same way Overview reads it.
public struct HealthSnapshot: Sendable {
    public var report: CoralStatusReport

    public init(report: CoralStatusReport) {
        self.report = report
    }
}

/// The typed operations Permissions & Health calls. Diagnostics run through
/// `CoralDoctor.run` exactly as `coral doctor` does (its judge check is the one live
/// request, explained and confirmed in the screen first).
public protocol HealthReading: Sendable {
    func snapshot() async throws -> HealthSnapshot
    func runDoctor() async throws -> DoctorResult
}

/// The real Health client. Snapshot reuses the Overview client's typed gather;
/// diagnostics run the doctor with live sources for this installation.
public struct LiveHealthClient: HealthReading {
    public init() {}

    public func snapshot() async throws -> HealthSnapshot {
        HealthSnapshot(report: try await LiveOverviewClient().snapshot().report)
    }

    public func runDoctor() async throws -> DoctorResult {
        try await Task.detached(priority: .utility) {
            let context = try CommandContext.build(dataDirectory: nil)
            return await CoralDoctor.run(
                paths: context.paths, home: context.home, layout: context.layout,
                now: Date(), sources: .live(layout: context.layout))
        }.value
    }
}
