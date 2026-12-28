import AppKit
import CoralCore
import CoralMac
import SwiftUI

/// Updates & Help: the three versions side by side, the two-step Homebrew update in
/// plain words, and the guide links with their addresses always copyable. This screen
/// only reads versions already on this Mac: no update check, no polling, no installs.
public struct HelpView: View {
    @Bindable var store: CoralStore
    @Environment(\.openWindow) private var openWindow

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let snapshot = store.help {
                    let presentation = HelpPresentation.make(
                        running: snapshot.running, installed: snapshot.installed,
                        homebrew: snapshot.homebrew)
                    versionsCard(presentation)
                    updateCard
                    linksCard
                } else if store.loadError != nil {
                    ContentUnavailableView {
                        Label("Updates & Help unavailable", systemImage: "questionmark.circle")
                    } description: {
                        Text(store.loadError ?? "")
                            .textSelection(.enabled)
                    } actions: {
                        Button("Retry") { Task { await store.refreshHelp() } }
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
        .task { await store.refreshHelp() }
    }

    // MARK: Cards

    private func versionsCard(_ presentation: HelpPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Versions")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            fact("Running this window", presentation.running, mono: true)
            fact("Installed app", presentation.installedWord, mono: true)
            fact("Homebrew command", presentation.homebrewWord, mono: true)
            ForEach(Array(presentation.warnings.enumerated()), id: \.offset) { _, warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Updating Coral")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(HelpPresentation.updateExplanation)
                .textSelection(.enabled)
            VStack(alignment: .leading, spacing: 6) {
                stepLine(1, text: "Quit Coral (this window).")
                stepLine(2, command: "brew update")
                stepLine(3, command: "brew upgrade coral")
                stepLine(4, command: "coral install", note: "Run the Homebrew command, not this app.")
                stepLine(5, text: "Reopen Coral.")
            }
            Button("Copy commands") { copyCommands() }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Copy the three update commands")
                .accessibilityLabel("Copy update commands")
            Text("There is no update check in Coral: versions above are read from this Mac only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var linksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Help and guides")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(HelpPresentation.helpLinks.enumerated()), id: \.offset) { _, link in
                VStack(alignment: .leading, spacing: 2) {
                    Link(link.title, destination: URL(string: link.url)!)
                        .help("Open \(link.title) in your browser")
                    Text(link.url)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(link.url)
                }
            }
            Divider()
            Button {
                openWindow(id: "about")
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: BrandMark.nsImage)
                        .resizable()
                        .frame(width: 24, height: 24)
                        .accessibilityLabel("Coral icon")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("About Coral")
                        Text("Version and licenses")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Open About Coral")
            .accessibilityLabel("About Coral")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    // MARK: Pieces

    private func stepLine(_ number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            Text(text)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func stepLine(_ number: Int, command: String, note: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(command)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(command)\(note.map { ". \($0)" } ?? "")")
    }

    private func copyCommands() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(HelpPresentation.updateCommands.joined(separator: "\n"), forType: .string)
    }

    private func fact(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 170, alignment: .leading)
            Text(value)
                .font(mono ? .callout.monospaced() : .body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
