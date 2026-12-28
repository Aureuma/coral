import CoralCore
import CoralMac
import SwiftUI

/// The searchable model picker for one judge choice: the omp role, an optional None for
/// the fallback, named chat models grouped by provider, and a typed provider/model entry.
/// Selecting the model the other choice already holds is refused in place; nothing is
/// saved until the Judge screen's Apply.
public struct ModelPickerView: View {
    private var title: String
    private var current: String?
    private var isFallback: Bool
    private var other: String
    private var otherLabel: String
    private var catalog: [CatalogModel]
    private var onSelect: (String?) -> Void

    @State private var search = ""
    @State private var manual = ""
    @State private var actionProblem: String?
    @Environment(\.dismiss) private var dismiss

    public init(
        title: String, current: String?, isFallback: Bool, other: String, otherLabel: String,
        catalog: [CatalogModel], onSelect: @escaping (String?) -> Void
    ) {
        self.title = title
        self.current = current
        self.isFallback = isFallback
        self.other = other
        self.otherLabel = otherLabel
        self.catalog = catalog
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Close without choosing")
            }
            TextField("Search models", text: $search)
                .accessibilityLabel("Search models")
                .help("Filter models by name, provider or selector")
            List {
                Section {
                    pickerRow(
                        title: "omp role (@judge)", subtitle: nil, value: "@judge",
                        symbol: "at")
                    if isFallback {
                        pickerRow(title: "None", subtitle: nil, value: nil, symbol: "minus.circle")
                    }
                }
                if catalog.isEmpty {
                    Section {
                        Text("No catalog loaded. Load models on the Judge screen, or type a selector below.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(providers, id: \.self) { provider in
                    Section(provider) {
                        ForEach(models(in: provider), id: \.selector) { model in
                            pickerRow(
                                title: model.selector, subtitle: model.name, value: model.selector,
                                symbol: "cpu")
                        }
                    }
                }
            }
            manualEntry
            if let actionProblem {
                Label(actionProblem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
        }
        .padding(20)
        .frame(width: 440, height: 580)
    }

    private var needle: String {
        search.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private var providers: [String] {
        var seen: [String] = []
        for model in catalog where matches(model) {
            if !seen.contains(model.provider) { seen.append(model.provider) }
        }
        return seen
    }

    private func matches(_ model: CatalogModel) -> Bool {
        needle.isEmpty
            || model.selector.lowercased().contains(needle)
            || model.name.lowercased().contains(needle)
            || model.provider.lowercased().contains(needle)
    }

    private func models(in provider: String) -> [CatalogModel] {
        catalog.filter { $0.provider == provider && matches($0) }
    }

    private func pickerRow(title: String, subtitle: String?, value: String?, symbol: String) -> some View {
        Button {
            select(value)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if current == value {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    private var manualEntry: some View {
        HStack(spacing: 8) {
            TextField("provider/model", text: $manual)
                .accessibilityLabel("Custom selector")
                .help("Type a provider/model selector")
                .onSubmit { addManual() }
            Button("Add Model…") { addManual() }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(JudgePolicyEdit.cleanedSelector(manual) == nil)
                .help("Use this typed selector as the \(title.lowercased())")
        }
    }

    private func addManual() {
        guard let cleaned = JudgePolicyEdit.cleanedSelector(manual) else { return }
        select(cleaned)
    }

    private func select(_ value: String?) {
        if let value, value == other {
            actionProblem = "That model is already the \(otherLabel). Choose a different one."
            return
        }
        onSelect(value)
        dismiss()
    }
}
