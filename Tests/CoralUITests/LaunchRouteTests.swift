import Foundation
import Testing

@testable import CoralUI

@Suite struct LaunchRouteTests {
    private let testFolder = URL(filePath: "/tmp/coral-test-data")

    @Test("any argument keeps the command line, even from the installed bundle")
    func argumentsAreCommandLine() {
        #expect(
            LaunchRoute.decide(
                arguments: ["listen", "check"], hasInstalledBundle: true, dataDirectory: nil,
                runsHere: true) == .commandLine)
        #expect(
            LaunchRoute.decide(
                arguments: ["--reply-to", "/tmp/reply.json"], hasInstalledBundle: true,
                dataDirectory: testFolder, runsHere: true) == .commandLine)
    }

    @Test("a bare terminal start is the command line, with or without a bundle")
    func terminalStartIsCommandLine() {
        #expect(
            LaunchRoute.decide(
                arguments: [], hasInstalledBundle: false, dataDirectory: nil, runsHere: false)
                == .commandLine)
        #expect(
            LaunchRoute.decide(
                arguments: [], hasInstalledBundle: true, dataDirectory: nil, runsHere: false)
                == .commandLine)
        #expect(
            LaunchRoute.decide(
                arguments: [], hasInstalledBundle: false, dataDirectory: nil, runsHere: true)
                == .commandLine)
    }

    @Test("a no-argument Launch Services start of the installed bundle opens the window")
    func launchServicesStartOpensWindow() {
        #expect(
            LaunchRoute.decide(
                arguments: [], hasInstalledBundle: true, dataDirectory: nil, runsHere: true)
                == .userInterface)
    }

    @Test("a test data folder bundle declines the window and names the terminal instead")
    func testDataFolderIsDeclined() {
        let route = LaunchRoute.decide(
            arguments: [], hasInstalledBundle: true, dataDirectory: testFolder, runsHere: true)

        guard case .testDataFolderDeclined(let message) = route else {
            Issue.record("expected a decline, got \(route)")
            return
        }
        #expect(message.contains("/tmp/coral-test-data"))
        #expect(message.contains("terminal"))
    }
}
