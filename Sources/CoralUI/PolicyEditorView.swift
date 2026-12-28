import CoralCore
import CoralMac
import SwiftUI

/// The plain-text policy editor: edit the file as text, Check it with the same parser
/// `coral policy check` uses, review what the parser sees changing, then Apply through
/// the validated replacement (numbered backup kept; the saved file is reparsed and
/// compared, rolling back on any mismatch). Cancel asks before discarding edits.
public struct PolicyEditorView: View {
    @Bindable var store: CoralStore
    @State private var showsApplyConfirm = false
    @State private var showsDiscardConfirm = false
    @State private var showsReloadConfirm = false
    @State private var discardClosesSheet = true

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("Edit policy", systemImage: "doc.text")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if store.policyEditorDirty {
                    Text("Unsaved changes")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            if !store.policyEditorPath.isEmpty {
                Text(store.policyEditorPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if store.policyEditorMissing {
                Label(
                    "No policy file yet. This starter draft will be written on Apply.",
                    systemImage: "info.circle"
                )
                .foregroundStyle(.secondary)
            }
            TextEditor(text: draftBinding)
                .font(.callout.monospaced())
                .frame(minHeight: 300)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.4))
                )
                .accessibilityLabel("Policy file text")
                .help(
                    "The policy file as plain text. Check validates it with the same parser as coral policy check."
                )
            if let error = store.policyCheckError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            } else if let lines = store.policyCheckLines {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 130)
            }
            if let problem = store.policyEditorProblem {
                HStack(alignment: .top, spacing: 8) {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Reload from disk") { showsReloadConfirm = true }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help("Discard this draft and load the policy file as it is now")
                }
            }
            HStack(spacing: 8) {
                Button("Check") { Task { await store.checkPolicyEditor() } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(store.policyDraft == nil)
                    .help("Check this draft with the same parser coral policy check uses")
                    .accessibilityLabel("Check policy")
                if store.policyEditorDirty {
                    Button("Revert") {
                        discardClosesSheet = false
                        showsDiscardConfirm = true
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Discard edits and restore the saved policy text")
                }
                Spacer()
                Button("Cancel") { requestClose() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Close the editor")
                Button("Apply") { showsApplyConfirm = true }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(!store.policyEditorCanApply)
                    .help("Save this draft to the policy file (a backup of the previous file is kept)")
                    .accessibilityLabel("Apply policy changes")
            }
            Text("The running listener can reconsider alerts immediately after Apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 760, height: 640)
        .task { await store.loadPolicyEditor() }
        .onExitCommand { requestClose() }
        .confirmationDialog("Apply policy changes?", isPresented: $showsApplyConfirm) {
            Button("Apply Policy") {
                Task {
                    await store.applyPolicyEditor()
                    if store.policyEditorProblem == nil {
                        store.showPolicyEditor = false
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(applySummary)
        }
        .confirmationDialog("Discard changes?", isPresented: $showsDiscardConfirm) {
            Button("Discard changes", role: .destructive) {
                store.discardPolicyDraft()
                if discardClosesSheet {
                    store.showPolicyEditor = false
                }
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your edits to the policy draft will be lost.")
        }
        .confirmationDialog("Reload from disk?", isPresented: $showsReloadConfirm) {
            Button("Reload") { Task { await store.loadPolicyEditor(force: true) } }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("The policy changed on disk. Reloading discards your draft edits.")
        }
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { store.policyDraft ?? "" },
            set: { store.setPolicyDraft($0) })
    }

    private var applySummary: String {
        let warning = "\n\nThe running listener can reconsider alerts immediately."
        if let loaded = store.policyLoadedPolicy, let checked = store.policyCheckedPolicy {
            let lines = PolicyEditorModel.diffLines(from: loaded, to: checked)
            return (lines.isEmpty ? "Only formatting changed." : lines.joined(separator: "\n")) + warning
        }
        if store.policyEditorMissing {
            return "Create the policy file with this draft." + warning
        }
        return "Replace the policy file with this draft." + warning
    }

    private func requestClose() {
        if store.policyEditorDirty {
            discardClosesSheet = true
            showsDiscardConfirm = true
        } else {
            store.showPolicyEditor = false
        }
    }
}
