import AppKit
import CoralCore
import CoralMac
import SwiftUI

/// Permissions & Health: the two macOS grants with their current states and the exact
/// steps to fix them, the background job, plain facts, and diagnostics on demand.
/// Buttons here only open the relevant System Settings pane; nothing in this screen
/// toggles a grant or prompts for one. Diagnostics run only after confirmation.
public struct HealthView: View {
    @Bindable var store: CoralStore
    @State private var showsRunConfirmation = false

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let snapshot = store.health {
                    content(HealthPresentation.make(report: snapshot.report, now: Date()))
                } else if store.loadError != nil {
                    ContentUnavailableView {
                        Label("Permissions & Health unavailable", systemImage: "checkmark.shield")
                    } description: {
                        Text(store.loadError ?? "")
                            .textSelection(.enabled)
                    } actions: {
                        Button("Retry") { Task { await store.refreshHealth() } }
                            .buttonStyle(.glass)
                    }
                } else {
                    ProgressView("Reading Coral’s files…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await store.refreshHealth() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            Task { await store.refreshHealth() }
        }
        .confirmationDialog(
            "Run diagnostics?",
            isPresented: $showsRunConfirmation
        ) {
            Button("Run Diagnostics") { store.runDoctor() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(diagnosticsExplanation)
        }
    }

    private var diagnosticsExplanation: String {
        "Diagnostics check LuLu passive mode, rules, policy, signature, versions, the background job, "
            + "permission, notifications and the judge. The judge check makes one live request to your "
            + "configured model, which your provider may charge for. Nothing is changed."
    }

    @ViewBuilder
    private func content(_ presentation: HealthPresentation) -> some View {
        permissionCard(presentation)
        notificationsCard(presentation)
        jobCard(presentation)
        factsCard(presentation)
        diagnosticsCard
    }

    // MARK: Cards

    private func permissionCard(_ presentation: HealthPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "LuLu access: \(presentation.permission.word)",
                systemImage: permissionSymbol(presentation.permission)
            )
            .font(.headline)
            .foregroundStyle(permissionTint(presentation.permission))
            .accessibilityAddTraits(.isHeader)
            Text(presentation.permissionDetail)
                .textSelection(.enabled)
            if presentation.permission != .granted {
                ForEach(Array(HealthPresentation.overrideSteps.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text(HealthPresentation.accessibilityNote)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("Open System Settings") {
                    openSettings(HealthPresentation.overrideSettingsURL)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open Privacy & Security in System Settings. This does not change any grant.")
                .accessibilityLabel("Open System Settings for LuLu access")
            }
            Text("Access rechecks when you return to Coral.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func notificationsCard(_ presentation: HealthPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Notifications: \(presentation.notificationsWord)",
                systemImage: notificationsSymbol(presentation.notifications)
            )
            .font(.headline)
            .foregroundStyle(notificationsTint(presentation.notifications))
            .accessibilityAddTraits(.isHeader)
            switch presentation.notifications {
            case .authorized:
                Text("Coral can send notifications.")
                    .textSelection(.enabled)
            case .denied:
                Text(HealthPresentation.notificationsDeniedSteps)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                openSettingsButton(
                    HealthPresentation.notificationsSettingsURL,
                    label: "Open System Settings for notifications")
            case .notDetermined:
                Text(HealthPresentation.notificationsEnableSteps)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                openSettingsButton(
                    HealthPresentation.notificationsSettingsURL,
                    label: "Open System Settings for notifications")
            case .unavailable:
                Text("Notifications are not available here.")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            @unknown default:
                Text("Notification state is unknown here.")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text("Missing notifications do not disable acting.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func jobCard(_ presentation: HealthPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Background job: \(presentation.jobWord)",
                systemImage: jobSymbol(presentation.jobStatus)
            )
            .font(.headline)
            .foregroundStyle(presentation.jobStatus == .enabled ? Color.green : Color.orange)
            .accessibilityAddTraits(.isHeader)
            if presentation.jobStatus == .requiresApproval {
                Text(HealthPresentation.loginItemsSteps)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                openSettingsButton(
                    HealthPresentation.loginItemsSettingsURL,
                    label: "Open Login Items in System Settings")
            } else if presentation.jobStatus == .notFound || presentation.jobStatus == .notRegistered {
                Text("Run coral install first.")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func factsCard(_ presentation: HealthPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            fact("Listener", presentation.listenerWord)
            fact("LuLu", presentation.luluWord)
            fact("Policy", presentation.policyWord)
            fact("Judge", presentation.judgeWord)
            fact("Notifications", presentation.notificationsWord)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Diagnostics")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if store.doctorRunning {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Running diagnostics…")
                    Spacer()
                    Button("Cancel") { store.cancelDoctor() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help("Cancel the diagnostics run")
                }
            }
            if let problem = store.doctorProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
            if let result = store.doctorResult {
                findings(result)
            } else if !store.doctorRunning {
                Text("Diagnostics haven't run.")
                    .foregroundStyle(.secondary)
                Text(diagnosticsExplanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text(diagnosticsExplanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !store.doctorRunning {
                Button(store.doctorResult == nil ? "Run Diagnostics" : "Run Again") {
                    showsRunConfirmation = true
                }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
                .disabled(store.doctorRunning)
                .help("Run diagnostics. The judge check makes one live request your provider may charge for.")
                .accessibilityLabel("Run Diagnostics")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    @ViewBuilder
    private func findings(_ result: DoctorResult) -> some View {
        let problems = result.problemCount
        let hints = result.checks.count { $0.hint && !$0.problem }
        Text(
            problems == 0
                ? "No problems found\(hints > 0 ? " · \(hints) worth knowing" : "")."
                : problems == 1
                    ? "1 problem found\(hints > 0 ? " · \(hints) worth knowing" : "")."
                    : "\(problems) problems found\(hints > 0 ? " · \(hints) worth knowing" : "")."
        )
        .font(.callout)
        .foregroundStyle(problems == 0 ? Color.green : Color.red)
        ForEach(Array(HealthPresentation.orderedChecks(result).enumerated()), id: \.offset) { index, check in
            if index > 0 { Divider() }
            checkRow(check)
        }
        ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in
            Label(warning, systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private func checkRow(_ check: DoctorCheck) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(
                systemName: check.problem
                    ? "exclamationmark.triangle" : (check.hint ? "info.circle" : "checkmark.circle")
            )
            .foregroundStyle(check.problem ? .red : (check.hint ? .secondary : .green))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.name)
                    .font(.callout.bold())
                Text(check.message)
                    .textSelection(.enabled)
                if let fix = check.fix {
                    Text("Fix: \(fix)")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else if check.hint {
                    Text("Worth knowing — not a pass.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            check.problem
                ? "Problem: \(check.name). \(check.message)"
                : (check.hint
                    ? "Note: \(check.name). \(check.message)" : "OK: \(check.name). \(check.message)"))
    }

    // MARK: Pieces

    private func openSettingsButton(_ url: URL, label: String) -> some View {
        Button("Open System Settings") { openSettings(url) }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Open the pane in System Settings. This does not change any grant.")
            .accessibilityLabel(label)
    }

    private func openSettings(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 140, alignment: .leading)
            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func permissionSymbol(_ state: PermissionState) -> String {
        switch state {
        case .granted: "checkmark.shield"
        case .missing: "exclamationmark.triangle"
        case .unknown: "questionmark.circle"
        }
    }

    private func permissionTint(_ state: PermissionState) -> Color {
        switch state {
        case .granted: .primary
        case .missing: .red
        case .unknown: .orange
        }
    }

    private func notificationsSymbol(_ status: NotificationStatus) -> String {
        switch status {
        case .authorized: "checkmark.circle"
        case .denied: "exclamationmark.triangle"
        case .notDetermined: "info.circle"
        case .unavailable: "minus.circle"
        @unknown default: "questionmark.circle"
        }
    }

    private func notificationsTint(_ status: NotificationStatus) -> Color {
        switch status {
        case .authorized: .primary
        case .denied: .orange
        case .notDetermined, .unavailable: .secondary
        @unknown default: .secondary
        }
    }

    private func jobSymbol(_ status: ListenerServiceStatus) -> String {
        switch status {
        case .enabled: "checkmark.circle"
        case .requiresApproval: "exclamationmark.triangle"
        case .notRegistered, .notFound: "minus.circle"
        case .unknown: "questionmark.circle"
        @unknown default: "questionmark.circle"
        }
    }
}
