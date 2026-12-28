import CoralCore
import CoralMac
import SwiftUI

/// Rules: the policy file, recorded owner decisions and LuLu's rules, each grouped by
/// program and searchable, with one rule's details trailing or in a sheet by measured
/// pane width. Read-only: changes stay in LuLu and in `coral policy`.
public struct RulesView: View {
    @Bindable var store: CoralStore
    @State private var segment: RulesSegment = .policy
    @State private var search = ""
    @State private var createdByCoralOnly = false
    @State private var selectionID: String?
    @State private var expandedIDs: Set<String> = []
    @State private var showsPolicyFacts = false
    @State private var sheetPresented = false
    @FocusState private var searchFocused: Bool

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = ActivityLayout.make(
                detailWidth: proxy.size.width, inspectorShown: store.inspectorShown)
            HStack(spacing: 0) {
                listPane(layout)
                if layout.inlineInspector {
                    Divider()
                    inspectorPane
                        .frame(width: 300)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    inspectorButton(layout, width: proxy.size.width)
                }
            }
            .sheet(isPresented: $sheetPresented) {
                inspectorPane
                    .frame(width: 360, height: 540)
            }
            .onChange(of: store.inspectorShown) { _, shown in
                if shown, proxy.size.width < 740 { sheetPresented = true }
                if !shown { sheetPresented = false }
            }
            .task { await store.refreshRules() }
        }
    }

    // MARK: List pane

    private func listPane(_ layout: ActivityLayout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Rules source", selection: $segment) {
                ForEach(RulesSegment.allCases, id: \.self) {
                    Text($0.title).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Rules source")
            countsLine
            searchRow(layout)
            content(layout)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: segment) { _, _ in
            if segment != .lulu { createdByCoralOnly = false }
            showsPolicyFacts = false
            if let first = displayedGroups.first { expandedIDs = [first.id] }
        }
        .onChange(of: displayedRows.map(\.id)) { _, _ in syncSelection() }
        .onChange(of: selectionID) { _, newSelection in
            guard let newSelection else { return }
            if displayedRows.contains(where: { $0.id == newSelection }) {
                showsPolicyFacts = false
            } else {
                selectionID = displayedRows.first?.id
            }
        }
    }

    private var countsLine: some View {
        HStack(spacing: 8) {
            Text(countsText)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(displayedRows.count) shown")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var countsText: String {
        guard let snapshot = store.rules else { return "Reading rules…" }
        let policyCount = (snapshot.policy?.block.count ?? 0) + (snapshot.policy?.allow.count ?? 0)
        let luluCount = snapshot.luluRules?.count ?? 0
        return
            "\(policyCount) policy entries · \(snapshot.ownerChoices.count) owner decisions · \(luluCount) LuLu rules"
    }

    @ViewBuilder
    private func searchRow(_ layout: ActivityLayout) -> some View {
        if layout.wideTable {
            HStack(spacing: 8) {
                searchField.frame(width: 260)
                if segment == .lulu { createdToggle }
                if segment == .policy {
                    policyDetailsButton(layout)
                    editPolicyButton
                }
                if searchActive { clearSearchButton }
                Spacer()
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    searchField
                    if searchActive { clearSearchButton }
                }
                HStack(spacing: 8) {
                    if segment == .lulu { createdToggle }
                    if segment == .policy {
                        policyDetailsButton(layout)
                        editPolicyButton
                    }
                }
            }
        }
    }

    private var editPolicyButton: some View {
        Button("Edit Policy…") { store.showPolicyEditor = true }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Open the policy file as plain text")
            .accessibilityLabel("Edit Policy")
    }

    private func policyDetailsButton(_ layout: ActivityLayout) -> some View {
        Button("Policy details") {
            showsPolicyFacts.toggle()
            if showsPolicyFacts, !layout.inlineInspector { sheetPresented = true }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .help("Show the policy statement, cutoffs and warnings")
        .accessibilityLabel("Policy details")
    }

    private var searchField: some View {
        TextField("Program or endpoint", text: $search)
            .focused($searchFocused)
            .accessibilityLabel("Program or endpoint")
            .help("Filter by program, path, host or endpoint")
    }

    private var createdToggle: some View {
        Toggle("Created by Coral only", isOn: $createdByCoralOnly)
            .toggleStyle(.switch)
            .accessibilityLabel("Created by Coral only")
            .help("Show only LuLu rules recorded as saved by Coral and still active")
    }

    private var clearSearchButton: some View {
        Button("Clear Search") {
            search = ""
            createdByCoralOnly = false
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .help("Clear the search and filters")
        .accessibilityLabel("Clear Search")
    }

    private var searchActive: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
            || (segment == .lulu && createdByCoralOnly)
    }

    // MARK: Segment content and its states

    @ViewBuilder
    private func content(_ layout: ActivityLayout) -> some View {
        if let snapshot = store.rules {
            switch segment {
            case .policy: policyContent(snapshot, layout)
            case .owner: ownerContent(snapshot, layout)
            case .lulu: luluContent(snapshot, layout)
            }
        } else if store.rulesLoading {
            ProgressView("Reading Coral’s files…")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            ContentUnavailableView {
                Label("Rules unavailable", systemImage: "list.bullet.rectangle")
            } description: {
                Text(store.loadError ?? "No rules have been read yet.")
                    .textSelection(.enabled)
            } actions: {
                Button("Retry") { Task { await store.refreshRules() } }
                    .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder
    private func policyContent(_ snapshot: RulesSnapshot, _ layout: ActivityLayout) -> some View {
        if let problem = snapshot.policyProblem {
            problemBanner("The policy could not be loaded: \(problem)")
            ContentUnavailableView {
                Label("Policy could not be loaded", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Fix the policy file, then refresh. Nothing here was changed.")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } else if snapshot.policy?.block.isEmpty != false, snapshot.policy?.allow.isEmpty != false {
            ContentUnavailableView {
                Label("No policy entries", systemImage: "list.bullet.rectangle")
            } description: {
                Text("The policy file loads but names no blocks or allows yet.")
                    .foregroundStyle(.secondary)
            }
        } else if displayedGroups.isEmpty {
            noMatching
        } else {
            ruleList(layout)
        }
    }

    @ViewBuilder
    private func ownerContent(_ snapshot: RulesSnapshot, _ layout: ActivityLayout) -> some View {
        if let problem = snapshot.ownerProblem {
            problemBanner("Owner decisions cannot be read: \(problem)")
            ContentUnavailableView {
                Label("Owner decisions could not be read", systemImage: "exclamationmark.triangle")
            }
        } else if snapshot.ownerChoices.isEmpty {
            ContentUnavailableView {
                Label("No owner decisions yet", systemImage: "person.fill")
            } description: {
                Text(
                    snapshot.ownerMissing
                        ? "There is no ledger in this data folder yet. Decisions you make in LuLu will appear here."
                        : "No owner decisions have been recorded yet."
                )
                .foregroundStyle(.secondary)
            }
        } else if displayedGroups.isEmpty {
            noMatching
        } else {
            ruleList(layout)
        }
    }

    @ViewBuilder
    private func luluContent(_ snapshot: RulesSnapshot, _ layout: ActivityLayout) -> some View {
        if let problem = snapshot.luluProblem {
            problemBanner("LuLu's rules cannot be read: \(problem)")
            ContentUnavailableView {
                Label("LuLu rules could not be read", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Changes stay in LuLu (LuLu > Rules > Show).")
                    .foregroundStyle(.secondary)
            }
        } else if snapshot.luluRules?.isEmpty != false {
            ContentUnavailableView {
                Label("No LuLu rules", systemImage: "list.bullet.rectangle")
            } description: {
                Text("LuLu's rules file is readable and holds no rules.")
                    .foregroundStyle(.secondary)
            }
        } else if displayedGroups.isEmpty, createdByCoralOnly, !searchActiveWithoutToggle {
            ContentUnavailableView {
                Label("No active Coral rules", systemImage: "doc.badge.plus")
            } description: {
                Text("No enabled, unexpired LuLu rule is recorded as saved by Coral.")
                    .foregroundStyle(.secondary)
            } actions: {
                clearSearchButton
            }
        } else if displayedGroups.isEmpty {
            noMatching
        } else {
            ruleList(layout)
        }
    }

    private var searchActiveWithoutToggle: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var noMatching: some View {
        ContentUnavailableView {
            Label("No matching rules", systemImage: "magnifyingglass")
        } description: {
            Text("No rules match the search in this section.")
                .foregroundStyle(.secondary)
        } actions: {
            clearSearchButton
        }
    }

    private func problemBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle")
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { Task { await store.refreshRules() } }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Read the rules again")
        }
        .padding(12)
        .glassCard()
    }

    // MARK: Disclosure list

    private func ruleList(_ layout: ActivityLayout) -> some View {
        List(selection: selectionBinding) {
            ForEach(displayedGroups) { group in
                DisclosureGroup(isExpanded: expandedBinding(group.id)) {
                    ForEach(group.rows) { row in
                        rowView(row)
                            .tag(row.id)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(group.title)
                                .font(.headline)
                            Text("\(group.rows.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !group.caption.isEmpty {
                            Text(group.caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(group.caption)
                        }
                    }
                }
            }
        }
        .onKeyPress(.return) { openDetails(layout) }
    }

    private func rowView(_ row: RuleListRow) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: row.symbol)
                .foregroundStyle(tintColor(row.tint))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.title)
                        .lineLimit(2)
                    if let badge = row.badgeSymbol {
                        Image(systemName: badge)
                            .foregroundStyle(.secondary)
                            .help("Created by Coral")
                            .accessibilityHidden(true)
                    }
                }
                Text(row.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if !row.tags.isEmpty {
                    Text(row.tags.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.detail)
        .help(row.detail)
    }

    private var selectionBinding: Binding<String?> {
        Binding(get: { selectionID }, set: { selectionID = $0 })
    }

    private func expandedBinding(_ groupID: String) -> Binding<Bool> {
        Binding(
            get: { searchActive || expandedIDs.contains(groupID) },
            set: { newValue in
                if newValue { expandedIDs.insert(groupID) } else { expandedIDs.remove(groupID) }
            })
    }

    // MARK: Inspector placement

    private func inspectorButton(_ layout: ActivityLayout, width: Double) -> some View {
        Button {
            toggleInspector(layout, width: width)
        } label: {
            Label("Inspector", systemImage: "sidebar.right")
                .labelStyle(.iconOnly)
        }
        .help(
            width < 740
                ? "Show or hide the inspector sheet (⌥⌘I)"
                : "Show or hide the inspector (⌥⌘I)"
        )
        .accessibilityLabel("Show or hide the inspector")
    }

    private func toggleInspector(_ layout: ActivityLayout, width: Double) {
        if layout.inlineInspector {
            store.inspectorShown = false
        } else if width < 740 {
            sheetPresented.toggle()
            store.inspectorShown = sheetPresented
        } else {
            store.inspectorShown = true
        }
    }

    private func openDetails(_ layout: ActivityLayout) -> KeyPress.Result {
        if searchFocused { return .ignored }
        guard selectionID != nil else { return .ignored }
        if layout.inlineInspector {
            store.inspectorShown = true
        } else {
            sheetPresented = true
        }
        return .handled
    }

    @ViewBuilder
    private var inspectorPane: some View {
        if segment == .policy, showsPolicyFacts, let policy = store.rules?.policy {
            ScrollView { PolicyFactsView(policy: policy) }
        } else if let snapshot = store.rules, let content = inspectorContent(snapshot) {
            switch content {
            case .policy(let detail):
                RulesInspector(content: .policy(detail))
            case .owner(let detail):
                RulesInspector(content: .owner(detail))
            case .lulu(let detail):
                RulesInspector(
                    content: .lulu(detail),
                    jump: snapshot.activityJumps[detail.rule.uuid],
                    onShowInActivity: snapshot.activityJumps[detail.rule.uuid].map { jump in
                        {
                            store.pendingActivityJump = jump
                            store.section = .activity
                        }
                    })
            }
        } else if segment == .policy, let policy = store.rules?.policy {
            ScrollView { PolicyFactsView(policy: policy) }
        } else {
            noSelection
        }
    }

    private func inspectorContent(_ snapshot: RulesSnapshot) -> RulesInspector.Content? {
        guard let selectionID else { return nil }
        let now = Date()
        switch segment {
        case .policy:
            guard let policy = snapshot.policy,
                let detail = RulesModel.policyDetail(forRowID: selectionID, in: policy)
            else { return nil }
            return .policy(detail)
        case .owner:
            guard
                let detail = RulesModel.ownerDetail(
                    forRowID: selectionID, in: snapshot.ownerChoices,
                    luluRules: snapshot.luluRules, now: now)
            else { return nil }
            return .owner(detail)
        case .lulu:
            guard let rules = snapshot.luluRules,
                let detail = RulesModel.luluDetail(
                    forRowID: selectionID, in: rules, coralRuleIDs: snapshot.coralRuleIDs,
                    ownerConnections: snapshot.ownerConnections, now: now)
            else { return nil }
            return .lulu(detail)
        }
    }

    private var noSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No selection", systemImage: "sidebar.right")
                .font(.headline)
            Text("Select a rule to see its details.")
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Groups, search and selection

    private var allGroups: [RuleListGroup] {
        guard let snapshot = store.rules else { return [] }
        let now = Date()
        switch segment {
        case .policy:
            guard let policy = snapshot.policy else { return [] }
            return RulesModel.policyGroups(policy: policy, home: snapshot.policyHome)
        case .owner:
            return RulesModel.ownerGroups(
                choices: snapshot.ownerChoices, now: now, home: snapshot.policyHome)
        case .lulu:
            guard let rules = snapshot.luluRules else { return [] }
            return RulesModel.luluGroups(
                rules: rules, coralRuleIDs: snapshot.coralRuleIDs,
                ownerConnections: snapshot.ownerConnections, now: now, home: snapshot.policyHome)
        }
    }

    private var displayedGroups: [RuleListGroup] {
        var groups = RulesModel.filtered(allGroups, search: search)
        if segment == .lulu, createdByCoralOnly {
            groups = groups.compactMap { group in
                let rows = group.rows.filter { $0.tags.contains("Created by Coral") }
                return rows.isEmpty
                    ? nil
                    : RuleListGroup(id: group.id, title: group.title, caption: group.caption, rows: rows)
            }
        }
        return groups
    }

    private var displayedRows: [RuleListRow] {
        displayedGroups.flatMap(\.rows)
    }

    private func syncSelection() {
        if expandedIDs.isEmpty, let first = displayedGroups.first {
            expandedIDs.insert(first.id)
        }
        let ids = displayedRows.map(\.id)
        if let selectionID, ids.contains(selectionID) { return }
        selectionID = ids.first
    }
}

private func tintColor(_ tint: RuleTint) -> Color {
    switch tint {
    case .red: .red
    case .green: .green
    case .gray: .gray
    case .amber: .orange
    }
}
