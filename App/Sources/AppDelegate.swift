import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hostController: HostWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let isKioskMode = args.contains("--kiosk")
        let isSupervised = args.contains("--supervised")
        let isRecoveryMode = args.contains("--recovery")
        setupMainMenu(allowDirectQuit: !isKioskMode)

        let controller = HostWindowController(
            isKioskMode: isKioskMode,
            isSupervised: isSupervised,
            startInRecoveryMode: isRecoveryMode
        )
        self.hostController = controller
        controller.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func setupMainMenu(allowDirectQuit: Bool) {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        if allowDirectQuit {
            appMenu.addItem(
                withTitle: "退出 XiaoyaLauncher（开发模式）",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        }
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }
}
