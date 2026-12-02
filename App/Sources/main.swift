import Foundation
import XiaoyaCore

@main
struct XiaoyaLauncherBootstrap {
    static func main() {
        let mode = CommandLine.arguments.contains("--kiosk") ? "kiosk" : "dev"
        print("XiaoyaLauncher M0 bootstrap (\(mode)) - core version \(XiaoyaCoreInfo.contractVersion)")
    }
}
