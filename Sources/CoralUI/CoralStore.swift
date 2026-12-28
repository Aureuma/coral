import CoralCore
import Foundation
import Observation

/// Window state: the section, the last Overview snapshot and switch work. Refreshes are
/// coalesced by generation, so a slow read never overwrites a newer one.
@MainActor
@Observable
public final class CoralStore {
    public var section: CoralSection = .overview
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

    private let client: any OverviewReading
    private let activityClient: any ActivityReading
    private let rulesClient: any RulesReading
    private var generation = 0
    private var activityGeneration = 0
    private var rulesGeneration = 0
    private var historyInFlight: Set<Int64> = []

    public init(
        client: any OverviewReading = LiveOverviewClient(),
        activityClient: any ActivityReading = LiveActivityClient(),
        rulesClient: any RulesReading = LiveRulesClient()
    ) {
        self.client = client
        self.activityClient = activityClient
        self.rulesClient = rulesClient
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

    /// Refreshes Overview, Activity and Rules together, for the window Refresh actions.
    public func refreshAll() async {
        await refresh()
        await refreshActivity()
        await refreshRules()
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
