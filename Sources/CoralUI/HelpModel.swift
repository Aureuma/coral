import CoralCore
import CoralMac
import Foundation

/// The three versions Updates & Help shows separately, and what differs between them.
/// A missing Homebrew copy is its own sentence, never a mismatch on its own.
public struct HelpPresentation: Equatable, Sendable {
    public var running: String
    public var installed: String?
    public var homebrew: String?

    public init(running: String, installed: String?, homebrew: String?) {
        self.running = running
        self.installed = installed
        self.homebrew = homebrew
    }

    public var installedWord: String { installed ?? "Not found" }
    public var homebrewWord: String { homebrew ?? "Homebrew copy not found." }

    /// One line per real mismatch between the running window and an available copy.
    public var warnings: [String] {
        var lines: [String] = []
        if let installed, installed != running {
            lines.append(
                "The installed app is \(DisplayText.clean(installed)) and this window is "
                    + "\(DisplayText.clean(running)). Quit and reinstall with the steps below.")
        }
        if let homebrew, homebrew != running {
            lines.append(
                "The Homebrew command is \(DisplayText.clean(homebrew)) and this window is "
                    + "\(DisplayText.clean(running)). Update it with the steps below.")
        }
        return lines
    }

    public static func make(running: String, installed: String?, homebrew: String?) -> HelpPresentation {
        HelpPresentation(running: running, installed: installed, homebrew: homebrew)
    }

    /// The two-step update, in order: brew first, then install from that command.
    public static let updateCommands = ["brew update", "brew upgrade coral", "coral install"]

    public static let updateExplanation =
        "Brew updates the coral command alone. The app in this window is updated by running "
        + "coral install from that command, then reopening Coral. Coral never checks for "
        + "updates by itself: there is no automatic check and no polling here."

    /// Guide and release links, title first, address always shown copyable beside each.
    public static let helpLinks: [(title: String, url: String)] = [
        (
            "Backup and update",
            "https://github.com/Aureuma/coral/blob/main/docs/setup.md#updating"
        ),
        ("Policy guide", "https://github.com/Aureuma/coral/blob/main/docs/policy.md"),
        ("Setup guide", "https://github.com/Aureuma/coral/blob/main/docs/setup.md"),
        ("Security", "https://github.com/Aureuma/coral/blob/main/SECURITY.md"),
        ("Releases", "https://github.com/Aureuma/coral/releases"),
    ]
}
