import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hostController: HostWindowController?
    private var isKioskMode: Bool = false
    private var allowAuthorizedTermination: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let launchConfig = HostWindowController.resolveLaunchConfiguration(arguments: args)
        self.isKioskMode = launchConfig.isKioskMode
        setupMainMenu(allowDirectQuit: !launchConfig.isKioskMode)

        let controller = HostWindowController(
            launchConfig: launchConfig,
            onAuthorizeTermination: { [weak self] in
                self?.allowAuthorizedTermination = true
            },
            onKioskModeChanged: { [weak self] enabled in
                self?.isKioskMode = enabled
                self?.setupMainMenu(allowDirectQuit: !enabled)
            }
        )
        self.hostController = controller
        controller.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !isKioskMode || allowAuthorizedTermination {
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !isKioskMode
    }

    func applicationWillTerminate(_ notification: Notification) {
        hostController?.closeLearningTools()
        CastSessionManager.shared.shutdownAll()
    }

    private func setupMainMenu(allowDirectQuit: Bool) {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        if allowDirectQuit {
            #if DEBUG
            let quitTitle = "退出 XiaoyaLauncher（开发模式）"
            #else
            let quitTitle = "退出 XiaoyaLauncher"
            #endif
            appMenu.addItem(
                withTitle: quitTitle,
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
