import AppKit

@main
enum XiaoyaLauncherMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        #if DEBUG
        if CommandLine.arguments.contains("--reading-preview") {
            let preview = ReadingPreviewDelegate()
            app.delegate = preview
            withExtendedLifetime(preview) { app.run() }
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
