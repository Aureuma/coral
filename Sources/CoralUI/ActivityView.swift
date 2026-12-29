import CoralCore
import CoralMac
import SwiftUI

/// Activity: the two timelines Coral keeps, newest first, filterable and pageable, with
/// the selected decision's inspector trailing or in a sheet by measured pane width.
public struct ActivityView: View {
    @Bindable var store: CoralStore
    @State private var segment: ActivitySegment = .recent
    @State private var filter = ActivityFilter()
    @State private var page = 0
    @State private var selectionID: String?
    @State private var sheetPresented = false
    @FocusState private var filterFocused: Bool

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
                    inspector(layout)
                        .frame(width: 300)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    inspectorButton(layout, width: proxy.size.width)
                }
            }
            .sheet(isPresented: $sheetPresented) {
                inspector(layout)
                    .frame(width: 360, height: 540)
            }
            .onChange(of: store.inspectorShown) { _, shown in
                if shown, proxy.size.width < 740 { sheetPresented = true }
                if !shown { sheetPresented = false }
            }
            .task {
                await store.refreshActivity()
                if let jump = store.pendingActivityJump { applyJump(jump) }
            }
        }
    }

    // MARK: List pane

    private func listPane(_ layout: ActivityLayout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Timeline", selection: $segment) {
                ForEach(ActivitySegment.allCases, id: \.self) {
                    Text($0.title).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Timeline")
            countsLine
            filters(wide: layout.wideTable)
            content(layout)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: segment) { _, newSegment in
            if !ActivityVerdictFilter.options(for: newSegment).contains(filter.verdict) {
                filter.verdict = .all
            }
            if !ActivitySourceFilter.options(for: newSegment).contains(filter.source) {
                filter.source = .all
            }
            page = 0
        }
        .onChange(of: filter) { _, _ in
            if page != 0 { page = 0 }
        }
        .onChange(of: filteredRows.map(\.id)) { _, _ in syncSelection() }
        .onChange(of: page) { _, _ in syncSelection() }
        .onChange(of: store.pendingActivityJump) { _, jump in
            if let jump { applyJump(jump) }
        }
    }

    private var countsLine: some View {
        HStack(spacing: 8) {
            Text(
                "\(recentRows.count) events · \(savedRows.count) saved decisions"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            Spacer()
            if segment == .recent, let snapshot = store.activity, snapshot.recent.damagedLines > 0 {
                Text("\(snapshot.recent.damagedLines) damaged log lines skipped. Valid lines stay.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func filters(wide: Bool) -> some View {
        if wide {
            HStack(spacing: 8) {
                programField.frame(width: 170)
                hostField.frame(width: 140)
                verdictMenu
                sourceMenu
                clearButton
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    programField
                    hostField
                }
                HStack(spacing: 8) {
                    verdictMenu.frame(maxWidth: .infinity)
                    sourceMenu.frame(maxWidth: .infinity)
                    clearButton
                }
            }
        }
    }

    private var programField: some View {
        TextField("Program or path", text: $filter.program)
            .focused($filterFocused)
            .accessibilityLabel("Program or path")
            .help("Filter by program name or path")
    }

    private var hostField: some View {
        TextField("Host", text: $filter.host)
            .focused($filterFocused)
            .accessibilityLabel("Host")
            .help("Filter by host or destination")
    }

    private var verdictMenu: some View {
        Picker("Verdict", selection: $filter.verdict) {
            ForEach(ActivityVerdictFilter.options(for: segment), id: \.self) {
                Text($0.word).tag($0)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Verdict")
        .help("Filter by verdict")
    }

    private var sourceMenu: some View {
        Picker("Source", selection: $filter.source) {
            ForEach(ActivitySourceFilter.options(for: segment), id: \.self) {
                Text($0.word).tag($0)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Source")
        .help("Filter by source")
    }

    private var clearButton: some View {
        Button("Clear Filters") { filter.clear() }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Clear every filter")
            .accessibilityLabel("Clear Filters")
    }

    // MARK: Segment content and its states

    @ViewBuilder
    private func content(_ layout: ActivityLayout) -> some View {
        if let snapshot = store.activity {
            switch segment {
            case .recent: recentContent(snapshot, layout)
            case .saved: savedContent(snapshot, layout)
            }
        } else if store.activityLoading {
            ProgressView("Reading Coral’s files…")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            ContentUnavailableView {
                Label("Activity unavailable", systemImage: "clock")
            } description: {
                Text(store.loadError ?? "No activity has been read yet.")
                    .textSelection(.enabled)
            } actions: {
                Button("Retry") { Task { await store.refreshActivity() } }
                    .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder
    private func recentContent(_ snapshot: ActivitySnapshot, _ layout: ActivityLayout) -> some View {
        if let problem = snapshot.recentProblem {
            problemBanner("Recent alerts cannot be read: \(problem)")
            if snapshot.recent.records.isEmpty {
                ContentUnavailableView {
                    Label("No alerts could be read", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Valid lines stay readable once the log can be opened again.")
                        .foregroundStyle(.secondary)
                }
            }
        } else if snapshot.recent.records.isEmpty, snapshot.recent.damagedLines > 0 {
            ContentUnavailableView {
                Label("No alerts could be read", systemImage: "exclamationmark.triangle")
            } description: {
                Text(
                    "\(snapshot.recent.damagedLines) damaged log lines skipped. Valid lines stay."
                )
                .foregroundStyle(.secondary)
            } actions: {
                Button("Retry") { Task { await store.refreshActivity() } }
                    .buttonStyle(.glass)
            }
        } else if snapshot.recent.records.isEmpty {
            ContentUnavailableView("No alerts recorded yet", systemImage: "clock")
        } else if filteredRows.isEmpty {
            noMatching
        } else {
            table(layout)
            pagingFooter
        }
    }

    @ViewBuilder
    private func savedContent(_ snapshot: ActivitySnapshot, _ layout: ActivityLayout) -> some View {
        if let problem = snapshot.savedProblem {
            problemBanner("Saved decisions cannot be read: \(problem)")
            if snapshot.saved.isEmpty {
                ContentUnavailableView {
                    Label("No saved decisions could be read", systemImage: "exclamationmark.triangle")
                }
            }
        } else if snapshot.saved.isEmpty {
            ContentUnavailableView {
                Label("No saved decisions yet", systemImage: "clock")
            } description: {
                Text(
                    snapshot.savedMissing
                        ? "There is no ledger in this data folder yet. Saved decisions will appear here."
                        : "No decisions have been saved yet."
                )
                .foregroundStyle(.secondary)
            }
        } else if filteredRows.isEmpty {
            noMatching
        } else {
            table(layout)
            pagingFooter
        }
    }

    private var noMatching: some View {
        ContentUnavailableView {
            Label("No matching decisions", systemImage: "clock")
        } description: {
            Text("No decisions match every filter. Clearing the filters shows the whole timeline.")
                .foregroundStyle(.secondary)
        } actions: {
            Button("Clear Filters") { filter.clear() }
                .buttonStyle(.glass)
        }
    }

    private func problemBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle")
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { Task { await store.refreshActivity() } }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Read Activity again")
        }
        .padding(12)
        .glassCard()
    }

    // MARK: Table

    @ViewBuilder
    private func table(_ layout: ActivityLayout) -> some View {
        let rows = pageRows
        let selection = Binding<String?>(
            get: { selectionID },
            set: { selectionID = $0 })
        if layout.wideTable {
            Table(rows, selection: selection) {
                TableColumn("Verdict") { row in
                    Label(row.verdictWord, systemImage: row.verdictSymbol)
                        .foregroundStyle(verdictTint(row.verdictGroup))
                        .help(row.verdictWord)
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 110, ideal: 140)
                TableColumn("Program") { row in
                    Text(row.programName)
                        .lineLimit(2)
                        .help(row.programPath.isEmpty ? row.programName : row.programPath)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(row.accessibilityLabel)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 130, ideal: 170)
                TableColumn("Destination") { row in
                    Text(row.destination)
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(row.destination)
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 200, ideal: 240)
                TableColumn("Source") { row in
                    Text(row.source.word)
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                TableColumn("Time") { row in
                    Text(row.timeWord)
                        .font(.callout.monospaced())
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                TableColumn("Rule") { row in
                    Label(row.ruleWord, systemImage: row.ruleSymbol)
                        .lineLimit(2)
                        .help(row.ruleWord)
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 150, ideal: 180)
            }
            .onKeyPress(.return) { openDetails(layout) }
        } else {
            Table(rows, selection: selection) {
                TableColumn("Verdict") { row in
                    Label(row.verdictWord, systemImage: row.verdictSymbol)
                        .foregroundStyle(verdictTint(row.verdictGroup))
                        .help(row.verdictWord)
                        .accessibilityHidden(true)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 96, ideal: 110)
                TableColumn("Program") { row in
                    Text(row.programName)
                        .lineLimit(2)
                        .help(row.programPath.isEmpty ? row.programName : row.programPath)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(row.accessibilityLabel)
                        .gesture(
                            TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 120, ideal: 150)
                TableColumn("Destination") { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.destination)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(row.destination)
                        Text(row.detailLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(row.detailLine)
                    }
                    .accessibilityHidden(true)
                    .gesture(
                        TapGesture(count: 2).onEnded { _ = openDetails(layout) })
                }
                .width(min: 170, ideal: 220)
            }
            .onKeyPress(.return) { openDetails(layout) }
        }
    }

    private var pagingFooter: some View {
        HStack(spacing: 8) {
            Text(ActivityModel.rangeText(total: filteredRows.count, page: page))
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityLabel(
                    "Showing \(ActivityModel.rangeText(total: filteredRows.count, page: page))")
            Spacer()
            Button {
                page -= 1
            } label: {
                Label("Previous page", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .disabled(page <= 0)
            .help("Previous page")
            .accessibilityLabel("Previous page")
            Text(
                "Page \(ActivityModel.clampedPage(page, total: filteredRows.count) + 1) of \(ActivityModel.pageCount(total: filteredRows.count))"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            Button {
                page += 1
            } label: {
                Label("Next page", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .disabled(page >= ActivityModel.pageCount(total: filteredRows.count) - 1)
            .help("Next page")
            .accessibilityLabel("Next page")
        }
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
        switch ActivityModel.inspectorOpenAction(
            hasSelection: selectionRow != nil, filterFocused: filterFocused,
            inlineInspector: layout.inlineInspector)
        {
        case .inline:
            store.inspectorShown = true
        case .sheet:
            sheetPresented = true
        case .none:
            return .ignored
        }
        return .handled
    }

    @ViewBuilder
    private func inspector(_ layout: ActivityLayout) -> some View {
        if let snapshot = store.activity, let row = selectionRow {
            switch row.segment {
            case .recent:
                if let record = record(for: row, in: snapshot) {
                    DecisionInspector(
                        record: record,
                        onShowSavedDecision: savedLink(for: record, in: snapshot))
                } else {
                    noSelection
                }
            case .saved:
                if let entry = entry(for: row, in: snapshot) {
                    DecisionInspector(
                        entry: entry,
                        history: store.histories[entry.id],
                        historyProblem: store.historyProblems[entry.id],
                        coralRuleIDs: snapshot.coralRuleIDs,
                        currentRules: snapshot.currentRules,
                        onRetryHistory: { Task { await store.loadHistory(entry.id, force: true) } },
                        onShowRecentAlert: recentLink(for: entry, in: snapshot)
                    )
                    .task(id: entry.id) { await store.loadHistory(entry.id) }
                } else {
                    noSelection
                }
            }
        } else {
            noSelection
        }
    }

    private var noSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No selection", systemImage: "sidebar.right")
                .font(.headline)
            Text("Select a decision to see its details.")
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Rows and cross-links

    private var recentRows: [ActivityRow] {
        guard let snapshot = store.activity else { return [] }
        return ActivityModel.recentRows(snapshot.recent.records)
    }

    private var savedRows: [ActivityRow] {
        guard let snapshot = store.activity else { return [] }
        return ActivityModel.savedRows(
            snapshot.saved, coralRuleIDs: snapshot.coralRuleIDs,
            currentRules: snapshot.currentRules)
    }

    private func rows(for segment: ActivitySegment) -> [ActivityRow] {
        segment == .recent ? recentRows : savedRows
    }

    private var filteredRows: [ActivityRow] {
        ActivityModel.filtered(rows(for: segment), filter)
    }

    private var pageRows: [ActivityRow] {
        ActivityModel.pageRows(filteredRows, page: page)
    }

    private var selectionRow: ActivityRow? {
        rows(for: segment).first { $0.id == selectionID }
    }

    /// Shows one row another screen linked to, clearing filters so it cannot be hidden.
    private func applyJump(_ jump: ActivityJump) {
        let rows = rows(for: jump.segment)
        filter.clear()
        segment = jump.segment
        page = ActivityModel.pageIndex(containing: jump.rowID, in: rows)
        selectionID = jump.rowID
        store.pendingActivityJump = nil
    }

    private func syncSelection() {
        let clamped = ActivityModel.clampedPage(page, total: filteredRows.count)
        if clamped != page { page = clamped }
        let ids = ActivityModel.pageRows(filteredRows, page: clamped).map(\.id)
        if let selectionID, ids.contains(selectionID) { return }
        selectionID = ids.first
    }

    private func record(for row: ActivityRow, in snapshot: ActivitySnapshot) -> LogRecord? {
        guard let index = row.recordIndex, snapshot.recent.records.indices.contains(index)
        else { return nil }
        return snapshot.recent.records[index]
    }

    private func entry(for row: ActivityRow, in snapshot: ActivitySnapshot) -> LedgerEntry? {
        guard let index = row.entryIndex, snapshot.saved.indices.contains(index)
        else { return nil }
        return snapshot.saved[index]
    }

    private func savedLink(
        for record: LogRecord, in snapshot: ActivitySnapshot
    ) -> (() -> Void)? {
        guard let ledgerID = record.ledgerID else { return nil }
        let target = "saved-\(ledgerID)"
        let saved = ActivityModel.savedRows(
            snapshot.saved, coralRuleIDs: snapshot.coralRuleIDs,
            currentRules: snapshot.currentRules)
        guard saved.contains(where: { $0.id == target }) else { return nil }
        return { showSaved(target, in: saved) }
    }

    private func recentLink(
        for entry: LedgerEntry, in snapshot: ActivitySnapshot
    ) -> (() -> Void)? {
        let recent = ActivityModel.recentRows(snapshot.recent.records)
        guard let row = recent.first(where: { $0.ledgerID == entry.id }) else { return nil }
        return { showRecent(row.id, in: recent) }
    }

    private func showSaved(_ rowID: String, in saved: [ActivityRow]) {
        filter.clear()
        segment = .saved
        page = ActivityModel.pageIndex(containing: rowID, in: saved)
        selectionID = rowID
    }

    private func showRecent(_ rowID: String, in recent: [ActivityRow]) {
        filter.clear()
        segment = .recent
        page = ActivityModel.pageIndex(containing: rowID, in: recent)
        selectionID = rowID
    }
}

private func verdictTint(_ group: ActivityVerdictGroup) -> Color {
    switch group {
    case .allow: .green
    case .block: .red
    case .left, .uncertain: .orange
    case .closed: .gray
    }
}
