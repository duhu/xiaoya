import Darwin
import Foundation
import XiaoyaCore
import XiaoyaPlatform

@main
enum XiaoyaSupervisorMain {
    static func main() {
        let appURL = ProcessLauncher.resolveEnclosingAppURL()
        let maintenanceURL: URL
        do {
            maintenanceURL = try MaintenanceStateFileStore.defaultURL()
        } catch {
            NSLog("[XiaoyaSupervisor] Fatal: cannot create Application Support directory: %@", error.localizedDescription)
            exit(1)
        }

        let teamId = ProcessInfo.processInfo.environment["XIAOYA_REQUIRED_TEAM_ID"]
        let engine = SupervisorEngine(
            appBundleURL: appURL,
            maintenanceStore: MaintenanceStateFileStore(fileURL: maintenanceURL),
            requiredTeamId: teamId
        )

        signal(SIGTERM, SIG_IGN)
        let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigtermSource.setEventHandler {
            engine.stop()
            exit(0)
        }
        sigtermSource.resume()

        engine.start()
        NSLog("[XiaoyaSupervisor] Running for app=%@ session=%u", appURL.path, GuiSessionIdentifier.currentSessionId())
        RunLoop.main.run()
    }
}
