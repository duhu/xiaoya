import AppKit
import XiaoyaCore

/// Borderless window capable of becoming key/main in Kiosk mode without using `.screenSaver` level
/// so Chinese IMK input candidate panels and system TCC permission prompts remain visible.
final class KioskWindow: NSWindow {
    var onInteraction: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown:
            onInteraction?(event)
        default:
            break
        }
        super.sendEvent(event)
    }
}

@MainActor
final class KioskController {
    private(set) var isKioskMode: Bool
    private weak var primaryWindow: NSWindow?
    private var savedPresentationOptions: NSApplication.PresentationOptions?
    private var secondaryShieldWindows: [NSWindow] = []
    private var isSessionActive: Bool = true
    private var isScreenLocked: Bool = false

    private let onSuspend: @MainActor (SuspendReason) -> Void
    private let onResume: @MainActor () -> Void
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []

    var canRestoreForeground: Bool { isSessionActive && !isScreenLocked }

    init(
        isKioskMode: Bool,
        primaryWindow: NSWindow,
        onSuspend: @escaping @MainActor (SuspendReason) -> Void,
        onResume: @escaping @MainActor () -> Void
    ) {
        self.isKioskMode = isKioskMode
        self.primaryWindow = primaryWindow
        self.onSuspend = onSuspend
        self.onResume = onResume
    }

    func activate() {
        registerObservers()
        guard isKioskMode else { return }
        if savedPresentationOptions == nil {
            savedPresentationOptions = NSApp.presentationOptions
        }
        applyKioskPresentation()
        relayoutScreens()
    }

    func deactivateAndRestore() {
        unregisterObservers()
        teardownSecondaryShields()
        if let savedPresentationOptions {
            NSApp.presentationOptions = savedPresentationOptions
            self.savedPresentationOptions = nil
        }
    }

    func setKioskMode(_ enabled: Bool) {
        guard isKioskMode != enabled else { return }
        isKioskMode = enabled
        if enabled {
            if savedPresentationOptions == nil {
                savedPresentationOptions = NSApp.presentationOptions
            }
            if let primaryWindow {
                primaryWindow.styleMask = [.borderless]
                primaryWindow.title = "XiaoyaLauncher"
            }
            applyKioskPresentation()
            relayoutScreens()
        } else {
            teardownSecondaryShields()
            if let savedPresentationOptions {
                NSApp.presentationOptions = savedPresentationOptions
                self.savedPresentationOptions = nil
            }
            if let primaryWindow {
                primaryWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable]
                primaryWindow.title = "XiaoyaLauncher"
                primaryWindow.setFrame(NSRect(x: 120, y: 120, width: 1180, height: 760), display: true)
                primaryWindow.center()
                primaryWindow.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func applyKioskPresentation() {
        guard isKioskMode, isSessionActive, !isScreenLocked else { return }
        // Legal AppKit presentationOptions combination (no Space-creating fullScreen).
        NSApp.presentationOptions = [
            .hideDock,
            .hideMenuBar,
            .disableProcessSwitching,
            .disableForceQuit,
            .disableHideApplication
        ]
    }

    private func relayoutScreens() {
        guard isKioskMode, let primaryWindow else { return }
        let screens = NSScreen.screens
        guard let mainScreen = screens.first else { return }

        // Keep normal window level so IMK Chinese candidate bar & TCC dialogs stay above our window.
        primaryWindow.level = .normal
        primaryWindow.setFrame(mainScreen.frame, display: true)
        primaryWindow.makeKeyAndOrderFront(nil)

        teardownSecondaryShields()
        if screens.count > 1 {
            for extraScreen in screens.dropFirst() {
                let shield = NSWindow(
                    contentRect: extraScreen.frame,
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                shield.level = .normal
                shield.collectionBehavior = [.fullScreenNone]
                shield.backgroundColor = NSColor(calibratedRed: 0.94, green: 0.93, blue: 0.90, alpha: 1)

                let note = NSTextField(labelWithString: "小芽学习模式 · 请在主屏幕专注学习")
                note.font = .systemFont(ofSize: 20, weight: .medium)
                note.textColor = .secondaryLabelColor
                note.translatesAutoresizingMaskIntoConstraints = false
                let host = NSView(frame: extraScreen.frame)
                host.addSubview(note)
                NSLayoutConstraint.activate([
                    note.centerXAnchor.constraint(equalTo: host.centerXAnchor),
                    note.centerYAnchor.constraint(equalTo: host.centerYAnchor)
                ])
                shield.contentView = host
                shield.orderFront(nil)
                secondaryShieldWindows.append(shield)
            }
        }
    }

    private func teardownSecondaryShields() {
        for win in secondaryShieldWindows {
            win.orderOut(nil)
        }
        secondaryShieldWindows.removeAll()
    }

    private func registerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.onSuspend(.systemSleep)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.isSessionActive && !self.isScreenLocked {
                        self.applyKioskPresentation()
                        self.relayoutScreens()
                        self.onResume()
                    }
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isSessionActive = false
                    self.onSuspend(.sessionResignedActive)
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isSessionActive = true
                    if !self.isScreenLocked {
                        self.applyKioskPresentation()
                        self.relayoutScreens()
                        self.onResume()
                    }
                }
            }
        )

        let nc = NotificationCenter.default
        appObservers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.relayoutScreens()
                }
            }
        )
        appObservers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.isSessionActive && !self.isScreenLocked {
                        self.applyKioskPresentation()
                    }
                }
            }
        )

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(handleScreenLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(handleScreenUnlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    private func unregisterObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers { wsCenter.removeObserver(token) }
        workspaceObservers.removeAll()

        let nc = NotificationCenter.default
        for token in appObservers { nc.removeObserver(token) }
        appObservers.removeAll()

        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func handleScreenLocked() {
        isScreenLocked = true
        onSuspend(.screenLocked)
    }

    @objc private func handleScreenUnlocked() {
        isScreenLocked = false
        if isSessionActive {
            applyKioskPresentation()
            relayoutScreens()
            onResume()
        }
    }
}
