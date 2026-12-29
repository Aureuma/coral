import CoralCore
import SwiftUI

/// Settings: only the window's own preference. Policy, judge and permission settings are
/// never duplicated here; the buttons go to the sections that own them.
public struct CoralSettingsView: View {
    @Bindable var store: CoralStore
    @AppStorage(CoralStore.startOnLastSectionKey) private var startOnLastSection = false
    @Environment(\.openWindow) private var openWindow

    public init(store: CoralStore) {
        self.store = store
    }

    public var body: some View {
        Form {
            Section("General") {
                Toggle("Start on last section", isOn: $startOnLastSection)
            }
            Section("Sections") {
                Button("Open Judge") { open(.judge) }
                    .buttonStyle(.glass)
                Button("Open Permissions & Health") { open(.health) }
                    .buttonStyle(.glass)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 240)
    }

    private func open(_ section: CoralSection) {
        store.section = section
        openWindow(id: "coral")
    }
}

/// About Coral: the installed brand mark and the one version source.
public struct CoralAboutView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: BrandMark.nsImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityLabel("Coral icon")
            Text("Coral")
                .font(.title)
            Text("Answers LuLu alerts, following your policy.")
                .foregroundStyle(.secondary)
            Text("Version \(CoralVersion.current)")
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 340, height: 300)
    }
}
