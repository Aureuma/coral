import CoralCore
import CoralMac
import CoralTestSupport
import Foundation
import Testing

@testable import CoralUI

private func presentation(
    running: String = "0.3.27", installed: String? = "0.3.27", homebrew: String? = "0.3.27"
) -> HelpPresentation {
    HelpPresentation.make(running: running, installed: installed, homebrew: homebrew)
}

@Suite struct HelpPresentationTests {
    @Test("matching versions show no warning and their own words")
    func matching() {
        let value = presentation()
        #expect(value.warnings.isEmpty)
        #expect(value.installedWord == "0.3.27")
        #expect(value.homebrewWord == "0.3.27")
    }

    @Test("an older installed app warns with both versions named")
    func installedMismatch() {
        let value = presentation(installed: "0.3.20")
        #expect(value.warnings.count == 1)
        #expect(value.warnings.first?.contains("0.3.20") == true)
        #expect(value.warnings.first?.contains("0.3.27") == true)
        #expect(value.warnings.first?.contains("steps below") == true)
    }

    @Test("a differing Homebrew command warns separately")
    func homebrewMismatch() {
        let value = presentation(homebrew: "0.3.0")
        #expect(value.warnings.count == 1)
        #expect(value.warnings.first?.contains("Homebrew command is 0.3.0") == true)
        #expect(presentation(installed: "0.3.20", homebrew: "0.3.0").warnings.count == 2)
    }

    @Test("a missing Homebrew copy has its own sentence and is no mismatch by itself")
    func homebrewMissing() {
        let value = presentation(homebrew: nil)
        #expect(value.homebrewWord == "Homebrew copy not found.")
        #expect(value.warnings.isEmpty)
    }

    @Test("a missing installed app reads Not found without a mismatch line")
    func installedMissing() {
        let value = presentation(installed: nil)
        #expect(value.installedWord == "Not found")
        #expect(value.warnings.isEmpty)
    }

    @Test("update steps and help links stay exactly as planned")
    func constants() {
        #expect(HelpPresentation.updateCommands == ["brew update", "brew upgrade coral", "coral install"])
        #expect(HelpPresentation.updateExplanation.contains("Brew updates the coral command alone"))
        #expect(HelpPresentation.helpLinks.count == 5)
        #expect(HelpPresentation.helpLinks[0].url.contains("docs/setup.md#updating"))
        #expect(HelpPresentation.helpLinks[3].url.contains("SECURITY.md"))
        #expect(HelpPresentation.helpLinks[4].url.hasSuffix("/releases"))
    }
}

private final class FakeHelpClient: HelpReading, @unchecked Sendable {
    private let state: Locked<HelpSnapshot>

    init(snapshot: HelpSnapshot) { state = Locked(snapshot) }

    func snapshot() async throws -> HelpSnapshot { state.value }
}

@Suite @MainActor struct HelpStoreTests {
    @Test("refresh stores the three versions")
    func refreshStores() async {
        let snapshot = HelpSnapshot(running: "0.3.27", installed: "0.3.20", homebrew: nil)
        let store = CoralStore(helpClient: FakeHelpClient(snapshot: snapshot))
        await store.refreshHelp()
        #expect(store.help?.installed == "0.3.20")
        #expect(store.help?.homebrew == nil)
    }
}
