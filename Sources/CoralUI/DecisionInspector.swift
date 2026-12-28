import CoralCore
import CoralMac
import SwiftUI

/// The trailing detail for one Activity row: the verdict and its source, who and where,
/// why, when, the judge scores when recorded, and what rule evidence actually shows.
/// A missing value reads "Not recorded."; nothing here infers a press or a rule change.
public struct DecisionInspector: View {
    private var record: LogRecord?
    private var entry: LedgerEntry?
    private var history: [LedgerHistory]?
    private var historyProblem: String?
    private var coralRuleIDs: Set<String>?
    private var currentRules: [String: LuLuRule]?
    private var onRetryHistory: () -> Void = {}
    private var onShowSavedDecision: (() -> Void)?
    private var onShowRecentAlert: (() -> Void)?

    public init(record: LogRecord, onShowSavedDecision: (() -> Void)? = nil) {
        self.record = record
        self.onShowSavedDecision = onShowSavedDecision
    }

    public init(
        entry: LedgerEntry, history: [LedgerHistory]?, historyProblem: String?,
        coralRuleIDs: Set<String>?, currentRules: [String: LuLuRule]?,
        onRetryHistory: @escaping () -> Void = {}, onShowRecentAlert: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.history = history
        self.historyProblem = historyProblem
        self.coralRuleIDs = coralRuleIDs
        self.currentRules = currentRules
        self.onRetryHistory = onRetryHistory
        self.onShowRecentAlert = onShowRecentAlert
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let record { recent(record) }
                if let entry { saved(entry) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Recent alert

    @ViewBuilder
    private func recent(_ record: LogRecord) -> some View {
        header(
            program: RecentAlertWording.programName(record),
            path: DisplayText.clean(record.program ?? ""),
            verdictWord: RecentAlertWording.verdictWord(record.verdict),
            symbol: RecentAlertWording.symbolName(record.verdict),
            tint: tint(RecentAlertWording.verdictWord(record.verdict)),
            source: RecentAlertWording.sourceWord(record.source))
        fact("Path", text(record.program), mono: true)
        fact("Destination", RecentAlertWording.destination(record), mono: true)
        if let ip = record.ip, !ip.isEmpty, ip != record.host {
            fact("Address", ip, mono: true)
        }
        fact("Signer", "Not recorded.")
        fact("Source", RecentAlertWording.sourceWord(record.source))
        fact("Recorded", record.time, mono: true)
        fact("Process", record.pid.map { "#\($0)" } ?? "Not recorded.", mono: record.pid != nil)
        fact("Duration", text(record.duration))
        fact("Expires", text(record.expires))
        reason(record.reason)
        timings(record.timings)
        scores(record.scores, source: ActivitySource(record.source))
        ruleEvidence(evidence: ActivityModel.evidence(record)) {
            if let uuid = record.ruleUUID, !uuid.isEmpty {
                fact("Rule UUID", uuid, mono: true)
            }
            if let saved = record.savedRuleUUID, !saved.isEmpty {
                fact("Saved rule UUID", saved, mono: true)
            }
        }
        if let onShowSavedDecision {
            Button("Show saved decision") { onShowSavedDecision() }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open the saved decision this alert was recorded under")
        }
    }

    // MARK: Saved decision

    @ViewBuilder
    private func saved(_ entry: LedgerEntry) -> some View {
        let verdict = savedVerdict(entry.decision.verdict)
        let evidence = ActivityModel.evidence(
            entry, coralRuleIDs: coralRuleIDs, currentRules: currentRules)
        header(
            program: savedProgramName(entry.rule),
            path: entry.rule.path,
            verdictWord: verdict.word,
            symbol: verdict.symbol,
            tint: verdict.tint,
            source: ActivitySource(entry.decision.source).word)
        fact("Path", entry.rule.path, mono: true)
        fact("Destination", "\(entry.rule.host):\(entry.rule.port)", mono: true)
        if let endpoint = entry.rule.endpointHost, !endpoint.isEmpty, endpoint != entry.rule.host {
            fact("Endpoint host", endpoint, mono: true)
        }
        fact("Signer", DisplayText.signer(entry.rule.signer))
        fact("Source", ActivitySource(entry.decision.source).word)
        fact("Decided", DisplayText.time(entry.decided), mono: true)
        fact("Last tried", DisplayText.time(entry.lastTried), mono: true)
        fact("Applied", entry.applied ? "Yes" : "No")
        Text("Applied is recorded apart from the verdict. It does not by itself prove a press.")
            .font(.caption)
            .foregroundStyle(.secondary)
        fact("Duration", "Not recorded in the ledger.")
        fact(
            "Expires",
            entry.rule.expiration.map { DisplayText.time(Date(timeIntervalSince1970: TimeInterval($0))) }
                ?? "Not recorded.")
        fact("Scope", scopeWord(entry.rule.scope))
        reason(entry.decision.reason)
        scores(entry.decision.scores, source: ActivitySource(entry.decision.source))
        ruleEvidence(evidence: evidence) {
            if !entry.rule.uuid.isEmpty {
                fact("Rule UUID", entry.rule.uuid, mono: true)
            }
            presence(entry)
        }
        historySection()
        if let onShowRecentAlert {
            Button("Show recent alert") { onShowRecentAlert() }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open the recent alert recorded under this saved decision")
        }
    }

    @ViewBuilder
    private func presence(_ entry: LedgerEntry) -> some View {
        let uuid = entry.rule.uuid
        if uuid.isEmpty {
            EmptyView()
        } else if let currentRules {
            if let rule = currentRules[uuid] {
                let flags = currentFlags(rule)
                Text(flags.isEmpty ? "In LuLu rules now." : "In LuLu rules now: \(flags).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("Not in LuLu rules now.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } else {
            Text("Current LuLu rules could not be read, so whether this rule is still there is unknown.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private func currentFlags(_ rule: LuLuRule) -> String {
        var flags: [String] = []
        if rule.disabled { flags.append("disabled") }
        if rule.temporary { flags.append("temporary") }
        if let expiration = rule.expiration {
            let date = Date(timeIntervalSince1970: TimeInterval(expiration))
            flags.append(
                date < Date()
                    ? "expired \(DisplayText.time(date))" : "expires \(DisplayText.time(date))")
        }
        return flags.joined(separator: " · ")
    }

    @ViewBuilder
    private func historySection() -> some View {
        sectionTitle("History")
        Text("State changes, oldest first. A history row is not necessarily a new alert.")
            .font(.caption)
            .foregroundStyle(.secondary)
        if let historyProblem {
            HStack(spacing: 8) {
                Label("History cannot be read: \(historyProblem)", systemImage: "exclamationmark.triangle")
                    .textSelection(.enabled)
                Button("Retry") { onRetryHistory() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Read this entry's history again")
            }
        } else if let history {
            if history.isEmpty {
                Text("No history recorded.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(history.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider() }
                    historyRow(row)
                }
            }
        } else {
            ProgressView("Reading history…")
        }
    }

    private func historyRow(_ row: LedgerHistory) -> some View {
        let verdict = savedVerdict(row.decision.verdict)
        return VStack(alignment: .leading, spacing: 4) {
            Text(DisplayText.time(row.decided))
                .font(.callout.monospaced())
            Label(
                "\(verdict.word) · \(ActivitySource(row.decision.source).word) · applied \(row.applied ? "yes" : "no")",
                systemImage: verdict.symbol
            )
            .foregroundStyle(verdict.tint)
            let reason = DisplayText.clean(row.decision.reason)
            if !reason.isEmpty {
                Text(reason)
                    .font(.callout)
                    .textSelection(.enabled)
            }
            if let scores = row.decision.scores {
                Text(scoresLine(scores))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    // MARK: Shared pieces

    private func header(
        program: String, path: String, verdictWord: String, symbol: String, tint: Color,
        source: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(program)
                .font(.headline)
                .help(path.isEmpty ? program : path)
                .accessibilityAddTraits(.isHeader)
            Label(verdictWord, systemImage: symbol)
                .foregroundStyle(tint)
                .help(verdictWord)
            Text(source)
                .foregroundStyle(.secondary)
        }
    }

    private func fact(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(mono ? .callout.monospaced() : .body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func reason(_ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("Reason")
            let cleaned = DisplayText.clean(value)
            Text(cleaned.isEmpty ? "Not recorded." : cleaned)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func timings(_ timings: LogRecord.Timings?) -> some View {
        sectionTitle("Timings")
        if let timings {
            fact("Total", milliseconds(timings.total))
            fact("Verify", milliseconds(timings.verify))
            fact("Decide", milliseconds(timings.decide))
            fact("Judge", milliseconds(timings.judge))
            fact("Press", milliseconds(timings.press))
        } else {
            Text("Not recorded.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func scores(_ scores: Scores?, source: ActivitySource) -> some View {
        if let scores {
            sectionTitle("Judge scores")
            scoreRow("Telemetry", scores.telemetry)
            scoreRow("Forbidden by policy", scores.forbidden)
            scoreRow("Expected for this program", scores.expected)
            scoreRow("Known host", scores.known)
        } else if source == .judge {
            Text("Judge scores: Not recorded.")
                .foregroundStyle(.secondary)
        }
    }

    private func scoreRow(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text(ActivityModel.scoreWord(value))
                    .font(.callout.monospaced())
            }
            ProgressView(value: ActivityModel.clampedScore(value))
                .labelsHidden()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(ActivityModel.scoreWord(value))")
    }

    @ViewBuilder
    private func ruleEvidence<Extra: View>(
        evidence: RuleEvidence, @ViewBuilder extra: () -> Extra
    ) -> some View {
        sectionTitle("Rule")
        Label(evidence.word, systemImage: evidence.symbol)
            .help(evidence.word)
        extra()
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func text(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "Not recorded." }
        return DisplayText.clean(value)
    }

    private func milliseconds(_ value: Int?) -> String {
        value.map { "\($0) ms" } ?? "Not recorded."
    }

    private func scoresLine(_ scores: Scores) -> String {
        "telemetry=\(ActivityModel.scoreWord(scores.telemetry))"
            + ", forbidden=\(ActivityModel.scoreWord(scores.forbidden))"
            + ", expected=\(ActivityModel.scoreWord(scores.expected))"
            + ", known=\(ActivityModel.scoreWord(scores.known))"
    }

    private func scopeWord(_ scope: Int?) -> String {
        switch scope {
        case 0, nil: "Process"
        case 1: "Endpoint"
        case 2: "Endpoint and child processes"
        default: "Not recorded."
        }
    }

    private func savedProgramName(_ rule: LuLuRule) -> String {
        if !rule.name.isEmpty { return DisplayText.clean(rule.name) }
        let fromPath = URL(filePath: rule.path).lastPathComponent
        return fromPath.isEmpty ? "Unknown program" : fromPath
    }

    private func savedVerdict(_ verdict: CoralCore.Verdict) -> (word: String, symbol: String, tint: Color) {
        switch verdict {
        case .allow: ("Allow", "checkmark.circle", .green)
        case .block: ("Block", "xmark.octagon", .red)
        case .leave: ("Left", "hand.raised", .orange)
        }
    }

    private func tint(_ verdictWord: String) -> Color {
        switch verdictWord {
        case "Allow": .green
        case "Block": .red
        case "Left": .orange
        case "Closed", "Closed before answer": .gray
        case "Not confirmed", "Rule mismatch": .orange
        default: .secondary
        }
    }
}
