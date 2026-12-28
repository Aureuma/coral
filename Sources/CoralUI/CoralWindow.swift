import SwiftUI

/// The one Coral window: a native sidebar of the six sections and one detail pane.
/// Overview, Activity, Rules, Judge and Permissions & Health are wired to real data; Updates & Help follows.
public struct CoralWindow: View {
    @Bindable var store: CoralStore
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(CoralSection.allCases, selection: $store.section) { section in
                Label(section.title, systemImage: section.symbol)
                    .accessibilityLabel(section.title)
            }
            .listStyle(.sidebar)
            .controlSize(.small)
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 260)
        } detail: {
            detail
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(store.section.title)
                            .font(.headline)
                            .accessibilityLabel(store.section.title)
                    }
                    ToolbarItem(placement: .navigation) {
                        Button {
                            columnVisibility = columnVisibility == .all ? .detailOnly : .all
                        } label: {
                            Label("Sidebar", systemImage: "sidebar.left")
                                .labelStyle(.iconOnly)
                        }
                        .help("Show or hide the sidebar")
                        .accessibilityLabel("Show or hide the sidebar")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .labelStyle(.iconOnly)
                        }
                        .help("Refresh (⌘R)")
                        .accessibilityLabel("Refresh")
                    }
                }
        }
        .frame(minWidth: 760, minHeight: 500)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
    }

    @ViewBuilder
    private var detail: some View {
        switch store.section {
        case .overview:
            OverviewView(store: store)
        case .activity:
            ActivityView(store: store)
        case .rules:
            RulesView(store: store)
        case .judge:
            JudgeView(store: store)
        case .health:
            HealthView(store: store)
        case .help:
            ContentUnavailableView {
                Label(store.section.title, systemImage: store.section.symbol)
            } description: {
                Text(placeholderText(for: store.section))
            }
        }
    }

    /// What a placeholder screen will hold, and the shortcut that selects it.
    private func placeholderText(for section: CoralSection) -> String {
        switch section {
        case .rules:
            "Policy entries, your owner decisions and LuLu's rules will appear here in the next slice. Shortcut: Command-3."
        case .judge:
            "Your judge model choice and a test question will appear here in the next slice. Shortcut: Command-4."
        case .health:
            "LuLu access, notifications and diagnostics will appear here in the next slice. Shortcut: Command-5."
        case .help:
            "Version, update steps and guide links will appear here in the next slice. Shortcut: Command-6."
        case .overview, .activity:
            ""
        }
    }
}
