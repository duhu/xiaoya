import AppKit
import Foundation
import IOKit
import IOKit.hid

// MARK: - Exclusive USB HID Quick Keypad Manager (IOHIDManager)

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

    var displayLabel: String {
        switch self {
        case .inactive: return "未激活"
        case .exclusiveSeized: return "独占捕获模式（不干扰主键盘）"
        case .sharedListen: return "共享监听模式（兼容驱动回退）"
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

    /// When true (e.g. Parent PIN prompt or Parent Control Center open), normal desktop actions are suppressed,
    /// while key capture inside the keypad configuration sheet still works cleanly.
    var isPausedForParentUI = false

    var onActionDown: ((QuickKeypadAction) -> Void)?
    var onActionUp: ((QuickKeypadAction) -> Void)?

    private var hidManager: IOHIDManager?
    private var openedBoundDevices: [IOHIDDevice] = []
    private var localSwallowMonitor: Any?
    private var lastSharedHIDEventTime: TimeInterval = 0
    private var pressedKeys: Set<QuickKeypadKeyCode> = []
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
        releaseAllHeldActions()
        closeOpenedBoundDevices()
        removeLocalSwallowMonitor()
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
        if device != nil {
            config.enabled = true
        }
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

    func resetToDefaultK810Bindings() {
        config.bindings = QuickKeypadConfiguration.defaultK810Bindings(includeRoller: config.captureConsumerRoller)
        QuickKeypadConfigStore.save(config)
    }

    func beginKeyCapture(onCaptured: @escaping (QuickKeypadKeyCode) -> Void) {
        keyCaptureHandler = onCaptured
        isCapturingKey = true
    }

    func cancelKeyCapture() {
        keyCaptureHandler = nil
        isCapturingKey = false
    }

    func reconfigureSeizeManager() {
        reconfigureBoundDevices()
    }

    private func persistAndReconfigure() {
        QuickKeypadConfigStore.save(config)
        reconfigureBoundDevices()
    }

    // MARK: - Single IOHIDManager (Discovery + Per-Device Open/Seize)

    private func startHIDManager() {
        stopHIDManager()
        // Always create IOHIDManager with kIOHIDOptionsTypeNone; open/seize ONLY the single bound device individually.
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
        let name = (rawName?.isEmpty == false) ? rawName! : String(format: "USB 键盘 %04X:%04X", vid, pid)
        return (vid, pid, builtIn, usagePage, usage, name)
    }

    private func refreshConnectedKeyboards() {
        let devices = allMatchedDevices()
        var seen = Set<String>()
        var list: [QuickKeypadDeviceIdentifier] = []
        for device in devices {
            let props = deviceProperties(device)
            guard !props.builtIn, props.vid > 0, props.pid > 0 else { continue }
            // Only list devices that expose a Keyboard interface
            guard props.usagePage == kHIDPage_GenericDesktop && props.usage == kHIDUsage_GD_Keyboard else { continue }
            let ident = QuickKeypadDeviceIdentifier(vendorID: props.vid, productID: props.pid, productName: props.name)
            if seen.insert(ident.id).inserted {
                list.append(ident)
            }
        }
        list.sort { lhs, rhs in
            let lhsUSB = lhs.vendorID == 0x30FA || lhs.productName.localizedCaseInsensitiveContains("USB Keyboard")
            let rhsUSB = rhs.vendorID == 0x30FA || rhs.productName.localizedCaseInsensitiveContains("USB Keyboard")
            if lhsUSB != rhsUSB { return lhsUSB }
            return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
        }
        connectedKeyboards = list
        if let bound = config.device {
            isBoundDeviceConnected = list.contains(where: { $0.matches(vendorID: bound.vendorID, productID: bound.productID) })
        } else {
            isBoundDeviceConnected = false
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
        removeLocalSwallowMonitor()
        seizeErrorMessage = nil
        refreshPermissionStatus()
        refreshConnectedKeyboards()

        guard started, config.enabled, let bound = config.device else {
            return
        }

        let candidates = allMatchedDevices().filter { device in
            let props = deviceProperties(device)
            guard !props.builtIn, bound.matches(vendorID: props.vid, productID: props.pid) else { return false }
            if props.usagePage == kHIDPage_GenericDesktop && props.usage == kHIDUsage_GD_Keyboard {
                return true
            }
            if config.captureConsumerRoller && props.usagePage == kHIDPage_Consumer && props.usage == kHIDUsage_Csmr_ConsumerControl {
                return true
            }
            return false
        }

        guard !candidates.isEmpty else {
            return
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        var anySeized = false
        var anyShared = false
        var lastError: IOReturn = kIOReturnSuccess

        for device in candidates {
            let props = deviceProperties(device)
            let seizeStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            if seizeStatus == kIOReturnSuccess {
                anySeized = true
                NSLog("[QuickKeypad] Opened %@ (page=%d usage=%d) in EXCLUSIVE SEIZE mode", props.name, props.usagePage, props.usage)
            } else {
                NSLog("[QuickKeypad] Seize failed for %@ (page=%d usage=%d): 0x%08X — falling back to shared listen",
                      props.name, props.usagePage, props.usage, UInt32(bitPattern: seizeStatus))
                let sharedStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
                if sharedStatus == kIOReturnSuccess {
                    anyShared = true
                    NSLog("[QuickKeypad] Opened %@ (page=%d usage=%d) in SHARED LISTEN mode", props.name, props.usagePage, props.usage)
                } else {
                    lastError = sharedStatus
                    NSLog("[QuickKeypad] Shared open also failed for %@: 0x%08X", props.name, UInt32(bitPattern: sharedStatus))
                    continue
                }
            }
            IOHIDDeviceRegisterInputValueCallback(device, Self.inputValueCallback, context)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            openedBoundDevices.append(device)
        }

        if !openedBoundDevices.isEmpty {
            permissionStatus = .granted
            seizeErrorMessage = nil
            captureMode = anySeized ? .exclusiveSeized : .sharedListen
            if anyShared {
                installLocalSwallowMonitor()
            }
        } else if lastError == kIOReturnNotPermitted {
            permissionStatus = .denied
            seizeErrorMessage = "系统拒绝访问小键盘（NotPermitted）。请确认「隐私与安全性 → 输入监控」已勾选当前 XiaoyaLauncher（若刚重编译过，请将开关关闭再重新打开一次），然后重启小芽。"
        } else {
            seizeErrorMessage = String(format: "无法打开小键盘（IOKit 0x%08X）。", UInt32(bitPattern: lastError))
        }
    }

    private func installLocalSwallowMonitor() {
        removeLocalSwallowMonitor()
        localSwallowMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            // In shared-listen fallback mode, swallow duplicate NSEvents arriving right after a bound HID key press.
            let delta = ProcessInfo.processInfo.systemUptime - self.lastSharedHIDEventTime
            if delta >= 0 && delta < 0.06 {
                return nil
            }
            return event
        }
    }

    private func removeLocalSwallowMonitor() {
        if let monitor = localSwallowMonitor {
            NSEvent.removeMonitor(monitor)
            localSwallowMonitor = nil
        }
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

        if captureMode == .sharedListen {
            lastSharedHIDEventTime = ProcessInfo.processInfo.systemUptime
        }

        let key = QuickKeypadKeyCode(usagePage: usagePage, usage: usage)
        let isPressed = intValue != 0
        NSLog("[QuickKeypad] HID event page=%u usage=0x%02X (%@) pressed=%d", usagePage, usage, key.displayLabel, isPressed ? 1 : 0)

        if isPressed {
            guard pressedKeys.insert(key).inserted else { return }
            lastPressedKey = key

            if let capture = keyCaptureHandler {
                keyCaptureHandler = nil
                isCapturingKey = false
                capture(key)
                return
            }

            guard !isPausedForParentUI else { return }
            guard let binding = config.bindings.first(where: { $0.key == key }) else { return }
            if binding.action.isHoldAction {
                activeHoldAction = binding.action
            }
            onActionDown?(binding.action)
        } else {
            guard pressedKeys.remove(key) != nil else { return }
            guard !isPausedForParentUI else { return }
            guard let binding = config.bindings.first(where: { $0.key == key }) else { return }
            if binding.action.isHoldAction, activeHoldAction == binding.action {
                activeHoldAction = nil
                onActionUp?(binding.action)
            }
        }
    }

    private func releaseAllHeldActions() {
        pressedKeys.removeAll()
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
            if manager.started, manager.config.enabled, manager.config.device != nil, manager.openedBoundDevices.isEmpty {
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
