import CoralCore
import CoralMac
import SwiftUI

/// The trailing detail for one Rules row: everything recorded for it, plainly labeled.
/// Missing values read "Not recorded."; attribution never claims more than the recorded
/// ids support. This inspector only reads; rule changes stay in LuLu or the terminal.
public struct RulesInspector: View {
    public enum Content {
        case policy(PolicyRuleDetail)
        case owner(OwnerRuleDetail)
        case lulu(LuLuRuleDetail)
    }

    private var content: Content
    private var jump: ActivityJump?
    private var onShowInActivity: (() -> Void)?

    public init(content: Content, jump: ActivityJump? = nil, onShowInActivity: (() -> Void)? = nil) {
        self.content = content
        self.jump = jump
        self.onShowInActivity = onShowInActivity
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch content {
                case .policy(let detail): policy(detail)
                case .owner(let detail): owner(detail)
                case .lulu(let detail): lulu(detail)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Policy entry

    @ViewBuilder
    private func policy(_ detail: PolicyRuleDetail) -> some View {
        header(
            title: "\(detail.tierWord) \(detail.index)",
            symbol: detail.tierWord == "Allow" ? "checkmark.circle" : "xmark.octagon",
            tint: detail.tierWord == "Allow" ? .green : .red,
            subtitle: detail.reason.isEmpty ? "No reason recorded." : detail.reason)
        fact("Reason", detail.reason.isEmpty ? "Not recorded." : detail.reason)
        fact("Hosts", detail.hostsLine, mono: true)
        fact("Ports", detail.portsLine, mono: true)
        if detail.programs.isEmpty {
            fact("Programs", "All programs")
        } else {
            fact("Programs", detail.programs.joined(separator: "\n"), mono: true)
        }
        fact("Signer", detail.signer ?? "Not recorded.")
        if detail.signer != nil {
            fact("Require signer", detail.requireSigner ? "Yes" : "No")
        }
        fact(
            "Bundle IDs",
            detail.bundleIDs.isEmpty ? "Not recorded." : detail.bundleIDs.joined(separator: ", "))
        fact(
            "Expires",
            detail.expiresHours.map { "expires in \($0) \($0 == 1 ? "hour" : "hours") at a time" }
                ?? "Not recorded.")
        fact(
            "Priority",
            detail.priority ? "Ranks above general blocks" : "No")
        fact("Any host", detail.anyHost ? "Yes" : "No")
    }

    // MARK: Owner decision

    @ViewBuilder
    private func owner(_ detail: OwnerRuleDetail) -> some View {
        let choice = detail.choice
        header(
            title: detail.actionWord,
            symbol: "person.fill",
            tint: choice.action == .block ? .red : .green,
            subtitle: RulesModel.programName(path: choice.path, fallback: choice.key))
        fact("Program", RulesModel.programName(path: choice.path, fallback: choice.key))
        fact("Path", choice.path, mono: true)
        fact("Key", choice.key, mono: true)
        fact("Destination", "\(choice.host):\(choice.port)", mono: true)
        fact("Expires", RulesModel.expiresWord(unix: choice.expiration))
        if detail.expired {
            Label(
                "Expired \(RulesModel.expiresWord(unix: choice.expiration))",
                systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.red)
        }
        switch detail.inLuLuNow {
        case true:
            Text("In LuLu rules now.")
                .foregroundStyle(.secondary)
        case false:
            Text("Not in LuLu rules now.")
                .foregroundStyle(.secondary)
        case nil:
            Text(
                "Current LuLu rules could not be read, so whether this choice still stands there is unknown."
            )
            .foregroundStyle(.secondary)
        }
        Text("Recorded in Coral's ledger. Changes stay in LuLu (LuLu > Rules > Show).")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // MARK: LuLu rule

    @ViewBuilder
    private func lulu(_ detail: LuLuRuleDetail) -> some View {
        let rule = detail.rule
        let attribution = detail.attribution
        let ownerAttribution = attribution == .ownerBlock || attribution == .ownerAllow
        header(
            title: rule.action == .allow ? "Allow" : "Block",
            symbol: ownerAttribution
                ? "person.fill" : (rule.action == .allow ? "checkmark.circle" : "xmark.octagon"),
            tint: rule.action == .allow ? .green : .red,
            subtitle: rule.name.isEmpty
                ? RulesModel.programName(path: rule.path, fallback: rule.key) : DisplayText.clean(rule.name))
        fact(
            "Program",
            rule.name.isEmpty
                ? RulesModel.programName(path: rule.path, fallback: rule.key) : DisplayText.clean(rule.name))
        fact("Path", rule.path, mono: true)
        fact("Key", rule.key, mono: true)
        fact("Destination", "\(rule.endpointHost ?? rule.host):\(rule.port)", mono: true)
        if let endpoint = rule.endpointHost, !endpoint.isEmpty, endpoint != rule.host {
            fact("Endpoint host", endpoint, mono: true)
        }
        fact("Signer", DisplayText.signer(rule.signer))
        fact("Type", detail.kindWord)
        fact("Scope", detail.scopeWord)
        fact("Match", detail.matchWord)
        fact("Disabled", rule.disabled ? "Yes" : "No")
        fact("Temporary", rule.temporary ? "Yes" : "No")
        fact("Expires", RulesModel.expiresWord(unix: rule.expiration))
        fact("Process", rule.pid.map { "#\($0)" } ?? "Not recorded.", mono: rule.pid != nil)
        fact("Created", RulesModel.expiresWord(unix: rule.created), mono: rule.created > 0)
        sectionTitle("Rule")
        Label(attribution.word, systemImage: attribution.symbol)
            .help(attribution.word)
        if case .createdInactive(let reason) = attribution {
            Text("Recorded as saved by Coral, but this rule is \(reason) now, so it is not marked active.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        if attribution == .unknown {
            Text("Coral's saved-rule record could not be read, so who saved this rule is unknown.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        if !rule.uuid.isEmpty {
            fact("Rule UUID", rule.uuid, mono: true)
        }
        if let onShowInActivity, jump != nil {
            Button("Show in Activity") { onShowInActivity() }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Open the recorded event for this rule in Activity")
        }
        Text("Changes stay in LuLu (LuLu > Rules > Show). Read-only here.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // MARK: Shared pieces

    private func header(title: String, symbol: String, tint: Color, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(tint)
                .help(title)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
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

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The Policy details shown when no policy entry is selected: the statement the judge
/// reads, the undecided rule, shared hosts, about texts, cutoffs and warnings.
public struct PolicyFactsView: View {
    private var policy: Policy

    public init(policy: Policy) {
        self.policy = policy
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Policy details")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(RulesModel.policyFacts(policy)) { fact in
                HStack(alignment: .top, spacing: 12) {
                    Text(fact.label)
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)
                    Text(fact.value)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            Link(
                "How a decision is made",
                destination: URL(
                    string: "https://github.com/Aureuma/coral/blob/main/docs/policy.md#how-a-decision-is-made"
                )!
            )
            .help("Open the policy guide: how a decision is made")
            Text("Read-only here. Policy changes use coral policy in a terminal.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
