import CoralCore
import CoralMac
import Foundation

/// Where a no-argument start of the one `coral` binary goes. Only a Launch Services start of
/// the installed bundle opens the window; every other start keeps the terminal commands.
public enum LaunchRoute: Equatable, Sendable {
    case userInterface
    case commandLine
    case testDataFolderDeclined(String)

    /// The installed-bundle facts, separable in tests from a real bundle on disk.
    public static func decide(
        arguments: [String], hasInstalledBundle: Bool, dataDirectory: URL?, runsHere: Bool
    ) -> LaunchRoute {
        guard arguments.isEmpty else { return .commandLine }
        guard runsHere, hasInstalledBundle else { return .commandLine }
        if let dataDirectory {
            return .testDataFolderDeclined(
                "Coral's window does not open for the test data folder at "
                    + "\(DisplayText.clean(dataDirectory.path(percentEncoded: false))). "
                    + "Run coral from the terminal with that folder instead.")
        }
        return .userInterface
    }

    public static func decide(
        arguments: [String], installed: InstalledApp?, runsHere: Bool
    ) -> LaunchRoute {
        decide(
            arguments: arguments, hasInstalledBundle: installed != nil,
            dataDirectory: installed?.dataDirectory, runsHere: runsHere)
    }

    /// The route for this process: its own arguments, bundle and parentage.
    public static func current(
        arguments: [String] = Array(CommandLine.arguments.dropFirst()),
        installed: InstalledApp? = InstalledApp.running(),
        runsHere: Bool = AppRelay.runsHere(replyTo: nil)
    ) -> LaunchRoute {
        decide(arguments: arguments, installed: installed, runsHere: runsHere)
    }
}
