import CoralCore
import CoralMac
import SwiftUI

/// Judge: the saved judge choices, a searchable model picker for each, what sending to
/// the judge means, and one Test Question against the fixed sample. Choices are a draft
/// until Apply writes them through the validated policy replacement; nothing here
/// presses, decides or touches LuLu.
public struct JudgeView: View {
    @Bindable var store: CoralStore
    @State private var pickerTarget: PickerTarget?

    private enum PickerTarget: String, Identifiable {
        case primary, fallback

        var id: String { rawValue }

        var title: String {
            switch self {
            case .primary: "Primary model"
            case .fallback: "Fallback model"
            }
        }
    }

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let snapshot = store.judge {
                    if let problem = snapshot.policyProblem {
                        policyProblemCard(problem)
                    } else if let policy = snapshot.policy {
                        content(policy, snapshot)
                    }
                } else if store.loadError != nil {
                    ContentUnavailableView {
                        Label("Judge unavailable", systemImage: "slider.horizontal.3")
                    } description: {
                        Text(store.loadError ?? "")
                            .textSelection(.enabled)
                    } actions: {
                        Button("Retry") { Task { await store.refreshJudge() } }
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
        .task { await store.refreshJudge() }
        .sheet(item: $pickerTarget) { target in
            ModelPickerView(
                title: target.title,
                current: target == .primary ? store.judgeDraftModel : store.judgeDraftFallback,
                isFallback: target == .fallback,
                other: target == .primary ? (store.judgeDraftFallback ?? "") : store.judgeDraftModel,
                otherLabel: target == .primary ? "fallback model" : "primary model",
                catalog: store.judgeCatalog
            ) { value in
                switch target {
                case .primary:
                    store.setJudgeDraft(
                        model: value ?? store.judgeDraftModel, fallback: store.judgeDraftFallback)
                case .fallback:
                    store.setJudgeDraft(model: store.judgeDraftModel, fallback: value)
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ policy: Policy, _ snapshot: JudgeSnapshot) -> some View {
        if let down = snapshot.judgeDownSince {
            outageCard(policy, since: down, error: snapshot.judgeError)
        }
        modelCard(policy)
        factsCard(policy)
        noticeCard
        testCard
    }

    // MARK: Cards

    private func modelCard(_ policy: Policy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Judge model")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            pickerRow(
                label: "Primary model", value: displayName(store.judgeDraftModel)
            ) {
                pickerTarget = .primary
            }
            pickerRow(
                label: "Fallback model",
                value: store.judgeDraftFallback.map(displayName) ?? "None"
            ) {
                pickerTarget = .fallback
            }
            if let problem = draftProblem ?? draftFormatWarning {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button(store.judgeCatalog.isEmpty ? "Load Models" : "Refresh Models") {
                    Task { await store.loadJudgeCatalog() }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(store.judgeCatalogLoading)
                .help("Ask the judge program which chat models it offers")
                .accessibilityLabel(store.judgeCatalog.isEmpty ? "Load Models" : "Refresh Models")
                if store.judgeCatalogLoading {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading models…")
                        .foregroundStyle(.secondary)
                } else if let problem = store.judgeCatalogProblem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                        .lineLimit(2)
                        .textSelection(.enabled)
                } else if !store.judgeCatalog.isEmpty {
                    Text(
                        store.judgeCatalog.count == 1
                            ? "1 chat model loaded"
                            : "\(store.judgeCatalog.count) chat models loaded"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let problem = store.judgeApplyProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                if store.judgeDirty {
                    Text("Unsaved changes")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.judgeDirty {
                    Button("Revert") { store.revertJudgeDraft() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help("Restore the saved judge choices")
                }
                Button("Apply") { Task { await store.applyJudge() } }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(
                        !store.judgeDirty || draftProblem != nil || draftFormatWarning != nil
                            || store.judgeApplyBusy
                    )
                    .help("Save these judge choices to the policy file")
                    .accessibilityLabel("Apply judge choices")
                if store.judgeApplyBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            Text("A listed model does not prove access. Nothing is saved until Apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func pickerRow(label: String, value: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Button(action: action) {
                HStack(spacing: 6) {
                    Text(value)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Choose the \(label.lowercased())")
            .accessibilityLabel("\(label): \(value). Choose model.")
            .frame(maxWidth: 420, alignment: .leading)
            Spacer()
        }
    }

    private func factsCard(_ policy: Policy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            fact("Executable", policy.judge.omp, mono: true)
            fact("Timeout", "\(policy.judge.timeoutSeconds) seconds")
            fact(
                "When nothing decides",
                policy.onUndecided == .leave
                    ? "leave (kept; never leaves an alert open)"
                    : "allow_all (kept; never leaves an alert open)")
            Button("Edit Policy…") { store.showPolicyEditor = true }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open the policy file as plain text")
                .accessibilityLabel("Edit Policy")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func outageCard(_ policy: Policy, since: Date, error: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Judge unreachable since \(DisplayText.time(since))",
                systemImage: "exclamationmark.triangle"
            )
            .font(.headline)
            if let error {
                Text(error)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text(
                "Alerts are still decided for the process lifetime: by the judge's leaning "
                    + "scores, or Allow when the judge cannot answer."
            )
            .textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                "Your model provider may charge for requests. For alerts, Coral may send the program name, "
                    + "last 200 characters of its path with your home shortened, signer, host or address, port, "
                    + "policy statement and matching about text. This can happen while off. "
                    + "A fallback may receive the same details."
            )
            .textSelection(.enabled)
            Link(
                "Full explanation",
                destination: URL(
                    string:
                        "https://github.com/Aureuma/coral/blob/main/docs/how-it-works.md#what-is-sent-to-the-judge"
                )!
            )
            .help("Open what is sent to the judge (in your browser)")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var testCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test question")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 4) {
                sampleLine("Program", "coral doctor")
                sampleLine("Destination", "example.com:443")
                sampleLine("Signer", "unsigned")
                sampleLine("Statement", "none")
                sampleLine("About", "none")
            }
            .font(.callout)
            Text("This tests scoring only. It creates no decision or LuLu rule and never presses.")
                .font(.caption)
                .foregroundStyle(.secondary)
            testControls
            testResult
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    @ViewBuilder
    private var testControls: some View {
        switch store.judgeTest {
        case .running:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Waiting for the judge…")
                Spacer()
                Button("Cancel") { store.cancelJudgeTest() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Cancel the test question")
            }
        case .failed:
            HStack(spacing: 8) {
                Button("Test Question") { store.runJudgeTest() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(draftProblem != nil)
                    .help("Ask again (your provider may charge)")
                Button("Setup") { store.section = .health }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Open Permissions & Health")
                Spacer()
            }
        default:
            Button("Test Question") { store.runJudgeTest() }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
                .disabled(draftProblem != nil)
                .help("Ask the draft judge choices the sample question (your provider may charge)")
                .accessibilityLabel("Test Question")
        }
    }

    @ViewBuilder
    private var testResult: some View {
        switch store.judgeTest {
        case .done(let result):
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    "Answered by \(result.selector)",
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.green)
                if result.fallbackUsed {
                    Text("Fallback used")
                        .foregroundStyle(.secondary)
                }
                scoreRow("Telemetry", result.scores.telemetry)
                scoreRow("Forbidden by policy", result.scores.forbidden)
                scoreRow("Expected for this program", result.scores.expected)
                scoreRow("Known host", result.scores.known)
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .textSelection(.enabled)
        case .idle, .running:
            EmptyView()
        }
    }

    private func policyProblemCard(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Policy could not be loaded", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(problem)
                .textSelection(.enabled)
            Text("Judge choices need a policy that loads. Fix it in Rules, then refresh.")
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Open Rules") { store.section = .rules }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Open Rules to create or repair the policy")
                Button("Retry") { Task { await store.refreshJudge() } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Read the policy again")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    // MARK: Pieces

    private func displayName(_ selector: String) -> String {
        selector == "@judge" ? "omp role (@judge)" : DisplayText.clean(selector)
    }

    /// Blocking problems: a fallback identical to the primary. Blocks Test and Apply.
    private var draftProblem: String? {
        if let fallback = store.judgeDraftFallback, fallback == store.judgeDraftModel {
            return "Fallback must differ from the primary model."
        }
        return nil
    }

    /// Saved values that are not provider/model selectors stay visible and testable;
    /// only Apply is gated, since the policy patch would refuse them.
    private var draftFormatWarning: String? {
        if JudgePolicyEdit.cleanedSelector(store.judgeDraftModel) == nil {
            return
                "The primary model is not a provider/model selector. Choose a model or type one to save it; Test still works."
        }
        if let fallback = store.judgeDraftFallback,
            JudgePolicyEdit.cleanedSelector(fallback) == nil
        {
            return
                "The fallback model is not a provider/model selector. Choose a model or type one to save it; Test still works."
        }
        return nil
    }

    private func fact(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 160, alignment: .leading)
            Text(value)
                .font(mono ? .callout.monospaced() : .body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func sampleLine(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.callout.monospaced())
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
}
