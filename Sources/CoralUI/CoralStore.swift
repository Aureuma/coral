import CoralCore
import CoralMac
import Foundation
import Observation

/// Where a Judge Test Question stands. Results belong to the choices they tested and
/// clear as soon as the draft edits.
public enum JudgeTestState: Equatable, Sendable {
    case idle
    case running
    case done(JudgeProbeResult)
    case failed(String)
}

/// Window state: the section, the last Overview snapshot and switch work. Refreshes are
/// coalesced by generation, so a slow read never overwrites a newer one.
@MainActor
@Observable
public final class CoralStore {
    /// User-defaults keys for the Settings window's own preference and the section it restores.
    public static let startOnLastSectionKey = "startOnLastSection"
    public static let lastSectionKey = "lastSection"

    public var section: CoralSection = .overview {
        didSet { sectionDefaults.set(section.rawValue, forKey: Self.lastSectionKey) }
    }
    public var snapshot: OverviewSnapshot?
    public private(set) var isLoading = false
    public var loadError: String?
    public private(set) var switchBusy = false
    /// A journal warning from the last switch write, shown until the next refresh settles it.
    public var switchWarning: String?
    /// Whether the Activity and Rules inspector is wanted, inline or as a sheet.
    public var inspectorShown = true
    /// The last Activity read, kept separate from the Overview snapshot.
    public var activity: ActivitySnapshot?
    public private(set) var activityLoading = false
    /// Per-entry history already read for inspectors, and why one could not be read.
    public private(set) var histories: [Int64: [LedgerHistory]] = [:]
    public private(set) var historyProblems: [Int64: String] = [:]
    /// The last Rules read, kept separate from the other snapshots.
    public var rules: RulesSnapshot?
    public private(set) var rulesLoading = false
    /// An Activity row another screen asked to show, consumed by Activity on appear.
    public var pendingActivityJump: ActivityJump?
    /// The last Judge read and its draft choices. The draft lives here so leaving and
    /// returning keeps it; only Apply writes it, Revert restores the saved choices.
    public var judge: JudgeSnapshot?
    public var judgeDraftModel = ""
    public var judgeDraftFallback: String?
    public private(set) var judgeCatalog: [CatalogModel] = []
    public private(set) var judgeCatalogLoading = false
    public var judgeCatalogProblem: String?
    public var judgeTest: JudgeTestState = .idle
    public var judgeApplyProblem: String?
    public private(set) var judgeApplyBusy = false
    /// The last Health read and diagnostics run. A failed re-run keeps the findings
    /// already shown and records why beside them.
    public var health: HealthSnapshot?
    public var doctorResult: DoctorResult?
    public private(set) var doctorRunning = false
    public var doctorProblem: String?
    /// The last Updates & Help version read.
    public var help: HelpSnapshot?
    /// Whether the policy editor sheet is showing, and its draft state. The draft lives
    /// here so Check/Apply and the menu, Judge and Rules entry points share one editor.
    public var showPolicyEditor = false
    public var policyDraft: String?
    public private(set) var policyLoadedText: String?
    public private(set) var policyLoadedPolicy: Policy?
    public private(set) var policyEditorPath = ""
    public private(set) var policyEditorMissing = false
    public var policyCheckLines: [String]?
    public var policyCheckError: String?
    public var policyCheckedPolicy: Policy?
    public var policyEditorProblem: String?

    private let client: any OverviewReading
    private let activityClient: any ActivityReading
    private let rulesClient: any RulesReading
    private let judgeClient: any JudgeReading
    private let healthClient: any HealthReading
    private let helpClient: any HelpReading
    private let policyEditorClient: any PolicyEditorReading
    private let sectionDefaults: UserDefaults
    private var generation = 0
    private var activityGeneration = 0
    private var rulesGeneration = 0
    private var judgeGeneration = 0
    private var healthGeneration = 0
    private var helpGeneration = 0
    private var judgeDraftLoaded = false
    private var judgeTestTask: Task<Void, Never>?
    private var policyCheckedText: String?
    private var doctorTask: Task<Void, Never>?
    private var doctorGeneration = 0
    private var historyInFlight: Set<Int64> = []

    public init(
        client: any OverviewReading = LiveOverviewClient(),
        activityClient: any ActivityReading = LiveActivityClient(),
        rulesClient: any RulesReading = LiveRulesClient(),
        judgeClient: any JudgeReading = LiveJudgeClient(),
        healthClient: any HealthReading = LiveHealthClient(),
        helpClient: any HelpReading = LiveHelpClient(),
        policyEditorClient: any PolicyEditorReading = LivePolicyEditorClient(),
        sectionDefaults: UserDefaults = .standard
    ) {
        self.client = client
        self.activityClient = activityClient
        self.rulesClient = rulesClient
        self.judgeClient = judgeClient
        self.healthClient = healthClient
        self.helpClient = helpClient
        self.policyEditorClient = policyEditorClient
        self.sectionDefaults = sectionDefaults
        if sectionDefaults.bool(forKey: Self.startOnLastSectionKey),
            let raw = sectionDefaults.string(forKey: Self.lastSectionKey),
            let restored = CoralSection(rawValue: raw)
        {
            section = restored
        }
    }

    /// Whether the draft differs from what is on disk (or the starter when missing).
    public var policyEditorDirty: Bool {
        guard let draft = policyDraft else { return false }
        return draft != (policyLoadedText ?? StarterPolicy.text)
    }

    /// Whether the current draft passed Check unchanged and may be applied.
    public var policyEditorCanApply: Bool {
        policyCheckedText != nil && policyCheckedText == policyDraft
            && (policyEditorDirty || policyEditorMissing)
    }

    /// Whether the draft choices differ from the saved ones.
    public var judgeDirty: Bool {
        guard judgeDraftLoaded, let saved = judge?.policy?.judge else { return false }
        return judgeDraftModel != saved.model || judgeDraftFallback != saved.fallbackModel
    }

    public var presentation: OverviewPresentation {
        guard let snapshot else { return OverviewPresentation() }
        return OverviewPresentation.make(report: snapshot.report, now: Date())
    }

    public func refresh() async {
        generation += 1
        let mine = generation
        isLoading = true
        defer {
            if mine == generation { isLoading = false }
        }
        do {
            let fresh = try await client.snapshot()
            guard mine == generation else { return }
            snapshot = fresh
            loadError = nil
            switchWarning = nil
        } catch {
            guard mine == generation else { return }
            loadError = "\(error)"
        }
    }

    /// Turns answering off at once through the typed operation. Never prompts.
    public func turnOff() async {
        guard !switchBusy else { return }
        switchBusy = true
        defer { switchBusy = false }
        do {
            let warnings = try await client.setSwitch(false)
            switchWarning = warnings.first
        } catch {
            loadError = "\(error)"
            return
        }
        await refresh()
    }

    /// Rechecks the status at submission, then turns answering on through the typed
    /// operation with `clearStop: false` inside the client. Returns false when the recheck
    /// blocks the turn-on; the refreshed snapshot explains why in the window.
    @discardableResult
    public func turnOn() async -> Bool {
        guard !switchBusy else { return false }
        switchBusy = true
        defer { switchBusy = false }
        do {
            let fresh = try await client.snapshot()
            guard fresh.report.switchOn == false,
                OverviewPresentation.make(report: fresh.report, now: Date()).canTurnOn
            else {
                generation += 1
                snapshot = fresh
                loadError = nil
                return false
            }
            let warnings = try await client.setSwitch(true)
            switchWarning = warnings.first
        } catch {
            loadError = "\(error)"
            return false
        }
        await refresh()
        return true
    }

    /// Reads both timelines for Activity, coalesced by generation like the Overview
    /// refresh. Cached histories belong to the old read, so they reload on demand.
    public func refreshActivity() async {
        activityGeneration += 1
        let mine = activityGeneration
        activityLoading = true
        defer {
            if mine == activityGeneration { activityLoading = false }
        }
        do {
            let fresh = try await activityClient.snapshot()
            guard mine == activityGeneration else { return }
            activity = fresh
            histories = [:]
            historyProblems = [:]
        } catch {
            guard mine == activityGeneration else { return }
            loadError = "\(error)"
        }
    }

    /// Refreshes every section together, for the window Refresh actions.
    public func refreshAll() async {
        await refresh()
        await refreshActivity()
        await refreshRules()
        await refreshJudge()
        await refreshHealth()
        await refreshHelp()
    }

    /// Reads the three versions Updates & Help shows, coalesced by generation.
    public func refreshHelp() async {
        helpGeneration += 1
        let mine = helpGeneration
        do {
            let fresh = try await helpClient.snapshot()
            guard mine == helpGeneration else { return }
            help = fresh
        } catch {
            guard mine == helpGeneration else { return }
            loadError = "\(error)"
        }
    }

    /// Reads the status report Permissions & Health shows, coalesced by generation.
    public func refreshHealth() async {
        healthGeneration += 1
        let mine = healthGeneration
        do {
            let fresh = try await healthClient.snapshot()
            guard mine == healthGeneration else { return }
            health = fresh
        } catch {
            guard mine == healthGeneration else { return }
            loadError = "\(error)"
        }
    }

    /// Runs diagnostics once, on demand only. A failure keeps any findings already
    /// shown and records why beside them.
    public func runDoctor() {
        guard !doctorRunning else { return }
        doctorGeneration += 1
        let mine = doctorGeneration
        doctorRunning = true
        doctorProblem = nil
        doctorTask = Task { [healthClient] in
            defer {
                if mine == doctorGeneration { doctorRunning = false }
            }
            do {
                let result = try await healthClient.runDoctor()
                guard !Task.isCancelled else { return }
                doctorResult = result
            } catch is CancellationError {
                // Cancelled: findings already shown stay shown.
            } catch {
                doctorProblem = "\(error)"
            }
        }
    }

    /// Cancels a running diagnostics pass.
    public func cancelDoctor() {
        doctorTask?.cancel()
        doctorTask = nil
        doctorRunning = false
    }

    /// Reads the judge facts, seeding the draft from the saved choices on first load.
    /// Later refreshes never overwrite an edited draft.
    public func refreshJudge() async {
        judgeGeneration += 1
        let mine = judgeGeneration
        do {
            let fresh = try await judgeClient.snapshot()
            guard mine == judgeGeneration else { return }
            judge = fresh
            if !judgeDraftLoaded, let saved = fresh.policy?.judge {
                judgeDraftModel = saved.model
                judgeDraftFallback = saved.fallbackModel
                judgeDraftLoaded = true
            }
        } catch {
            guard mine == judgeGeneration else { return }
            loadError = "\(error)"
        }
    }

    /// Loads the configured judge program's model catalog. Selections stay as they are
    /// whatever happens; a failure is kept for the screen to explain.
    public func loadJudgeCatalog() async {
        guard let omp = judge?.policy?.judge.omp, !judgeCatalogLoading else { return }
        judgeCatalogLoading = true
        defer { judgeCatalogLoading = false }
        do {
            judgeCatalog = try await judgeClient.catalog(omp: omp)
            judgeCatalogProblem = nil
        } catch {
            judgeCatalogProblem = "\(error)"
        }
    }

    /// Edits the draft choices. Any test result belongs to the old choices, so it clears.
    public func setJudgeDraft(model: String, fallback: String?) {
        judgeDraftModel = model
        judgeDraftFallback = fallback
        judgeTest = .idle
        judgeApplyProblem = nil
    }

    /// Restores the saved choices into the draft and clears any test result.
    public func revertJudgeDraft() {
        guard let saved = judge?.policy?.judge else { return }
        judgeDraftModel = saved.model
        judgeDraftFallback = saved.fallbackModel
        judgeTest = .idle
        judgeApplyProblem = nil
    }

    /// Runs one Test Question with the draft choices through the probe. Cancellable;
    /// cancelling returns to idle without a result.
    public func runJudgeTest() {
        guard judgeTest != .running, let saved = judge?.policy?.judge else { return }
        var settings = saved
        settings.model = judgeDraftModel
        settings.fallbackModel = judgeDraftFallback
        judgeTest = .running
        judgeTestTask = Task { [judgeClient] in
            do {
                let result = try await judgeClient.probe(settings: settings)
                guard !Task.isCancelled else { return }
                judgeTest = .done(result)
            } catch is CancellationError {
                judgeTest = .idle
            } catch {
                judgeTest = .failed("\(error)")
            }
        }
    }

    /// Cancels a running Test Question.
    public func cancelJudgeTest() {
        judgeTestTask?.cancel()
        judgeTestTask = nil
        if judgeTest == .running { judgeTest = .idle }
    }

    /// Writes the draft choices through the validated policy replacement, then reloads
    /// the saved ones. On failure the draft stays for the owner to adjust or revert.
    public func applyJudge() async {
        guard judgeDirty, !judgeApplyBusy else { return }
        judgeApplyBusy = true
        defer { judgeApplyBusy = false }
        do {
            try await judgeClient.apply(model: judgeDraftModel, fallback: judgeDraftFallback)
            judgeDraftLoaded = false
            judgeApplyProblem = nil
            await refreshJudge()
        } catch {
            judgeApplyProblem = "\(error)"
        }
    }

    /// Loads the policy file into the editor draft. A missing file loads the starter
    /// template as the draft; an unparseable file loads its text with the problem shown.
    public func loadPolicyEditor(force: Bool = false) async {
        guard force || policyDraft == nil else { return }
        do {
            let snapshot = try await policyEditorClient.load()
            policyDraft = snapshot.text
            policyLoadedText = snapshot.loadedText
            policyLoadedPolicy = snapshot.policy
            policyEditorPath = snapshot.path
            policyEditorMissing = snapshot.loadedText == nil
            policyCheckError = snapshot.problem
            policyCheckLines = nil
            policyCheckedPolicy = nil
            policyCheckedText = nil
            policyEditorProblem = nil
        } catch {
            policyEditorProblem = "\(error)"
        }
    }

    /// Edits the draft. Any earlier check belonged to the old text, so it clears.
    public func setPolicyDraft(_ text: String) {
        policyDraft = text
        if text != policyCheckedText {
            policyCheckLines = nil
            policyCheckError = nil
            policyCheckedPolicy = nil
            policyCheckedText = nil
        }
    }

    /// Checks the current draft with the same parser `coral policy check` uses.
    public func checkPolicyEditor() async {
        guard let draft = policyDraft else { return }
        do {
            let result = try await policyEditorClient.check(text: draft)
            policyCheckLines = result.lines
            policyCheckedPolicy = result.policy
            policyCheckError = nil
            policyCheckedText = draft
        } catch {
            policyCheckLines = nil
            policyCheckedPolicy = nil
            policyCheckedText = nil
            policyCheckError = "\(error)"
        }
    }

    /// Saves the checked draft through the validated replacement and reloads it.
    /// On failure the draft stays exactly as edited.
    public func applyPolicyEditor() async {
        guard policyEditorCanApply, let draft = policyDraft else { return }
        do {
            try await policyEditorClient.apply(text: draft, expected: policyLoadedText)
            policyEditorProblem = nil
            await loadPolicyEditor(force: true)
            judgeDraftLoaded = false
            await refreshJudge()
            await refreshRules()
        } catch {
            policyEditorProblem = "\(error)"
        }
    }

    /// Restores the on-disk text (or starter) into the draft, discarding edits.
    public func discardPolicyDraft() {
        policyDraft = policyLoadedText ?? StarterPolicy.text
        policyCheckLines = nil
        policyCheckError = nil
        policyCheckedPolicy = nil
        policyCheckedText = nil
        policyEditorProblem = nil
    }

    /// Reads everything Rules shows, coalesced by generation like the other refreshes.
    public func refreshRules() async {
        rulesGeneration += 1
        let mine = rulesGeneration
        rulesLoading = true
        defer {
            if mine == rulesGeneration { rulesLoading = false }
        }
        do {
            let fresh = try await rulesClient.snapshot()
            guard mine == rulesGeneration else { return }
            rules = fresh
        } catch {
            guard mine == rulesGeneration else { return }
            loadError = "\(error)"
        }
    }

    /// Reads one entry's history for its inspector, once until forced. A failure is
    /// kept per entry so the inspector can offer a retry without losing the entry.
    public func loadHistory(_ entryID: Int64, force: Bool = false) async {
        if !force, histories[entryID] != nil || historyInFlight.contains(entryID) { return }
        historyInFlight.insert(entryID)
        defer { historyInFlight.remove(entryID) }
        do {
            histories[entryID] = try await activityClient.history(entryID)
            historyProblems[entryID] = nil
        } catch {
            historyProblems[entryID] = "\(error)"
        }
    }
}
