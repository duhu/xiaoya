import AppKit
import Foundation
import IOKit
import IOKit.hid

// MARK: - Universal Keyboard & External Keypad Shortcut Manager (IOHIDManager + Local NSEvent)

enum QuickKeypadPermissionStatus: Equatable {
    case granted
    case denied
    case unknown

    var isGranted: Bool { self == .granted }
}

enum QuickKeypadCaptureMode: Equatable {
    case inactive
    case exclusiveSeized
    case sharedListen
    case appLocalOnly

    var displayLabel: String {
        switch self {
        case .inactive: return "未启用"
        case .exclusiveSeized: return "外设独占模式（不干扰主键盘）"
        case .sharedListen: return "全键盘共享监听（全局生效）"
        case .appLocalOnly: return "应用内快捷键（授权输入监控可全局生效）"
        }
    }
}

struct QuickKeypadAppOption: Identifiable, Equatable, Hashable {
    let appId: String
    let title: String
    var id: String { appId }
}

@MainActor
final class QuickKeypadManager: ObservableObject {
    @Published private(set) var config: QuickKeypadConfiguration
    @Published private(set) var connectedKeyboards: [QuickKeypadDeviceIdentifier] = []
    @Published private(set) var isBoundDeviceConnected = false
    @Published private(set) var permissionStatus: QuickKeypadPermissionStatus = .unknown
    @Published private(set) var captureMode: QuickKeypadCaptureMode = .inactive
    @Published private(set) var seizeErrorMessage: String?
    @Published private(set) var lastPressedKey: QuickKeypadKeyCode?
    @Published private(set) var isCapturingKey = false
    @Published private(set) var keyCaptureHint: String?

    /// When true (e.g. Parent Control Center open), normal desktop actions are suppressed,
    /// while key capture inside the shortcut configuration sheet still works cleanly.
    var isPausedForParentUI = false

    var onActionDown: ((QuickKeypadAction) -> Void)?
    var onActionUp: ((QuickKeypadAction) -> Void)?

    private var hidManager: IOHIDManager?
    private var openedBoundDevices: [IOHIDDevice] = []
    private var localKeyboardMonitor: Any?
    private var localCaptureMonitor: Any?
    private var lastHIDMatchedActionTime: TimeInterval = 0
    private var lastHIDKeyEventTime: TimeInterval = 0
    private var lastHIDCaptureTime: TimeInterval = 0
    private var pressedHIDUsages: Set<UInt32> = []
    private var pressedShortcutKeys: Set<QuickKeypadKeyCode> = []
    private var activeHoldKey: QuickKeypadKeyCode?
    private var activeHoldAction: QuickKeypadAction?
    private var keyCaptureHandler: ((QuickKeypadKeyCode) -> Void)?
    private var started = false

    init(config: QuickKeypadConfiguration = QuickKeypadConfigStore.load()) {
        self.config = config
    }

    func start() {
        guard !started else {
            refreshPermissionStatus()
            reconfigureBoundDevices()
            return
        }
        started = true
        refreshPermissionStatus()
        startHIDManager()
        reconfigureBoundDevices()
    }

    func stop() {
        started = false
        cancelKeyCapture()
        releaseAllHeldActions()
        closeOpenedBoundDevices()
        removeLocalKeyboardMonitor()
        stopHIDManager()
    }

    func refreshPermissionStatus() {
        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        switch access {
        case kIOHIDAccessTypeGranted:
            permissionStatus = .granted
        case kIOHIDAccessTypeDenied:
            permissionStatus = .denied
        default:
            permissionStatus = .unknown
        }
    }

    func requestInputMonitoringPermission() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        refreshPermissionStatus()
        reconfigureBoundDevices()
    }

    func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Configuration Mutations

    func setEnabled(_ enabled: Bool) {
        guard config.enabled != enabled else { return }
        config.enabled = enabled
        persistAndReconfigure()
    }

    func bindDevice(_ device: QuickKeypadDeviceIdentifier?) {
        config.device = device
        config.enabled = true
        persistAndReconfigure()
    }

    func setCaptureConsumerRoller(_ capture: Bool) {
        guard config.captureConsumerRoller != capture else { return }
        config.captureConsumerRoller = capture
        if capture {
            let existingKeys = Set(config.bindings.map(\.key))
            if !existingKeys.contains(.volumeUp) {
                config.bindings.append(QuickKeypadBinding(key: .volumeUp, action: .focusMinutesUp))
            }
            if !existingKeys.contains(.volumeDown) {
                config.bindings.append(QuickKeypadBinding(key: .volumeDown, action: .focusMinutesDown))
            }
            if !existingKeys.contains(.volumeMute) {
                config.bindings.append(QuickKeypadBinding(key: .volumeMute, action: .toggleFocusTimer))
            }
        } else {
            config.bindings.removeAll { $0.key.isConsumerControl }
        }
        persistAndReconfigure()
    }

    func upsertBinding(id: UUID? = nil, key: QuickKeypadKeyCode, action: QuickKeypadAction) {
        if let id, config.bindings.contains(where: { $0.id == id }) {
            config.bindings.removeAll { $0.id != id && $0.key == key }
            if let updatedIdx = config.bindings.firstIndex(where: { $0.id == id }) {
                config.bindings[updatedIdx].key = key
                config.bindings[updatedIdx].action = action
            }
        } else {
            config.bindings.removeAll { $0.key == key }
            config.bindings.append(QuickKeypadBinding(key: key, action: action))
        }
        QuickKeypadConfigStore.save(config)
    }

    func updateBindingAction(id: UUID, action: QuickKeypadAction) {
        guard let idx = config.bindings.firstIndex(where: { $0.id == id }) else { return }
        config.bindings[idx].action = action
        QuickKeypadConfigStore.save(config)
    }

    func removeBinding(id: UUID) {
        config.bindings.removeAll { $0.id == id }
        QuickKeypadConfigStore.save(config)
    }

    func resetToDefaultUniversalBindings() {
        config.bindings = QuickKeypadConfiguration.defaultUniversalBindings()
        QuickKeypadConfigStore.save(config)
    }

    func resetToDefaultK810Bindings() {
        config.bindings = QuickKeypadConfiguration.defaultK810Bindings(includeRoller: config.captureConsumerRoller)
        QuickKeypadConfigStore.save(config)
    }

    func beginKeyCapture(onCaptured: @escaping (QuickKeypadKeyCode) -> Void) {
        cancelKeyCapture()
        keyCaptureHint = nil
        keyCaptureHandler = onCaptured
        isCapturingKey = true
        installLocalCaptureMonitor()
    }

    func cancelKeyCapture() {
        keyCaptureHandler = nil
        keyCaptureHint = nil
        isCapturingKey = false
        removeLocalCaptureMonitor()
    }

    static func reservedSystemShortcutReason(for key: QuickKeypadKeyCode) -> String? {
        guard key.usagePage == 7, key.modifierFlags == .command else { return nil }
        switch key.usage {
        case 0x14, // ⌘Q
             0x1A, // ⌘W
             0x06, // ⌘C
             0x19, // ⌘V
             0x1B, // ⌘X
             0x04, // ⌘A
             0x1D: // ⌘Z
            return "「\(key.displayLabel)」为系统保留快捷键，无法绑定，请改按其他按键或组合键。"
        default:
            return nil
        }
    }

    func reconfigureSeizeManager() {
        reconfigureBoundDevices()
    }

    private func persistAndReconfigure() {
        QuickKeypadConfigStore.save(config)
        reconfigureBoundDevices()
    }

    // MARK: - Single IOHIDManager (Discovery + Per-Device Open/Listen)

    private func startHIDManager() {
        stopHIDManager()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard,
            ],
            [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_Consumer,
                kIOHIDDeviceUsageKey as String: kHIDUsage_Csmr_ConsumerControl,
            ],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, Self.deviceMatchedCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, Self.deviceRemovedCallback, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        NSLog("[QuickKeypad] IOHIDManagerOpen(discovery) -> 0x%08X", UInt32(bitPattern: openResult))
        if openResult == kIOReturnSuccess {
            hidManager = manager
            refreshConnectedKeyboards()
        } else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            seizeErrorMessage = String(format: "无法初始化 HID 管理器（0x%08X）。", UInt32(bitPattern: openResult))
        }
    }

    private func stopHIDManager() {
        guard let manager = hidManager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = nil
    }

    private func allMatchedDevices() -> [IOHIDDevice] {
        guard let manager = hidManager,
              let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }
        return Array(set)
    }

    private func deviceProperties(_ device: IOHIDDevice) -> (vid: Int, pid: Int, builtIn: Bool, usagePage: Int, usage: Int, name: String) {
        let vid = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let builtIn = (IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? NSNumber)?.boolValue ?? false
        let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? 0
        let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? NSNumber)?.intValue ?? 0
        let rawName = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultName = builtIn ? "Mac 内置键盘" : String(format: "外接键盘 %04X:%04X", vid, pid)
        let name = (rawName?.isEmpty == false) ? rawName! : defaultName
        return (vid, pid, builtIn, usagePage, usage, name)
    }

    private func refreshConnectedKeyboards() {
        let devices = allMatchedDevices()
        var seen = Set<String>()
        var list: [QuickKeypadDeviceIdentifier] = []
        for device in devices {
            let props = deviceProperties(device)
            guard props.usagePage == kHIDPage_GenericDesktop && props.usage == kHIDUsage_GD_Keyboard else { continue }
            guard props.builtIn || (props.vid > 0 && props.pid > 0) else { continue }
            let ident = QuickKeypadDeviceIdentifier(
                vendorID: props.vid,
                productID: props.pid,
                productName: props.name,
                isBuiltIn: props.builtIn
            )
            if seen.insert(ident.id).inserted {
                list.append(ident)
            }
        }
        list.sort { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return !lhs.isBuiltIn }
            return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
        }
        connectedKeyboards = list
        if let bound = config.device {
            isBoundDeviceConnected = list.contains(where: { $0.matches(vendorID: bound.vendorID, productID: bound.productID) })
        } else {
            isBoundDeviceConnected = !list.isEmpty
        }
    }

    private func closeOpenedBoundDevices() {
        for device in openedBoundDevices {
            IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        openedBoundDevices.removeAll()
        captureMode = .inactive
    }

    private func reconfigureBoundDevices() {
        releaseAllHeldActions()
        closeOpenedBoundDevices()
        removeLocalKeyboardMonitor()
        seizeErrorMessage = nil
        refreshPermissionStatus()
        refreshConnectedKeyboards()

        guard started, config.enabled else {
            return
        }

        let isAllKeyboardsMode = (config.device == nil)
        let candidates = allMatchedDevices().filter { device in
            let props = deviceProperties(device)
            let matchesInterface: Bool = {
                if props.usagePage == kHIDPage_GenericDesktop && props.usage == kHIDUsage_GD_Keyboard {
                    return true
                }
                if config.captureConsumerRoller && props.usagePage == kHIDPage_Consumer && props.usage == kHIDUsage_Csmr_ConsumerControl {
                    return true
                }
                return false
            }()
            guard matchesInterface else { return false }

            if let bound = config.device {
                return bound.matches(vendorID: props.vid, productID: props.pid)
            }
            return props.builtIn || (props.vid > 0 && props.pid > 0)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        var anySeized = false
        var anyShared = false
        var lastError: IOReturn = kIOReturnSuccess

        for device in candidates {
            let props = deviceProperties(device)
            // Only attempt exclusive seize when explicitly locked to a dedicated external keypad.
            // In free all-keyboards mode (or built-in keyboard), ALWAYS open in non-seizing shared mode!
            let shouldAttemptSeize = !isAllKeyboardsMode && !props.builtIn
            if shouldAttemptSeize {
                let seizeStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
                if seizeStatus == kIOReturnSuccess {
                    anySeized = true
                    NSLog("[QuickKeypad] Opened %@ (page=%d usage=%d) in EXCLUSIVE SEIZE mode", props.name, props.usagePage, props.usage)
                    IOHIDDeviceRegisterInputValueCallback(device, Self.inputValueCallback, context)
                    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
                    openedBoundDevices.append(device)
                    continue
                }
            }

            let sharedStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            if sharedStatus == kIOReturnSuccess {
                anyShared = true
                IOHIDDeviceRegisterInputValueCallback(device, Self.inputValueCallback, context)
                IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
                openedBoundDevices.append(device)
            } else {
                lastError = sharedStatus
            }
        }

        if !openedBoundDevices.isEmpty {
            permissionStatus = .granted
            seizeErrorMessage = nil
            captureMode = anySeized ? .exclusiveSeized : .sharedListen
            if anyShared {
                installLocalKeyboardMonitor(handleDirectShortcuts: false)
            }
        } else if isAllKeyboardsMode {
            // Even before Input Monitoring is granted, allow in-app shortcuts cleanly via local NSEvent monitor!
            captureMode = .appLocalOnly
            installLocalKeyboardMonitor(handleDirectShortcuts: true)
            if lastError == kIOReturnNotPermitted {
                permissionStatus = .denied
            }
        } else if lastError == kIOReturnNotPermitted {
            permissionStatus = .denied
            seizeErrorMessage = "系统拒绝访问外接键盘（NotPermitted）。请在「隐私与安全性 → 输入监控」勾选小芽后重试。"
        } else if !candidates.isEmpty {
            seizeErrorMessage = String(format: "无法打开外接键盘（IOKit 0x%08X）。", UInt32(bitPattern: lastError))
        }
    }

    // MARK: - Local NSEvent Monitors (In-App Shortcuts & Recording Fallback)

    private func installLocalKeyboardMonitor(handleDirectShortcuts: Bool) {
        removeLocalKeyboardMonitor()
        localKeyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            let now = ProcessInfo.processInfo.systemUptime
            // Suppress macOS system beep right after a HID shortcut recording capture.
            if now - self.lastHIDCaptureTime >= 0 && now - self.lastHIDCaptureTime < 0.08 {
                return nil
            }
            // In shared-listen mode, swallow duplicate NSEvents ONLY right after an actual bound HID shortcut matched.
            if !handleDirectShortcuts {
                let delta = now - self.lastHIDMatchedActionTime
                if delta >= 0 && delta < 0.06 {
                    return nil
                }
                return event
            }
            guard !self.isCapturingKey, !self.isPausedForParentUI, self.config.enabled else {
                return event
            }
            guard let key = self.shortcutKey(from: event) else { return event }
            if event.type == .keyDown {
                if event.isARepeat { return event }
                if self.shouldIgnoreForActiveTextInput(key: key) { return event }
                guard let binding = self.config.bindings.first(where: { $0.key == key }) else { return event }
                self.lastPressedKey = key
                self.triggerBindingDown(binding, key: key)
                return nil
            } else if event.type == .keyUp {
                if let activeKey = self.activeHoldKey, activeKey.usagePage == key.usagePage, activeKey.usage == key.usage {
                    self.releaseHeldActionIfMatching(key: activeKey)
                    return nil
                }
                return event
            }
            return event
        }
    }

    private func removeLocalKeyboardMonitor() {
        if let monitor = localKeyboardMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyboardMonitor = nil
        }
    }

    private func installLocalCaptureMonitor() {
        removeLocalCaptureMonitor()
        localCaptureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isCapturingKey else { return event }
            // If HID already captured this exact keypress a few ms ago, don't double-deliver.
            if ProcessInfo.processInfo.systemUptime - self.lastHIDKeyEventTime < 0.08 {
                return nil
            }
            if event.keyCode == 0x35 && event.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty {
                self.cancelKeyCapture()
                return nil
            }
            guard let key = self.shortcutKey(from: event) else { return nil }
            self.lastPressedKey = key
            if let rejectedReason = Self.reservedSystemShortcutReason(for: key) {
                self.keyCaptureHint = rejectedReason
                return nil
            }
            self.keyCaptureHint = nil
            if let handler = self.keyCaptureHandler {
                self.cancelKeyCapture()
                handler(key)
            }
            return nil
        }
    }

    private func removeLocalCaptureMonitor() {
        if let monitor = localCaptureMonitor {
            NSEvent.removeMonitor(monitor)
            localCaptureMonitor = nil
        }
    }

    private func shortcutKey(from event: NSEvent) -> QuickKeypadKeyCode? {
        guard let usage = QuickKeypadKeyCode.hidUsage(fromMacVirtualKeyCode: event.keyCode) else {
            return nil
        }
        var mods: QuickKeypadModifierFlags = []
        let flags = event.modifierFlags
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option)  { mods.insert(.option) }
        if flags.contains(.shift)   { mods.insert(.shift) }
        if flags.contains(.command) { mods.insert(.command) }
        return QuickKeypadKeyCode(usagePage: 7, usage: usage, modifierFlags: mods)
    }

    private var currentHIDModifierFlags: QuickKeypadModifierFlags {
        var mods: QuickKeypadModifierFlags = []
        if pressedHIDUsages.contains(0xE0) || pressedHIDUsages.contains(0xE4) { mods.insert(.control) }
        if pressedHIDUsages.contains(0xE1) || pressedHIDUsages.contains(0xE5) { mods.insert(.shift) }
        if pressedHIDUsages.contains(0xE2) || pressedHIDUsages.contains(0xE6) { mods.insert(.option) }
        if pressedHIDUsages.contains(0xE3) || pressedHIDUsages.contains(0xE7) { mods.insert(.command) }
        return mods
    }

    private func isModifierUsage(_ usage: UInt32) -> Bool {
        usage >= 0xE0 && usage <= 0xE7
    }

    private func shouldIgnoreForActiveTextInput(key: QuickKeypadKeyCode) -> Bool {
        guard captureMode != .exclusiveSeized else { return false }
        guard key.isBareTypingKey else { return false }
        if captureMode == .sharedListen && !NSApp.isActive {
            return true
        }
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        if responder is NSTextView || responder is NSTextField {
            return true
        }
        if let webViewClass: AnyClass = NSClassFromString("WKWebView") {
            var current: NSResponder? = responder
            while let node = current {
                if node.isKind(of: webViewClass) {
                    return true
                }
                current = node.nextResponder
            }
        }
        return false
    }

    // MARK: - HID Event Dispatch

    private func handleHIDValue(usagePage: UInt32, usage: UInt32, intValue: Int) {
        if usagePage == UInt32(kHIDPage_KeyboardOrKeypad) {
            guard usage >= 0x04, usage <= 0xE7 else { return }
        } else if usagePage == UInt32(kHIDPage_Consumer) {
            guard usage > 0, usage < 0xFFFF else { return }
        } else {
            return
        }

        let isPressed = intValue != 0

        // Track live modifier state so combo shortcuts (e.g. ⌥1, ⌘⇧F) work accurately via HID.
        if usagePage == UInt32(kHIDPage_KeyboardOrKeypad) && isModifierUsage(usage) {
            if isPressed {
                pressedHIDUsages.insert(usage)
            } else {
                pressedHIDUsages.remove(usage)
            }
            return
        }

        let mods = usagePage == UInt32(kHIDPage_KeyboardOrKeypad) ? currentHIDModifierFlags : []
        let key = QuickKeypadKeyCode(usagePage: usagePage, usage: usage, modifierFlags: mods)
        lastHIDKeyEventTime = ProcessInfo.processInfo.systemUptime

        if isPressed {
            guard pressedShortcutKeys.insert(key).inserted else { return }
            lastPressedKey = key

            if let capture = keyCaptureHandler {
                lastHIDCaptureTime = ProcessInfo.processInfo.systemUptime
                if usagePage == UInt32(kHIDPage_KeyboardOrKeypad) && usage == 0x29 && mods.isEmpty {
                    cancelKeyCapture()
                    return
                }
                if let rejectedReason = Self.reservedSystemShortcutReason(for: key) {
                    keyCaptureHint = rejectedReason
                    return
                }
                keyCaptureHint = nil
                cancelKeyCapture()
                capture(key)
                return
            }

            guard !isPausedForParentUI else { return }
            if shouldIgnoreForActiveTextInput(key: key) { return }
            guard let binding = config.bindings.first(where: { $0.key == key }) else { return }
            if captureMode == .sharedListen {
                lastHIDMatchedActionTime = ProcessInfo.processInfo.systemUptime
            }
            triggerBindingDown(binding, key: key)
        } else {
            // Release matching shortcut even if modifier was lifted slightly before the main key.
            let matchingPressed = pressedShortcutKeys.filter { $0.usagePage == usagePage && $0.usage == usage }
            guard !matchingPressed.isEmpty else { return }
            for item in matchingPressed {
                pressedShortcutKeys.remove(item)
            }
            guard !isPausedForParentUI else { return }
            if let holdKey = activeHoldKey, holdKey.usagePage == usagePage, holdKey.usage == usage {
                if captureMode == .sharedListen {
                    lastHIDMatchedActionTime = ProcessInfo.processInfo.systemUptime
                }
                releaseHeldActionIfMatching(key: holdKey)
            }
        }
    }

    private func triggerBindingDown(_ binding: QuickKeypadBinding, key: QuickKeypadKeyCode) {
        if binding.action.isHoldAction {
            activeHoldKey = key
            activeHoldAction = binding.action
        }
        onActionDown?(binding.action)
    }

    private func releaseHeldActionIfMatching(key: QuickKeypadKeyCode) {
        guard let heldAction = activeHoldAction, activeHoldKey == key else { return }
        activeHoldKey = nil
        activeHoldAction = nil
        onActionUp?(heldAction)
    }

    private func releaseAllHeldActions() {
        pressedHIDUsages.removeAll()
        pressedShortcutKeys.removeAll()
        activeHoldKey = nil
        if let held = activeHoldAction {
            activeHoldAction = nil
            onActionUp?(held)
        }
    }

    // MARK: - Static IOKit C Callbacks (Run on Main RunLoop)

    private static let deviceMatchedCallback: IOHIDDeviceCallback = { context, _, _, _ in
        guard let context else { return }
        let manager = Unmanaged<QuickKeypadManager>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated {
            manager.refreshConnectedKeyboards()
            if manager.started, manager.config.enabled {
                manager.reconfigureBoundDevices()
            }
        }
    }

    private static let deviceRemovedCallback: IOHIDDeviceCallback = { context, _, _, _ in
        guard let context else { return }
        let manager = Unmanaged<QuickKeypadManager>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated {
            manager.releaseAllHeldActions()
            manager.reconfigureBoundDevices()
        }
    }

    private static let inputValueCallback: IOHIDValueCallback = { context, _, _, value in
        guard let context else { return }
        let element = IOHIDValueGetElement(value)
        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let intValue = IOHIDValueGetIntegerValue(value)
        let manager = Unmanaged<QuickKeypadManager>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated {
            manager.handleHIDValue(usagePage: usagePage, usage: usage, intValue: intValue)
        }
    }
}
