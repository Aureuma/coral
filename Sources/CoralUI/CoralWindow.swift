import SwiftUI

/// The one Coral window: a native sidebar of the six sections and one detail pane.
/// Overview and Activity are wired to real data; the other sections follow in order.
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
        case .rules, .judge, .health, .help:
            ContentUnavailableView {
                Label(store.section.title, systemImage: store.section.symbol)
            } description: {
                Text(
                    "This section is not in the first UI slice yet. Overview is ready; the remaining sections follow next."
                )
            }
        }
    }
}
