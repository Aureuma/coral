import CoralUI
import Foundation

@main
@MainActor
enum CoralMain {
    static func main() async {
        switch LaunchRoute.current() {
        case .userInterface:
            CoralApp.main()
        case .commandLine:
            await Coral.main()
        case .testDataFolderDeclined(let message):
            FileHandle.standardError.write(Data((message + "\n").utf8))
            Foundation.exit(1)
        }
    }
}
