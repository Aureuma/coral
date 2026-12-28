import CoralMac
import SwiftUI

/// Overview: the switch first, then why Coral cannot act, the plain facts, open alerts and
/// the last five listener decisions. All reads come from the store's typed snapshot.
public struct OverviewView: View {
    @Bindable var store: CoralStore
    @State private var showsTurnOnConfirmation = false

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let snapshot = store.snapshot {
                    content(snapshot)
                } else if store.isLoading {
                    ProgressView("Reading Coral’s files…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ContentUnavailableView {
                        Label("Overview unavailable", systemImage: "gauge.medium")
                    } description: {
                        Text(store.loadError ?? "No status has been read yet.")
                            .textSelection(.enabled)
                    } actions: {
                        Button("Retry") { Task { await store.refresh() } }
                            .buttonStyle(.glass)
                    }
                }
            }
            .padding(20)
        }
        .task {
            await store.refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
                await store.refresh()
            }
        }
        .confirmationDialog(
            "Turn on answering?",
            isPresented: $showsTurnOnConfirmation
        ) {
            Button("Turn On") { Task { await store.turnOn() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Coral will press Allow or Block on LuLu alerts by itself, following your policy. "
                    + "It still holds while you use an alert, and it never overwrites a control you changed.")
        }
    }

    @ViewBuilder
    private func content(_ snapshot: OverviewSnapshot) -> some View {
        let presentation = store.presentation
        switchCard(presentation)
        if let warning = store.switchWarning {
            banner(warning, symbol: "exclamationmark.triangle")
        }
        if let stopped = presentation.problems.first(where: { $0.text.hasPrefix("Stopped") }) {
            banner(stopped.text, symbol: "hand.raised")
        }
        if let missingAccess = presentation.missingAccessText {
            missingAccessBanner(missingAccess)
        }
        let otherProblems = presentation.problems.filter {
            !$0.text.hasPrefix("Stopped") && $0.text != presentation.missingAccessText
        }
        if !otherProblems.isEmpty {
            problemsCard(otherProblems)
        }
        factsCard(presentation)
        if !snapshot.report.openAlerts.isEmpty {
            openAlertsCard(snapshot)
        }
        recentCard(snapshot)
    }

    private func switchCard(_ presentation: OverviewPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(nsImage: BrandMark.nsImage)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .accessibilityLabel("Coral icon")
                Text("Answer LuLu alerts")
                    .font(.title2)
            }
            Toggle("Answer LuLu alerts", isOn: switchBinding(presentation))
                .toggleStyle(.switch)
                .disabled(
                    store.switchBusy
                        || (presentation.switchOn == false && !presentation.canTurnOn)
                )
                .accessibilityLabel("Answer LuLu alerts")
                .accessibilityValue(presentation.switchOn.map { $0 ? "On" : "Off" } ?? "Unknown")
            if let explanation = presentation.offExplanation {
                Text(explanation)
                    .foregroundStyle(.secondary)
            } else if presentation.switchOn == nil {
                Text("Switch state unknown. Coral is not guessing.")
                    .foregroundStyle(.secondary)
            }
            if presentation.switchOn == false, !presentation.canTurnOn {
                Text("Coral cannot turn on yet. The reasons are listed below.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func switchBinding(_ presentation: OverviewPresentation) -> Binding<Bool> {
        Binding(
            get: { presentation.switchIsOn },
            set: { newValue in
                if newValue {
                    showsTurnOnConfirmation = true
                } else {
                    Task { await store.turnOff() }
                }
            })
    }

    private func problemsCard(_ problems: [OverviewProblem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Why Coral cannot act")
                .font(.headline)
                .padding(.bottom, 8)
            ForEach(Array(problems.enumerated()), id: \.offset) { index, problem in
                if index > 0 { Divider() }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: problem.blocksTurningOn ? "exclamationmark.triangle" : "info.circle")
                    Text(problem.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    if let section = problem.section, section != .overview {
                        Button(section.title) { store.section = section }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .help("Open \(section.title)")
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func factsCard(_ presentation: OverviewPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(presentation.facts) { fact in
                HStack(alignment: .top, spacing: 12) {
                    Text(fact.label)
                        .foregroundStyle(.secondary)
                        .frame(width: 140, alignment: .leading)
                    Text(fact.value)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func openAlertsCard(_ snapshot: OverviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Open alerts").font(.headline)
            ForEach(Array(snapshot.report.openAlerts.enumerated()), id: \.offset) { _, alert in
                HStack(spacing: 8) {
                    Text(alert.program)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(alert.program)
                    Spacer()
                    Text(
                        "\(alert.host) · \(alert.reason) · open \(CoralStatus.ageText(seconds: alert.ageSeconds))"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .accessibilityLabel("\(alert.program), \(alert.host), \(alert.reason)")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func recentCard(_ snapshot: OverviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent alerts").font(.headline)
                Spacer()
                Button("View All") { store.section = .activity }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Open Activity")
            }
            if let recentProblem = snapshot.recentProblem {
                HStack(spacing: 8) {
                    Label(
                        "Recent alerts cannot be read: \(recentProblem)",
                        systemImage: "exclamationmark.triangle"
                    )
                    .textSelection(.enabled)
                    Button("Retry") { Task { await store.refresh() } }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            } else if snapshot.recent.records.isEmpty {
                Text("No alerts recorded yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(snapshot.recent.records.enumerated()), id: \.offset) { _, record in
                    HStack(spacing: 8) {
                        Label(
                            RecentAlertWording.verdictWord(record.verdict),
                            systemImage: RecentAlertWording.symbolName(record.verdict)
                        )
                        .foregroundStyle(verdictColor(record.verdict))
                        .frame(width: 150, alignment: .leading)
                        Text(RecentAlertWording.programName(record))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(RecentAlertWording.programName(record))
                        Spacer()
                        Text(RecentAlertWording.destination(record))
                            .font(.callout.monospaced())
                        Text(RecentAlertWording.timeWord(record))
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(RecentAlertWording.accessibilityLabel(record))
                }
            }
            if snapshot.recent.damagedLines > 0 {
                Text("\(snapshot.recent.damagedLines) damaged log lines skipped. Valid lines stay.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func missingAccessBanner(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("LuLu access is missing", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(text + " Coral cannot press anything until the listener reports access again.")
                .textSelection(.enabled)
            Button("Open Permissions & Health") { store.section = .health }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open Permissions & Health to grant LuLu access")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func banner(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .glassCard()
    }

    private func verdictColor(_ verdict: LogRecord.Verdict) -> Color {
        switch verdict {
        case .allow: .green
        case .block: .red
        case .left: .orange
        case .closed, .closedBeforeAnswered: .gray
        case .unconfirmed, .confirmationMismatch: .orange
        case .notice: .secondary
        }
    }
}

extension View {
    /// A Liquid Glass card over the window's native material.
    func glassCard() -> some View {
        glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12))
    }
}
