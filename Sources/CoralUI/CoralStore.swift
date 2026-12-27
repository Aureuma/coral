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

    private let client: any OverviewReading
    private var generation = 0

    public init(client: any OverviewReading = LiveOverviewClient()) {
        self.client = client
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
}
