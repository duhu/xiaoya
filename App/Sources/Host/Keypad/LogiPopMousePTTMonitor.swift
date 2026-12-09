import AppKit
import Combine
import Foundation
import IOKit
import IOKit.hid
import OSLog

private final class HIDReportBufferBox: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<UInt8>
    let capacity: Int

    init(capacity: Int = 64) {
        self.capacity = capacity
        let ptr = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        ptr.initialize(repeating: 0, count: capacity)
        self.pointer = ptr
    }

    deinit {
        pointer.deinitialize(count: capacity)
        pointer.deallocate()
    }
}

private final class POPMouseDeviceSlot {
    let device: IOHIDDevice
    let bufferBox = HIDReportBufferBox(capacity: 64)
    var reprogFeatureIndex: UInt8?

    init(device: IOHIDDevice) {
        self.device = device
    }
}

/// Native Logitech HID++ 2.0 hardware voice-button monitor for **Logi POP Mouse** (`VID 0x046D`, `PID 0xB030`).
///
/// Diverts ONLY the top custom/emoji button behind the scroll wheel (`CID 0x0108`, `REPROG_CONTROLS_V4` `0x1B04`)
/// while a Xiaoya OS application (`XiaoyaLauncher` or `XiaoyaExamCrop`) is active:
/// - Zero third-party software required (no Logi Options+ needed)
/// - Zero interference with other mice (e.g. MX Master 4) or left/right/scroll clicks
/// - Tracks multiple HID collections/interfaces safely without overwriting the HID++ channel
/// - Automatically re-applies divert on Bluetooth sleep/wake/reconnect & restores factory behavior on blur/quit
@MainActor
final class LogiPopMousePTTMonitor: ObservableObject {
    nonisolated static let logitechVendorID: Int = 0x046D
    nonisolated static let popMouseProductID: Int = 0xB030
    nonisolated static let topCustomButtonCID: UInt16 = 0x0108
    nonisolated static let reprogControlsV4FeatureID: UInt16 = 0x1B04

    private nonisolated static let hidppLongReportID: UInt8 = 0x11
    private nonisolated static let bleDeviceIndex: UInt8 = 0xFF
    private nonisolated static let softwareID: UInt8 = 0x0A
    private nonisolated static let examCropBundleId = "cn.pang.xiaoya.exam-crop"
    private nonisolated static let enabledDefaultsKey = "xiaoya.hardware.logiPopMouse.pttEnabled"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var hasInputMonitoringPermission: Bool = false
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var isReady: Bool = false
    @Published private(set) var isTopButtonPressed: Bool = false
    @Published private(set) var lastTestPressedAt: Date?
    @Published private(set) var lastErrorMessage: String?

    var onButtonDown: (() -> Void)?
    var onButtonUp: (() -> Void)?
    var onButtonCancel: (() -> Void)?

    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "logi-pop-ptt")
    private nonisolated(unsafe) var hidManager: IOHIDManager?
    private var slots: [ObjectIdentifier: POPMouseDeviceSlot] = [:]
    private var activeSlotId: ObjectIdentifier?
    private var isButtonHeld = false
    private var isXiaoyaOSActive = false
    private var needsRedivertOnNextActivity = false
    private var needsUndivertOnNextActivity = false
    private var needsHIDOpenRetry = false
    private var lastRetryAt: TimeInterval = 0
    private var workspaceActivateObserver: NSObjectProtocol?
    private var workspaceWakeObserver: NSObjectProtocol?
    private var started = false

    init() {
        if UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey)
        }
        self.hasInputMonitoringPermission = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    deinit {
        if let mgr = hidManager {
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    func start() {
        guard !started else {
            refreshStatus()
            return
        }
        started = true
        isXiaoyaOSActive = Self.isXiaoyaApp(NSWorkspace.shared.frontmostApplication)
        installWorkspaceObservers()
        refreshPermissionStatus()
        if isEnabled {
            startHIDManager()
        }
        syncPublishedDeviceState()
    }

    func stop() {
        guard started else { return }
        started = false
        teardownHIDSession()
        if let obs = workspaceActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceActivateObserver = nil
        }
        if let obs = workspaceWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceWakeObserver = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledDefaultsKey)
        guard started else { return }
        if enabled {
            refreshStatus()
        } else {
            teardownHIDSession()
        }
    }

    func refreshStatus() {
        refreshPermissionStatus()
        guard started, isEnabled else {
            syncPublishedDeviceState()
            return
        }
        if hidManager == nil {
            startHIDManager()
        } else if !slots.isEmpty, let slot = currentActiveSlot(), slot.reprogFeatureIndex == nil {
            configureSlotForXiaoyaOS(slot)
        }
        syncPublishedDeviceState()
    }

    func requestInputMonitoringPermission() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        refreshStatus()
    }

    func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshPermissionStatus() {
        hasInputMonitoringPermission = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        if hasInputMonitoringPermission && lastErrorMessage != nil && hidManager != nil {
            lastErrorMessage = nil
        }
    }

    private func syncPublishedDeviceState() {
        isConnected = !slots.isEmpty
        if let slot = currentActiveSlot(), slot.reprogFeatureIndex != nil {
            isReady = isEnabled && hasInputMonitoringPermission
        } else {
            isReady = false
        }
    }

    private func teardownHIDSession() {
        if isButtonHeld {
            isButtonHeld = false
            isTopButtonPressed = false
            onButtonCancel?()
        } else {
            isTopButtonPressed = false
        }
        for slot in slots.values {
            if let idx = slot.reprogFeatureIndex {
                _ = setTopButtonDiverted(false, featureIndex: idx, on: slot.device)
            }
            unregisterInputReport(for: slot)
        }
        slots.removeAll()
        activeSlotId = nil
        needsRedivertOnNextActivity = false
        needsUndivertOnNextActivity = false
        needsHIDOpenRetry = false
        lastErrorMessage = nil
        if let mgr = hidManager {
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
        syncPublishedDeviceState()
    }

    // MARK: - Pure HID++ 2.0 Packet Helpers (Unit-Testable)

    /// Parses `REPROG_CONTROLS_V4` diverted button notifications (`reportID 0x11`, event 0, swID 0).
    nonisolated static func parseDivertedButtons(
        report: [UInt8],
        featureIndex: UInt8
    ) -> [UInt16]? {
        guard report.count >= 6,
              report[0] == hidppLongReportID,
              report[2] == featureIndex,
              report[3] == 0x00 else {
            return nil
        }
        var cids: [UInt16] = []
        var offset = 4
        while offset + 1 < min(report.count, 12) {
            let cid = (UInt16(report[offset]) << 8) | UInt16(report[offset + 1])
            if cid == 0 { break }
            cids.append(cid)
            offset += 2
        }
        return cids
    }

    /// Parses an `IRoot.getFeature(0x1B04)` response and returns the discovered feature index (non-zero).
    nonisolated static func parseRootFeatureIndex(report: [UInt8]) -> UInt8? {
        guard report.count >= 5,
              report[0] == hidppLongReportID,
              report[2] == 0x00,
              (report[3] >> 4) == 0x00,
              (report[3] & 0x0F) == softwareID,
              report[4] != 0 else {
            return nil
        }
        return report[4]
    }

    // MARK: - Workspace Activation & Sleep/Wake Sync

    private static func isXiaoyaApp(_ app: NSRunningApplication?) -> Bool {
        guard let bid = app?.bundleIdentifier else { return false }
        return bid == Bundle.main.bundleIdentifier || bid == examCropBundleId
    }

    private func installWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        workspaceActivateObserver = nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.handleActiveApplicationChanged(app)
            }
        }
        workspaceWakeObserver = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.started, self.isEnabled else { return }
                if self.isXiaoyaOSActive {
                    self.needsRedivertOnNextActivity = true
                    if let slot = self.currentActiveSlot() {
                        self.configureSlotForXiaoyaOS(slot)
                    }
                }
            }
        }
    }

    private func handleActiveApplicationChanged(_ app: NSRunningApplication?) {
        let nowXiaoya = Self.isXiaoyaApp(app)
        refreshPermissionStatus()
        if nowXiaoya && isEnabled && (needsHIDOpenRetry || (hasInputMonitoringPermission && hidManager == nil)) {
            startHIDManager()
        }
        guard nowXiaoya != isXiaoyaOSActive else { return }
        isXiaoyaOSActive = nowXiaoya

        if !nowXiaoya && isButtonHeld {
            isButtonHeld = false
            isTopButtonPressed = false
            onButtonCancel?()
        }
        guard isEnabled, let slot = currentActiveSlot() else { return }
        if nowXiaoya {
            needsUndivertOnNextActivity = false
            configureSlotForXiaoyaOS(slot)
        } else {
            needsRedivertOnNextActivity = false
            if let idx = slot.reprogFeatureIndex {
                let ok = setTopButtonDiverted(false, featureIndex: idx, on: slot.device)
                needsUndivertOnNextActivity = !ok
            }
        }
    }

    private func currentActiveSlot() -> POPMouseDeviceSlot? {
        if let id = activeSlotId, let slot = slots[id] {
            return slot
        }
        return slots.values.first(where: { $0.reprogFeatureIndex != nil }) ?? slots.values.first
    }

    // MARK: - IOHIDManager Setup

    private func startHIDManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: Self.logitechVendorID,
            kIOHIDProductIDKey: Self.popMouseProductID
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        Self.registerManagerCallbacks(manager: manager, context: ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let res = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if res != kIOReturnSuccess {
            logger.warning("IOHIDManagerOpen for Logi POP Mouse failed: 0x\(String(UInt32(bitPattern: res), radix: 16), privacy: .public) (grant Input Monitoring in System Settings -> Privacy & Security)")
            IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            if res == kIOReturnNotPermitted {
                needsHIDOpenRetry = true
                hasInputMonitoringPermission = false
                lastErrorMessage = "需授予「输入监控」权限"
            } else {
                lastErrorMessage = "HID 通道打开失败（0x\(String(UInt32(bitPattern: res), radix: 16))）"
            }
            syncPublishedDeviceState()
            return
        }
        needsHIDOpenRetry = false
        lastErrorMessage = nil
        hidManager = manager
        refreshPermissionStatus()
        syncPublishedDeviceState()
        logger.info("Logi POP Mouse HID++ 2.0 PTT monitor started")
    }

    private nonisolated static func registerManagerCallbacks(manager: IOHIDManager, context: UnsafeMutableRawPointer) {
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let monitor = Unmanaged<LogiPopMousePTTMonitor>.fromOpaque(ctx).takeUnretainedValue()
            nonisolated(unsafe) let dev = device
            MainActor.assumeIsolated {
                monitor.handleDeviceMatched(dev)
            }
        }, context)

        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let monitor = Unmanaged<LogiPopMousePTTMonitor>.fromOpaque(ctx).takeUnretainedValue()
            nonisolated(unsafe) let dev = device
            MainActor.assumeIsolated {
                monitor.handleDeviceRemoved(dev)
            }
        }, context)
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        let key = ObjectIdentifier(device)
        if slots[key] != nil { return }
        let slot = POPMouseDeviceSlot(device: device)
        slots[key] = slot

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        Self.registerInputReportCallback(
            device: device,
            buffer: slot.bufferBox.pointer,
            length: slot.bufferBox.capacity,
            context: ctx
        )

        // Probe HID++ 2.0 REPROG_CONTROLS_V4 on each matched interface; whichever responds becomes activeSlotId.
        let ok = queryReprogFeatureIndex(on: device)
        if !ok && isXiaoyaOSActive {
            needsRedivertOnNextActivity = true
        }
        syncPublishedDeviceState()
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        let key = ObjectIdentifier(device)
        guard let removed = slots.removeValue(forKey: key) else { return }
        unregisterInputReport(for: removed)

        if activeSlotId == key {
            if isButtonHeld {
                isButtonHeld = false
                isTopButtonPressed = false
                onButtonCancel?()
            }
            activeSlotId = slots.first(where: { $0.value.reprogFeatureIndex != nil })?.key
            if let fallback = currentActiveSlot(), isXiaoyaOSActive, isEnabled {
                configureSlotForXiaoyaOS(fallback)
            }
        }
        syncPublishedDeviceState()
        logger.info("Logi POP Mouse interface disconnected (remaining=\(self.slots.count, privacy: .public))")
    }

    private nonisolated static func registerInputReportCallback(
        device: IOHIDDevice,
        buffer: UnsafeMutablePointer<UInt8>,
        length: Int,
        context: UnsafeMutableRawPointer
    ) {
        IOHIDDeviceRegisterInputReportCallback(device, buffer, length, { ctx, _, sender, _, _, report, reportLength in
            guard let ctx, reportLength > 0 else { return }
            let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
            let senderDevice: IOHIDDevice? = sender.map { Unmanaged<IOHIDDevice>.fromOpaque($0).takeUnretainedValue() }
            let senderId = senderDevice.map { ObjectIdentifier($0) }
            let monitor = Unmanaged<LogiPopMousePTTMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.handleInputReport(bytes, fromSlotId: senderId)
            }
        }, context)
    }

    private func unregisterInputReport(for slot: POPMouseDeviceSlot) {
        IOHIDDeviceRegisterInputReportCallback(slot.device, slot.bufferBox.pointer, slot.bufferBox.capacity, nil, nil)
    }

    // MARK: - HID++ 2.0 Commands & Event Dispatch

    private func configureSlotForXiaoyaOS(_ slot: POPMouseDeviceSlot) {
        if let idx = slot.reprogFeatureIndex {
            let ok = setTopButtonDiverted(true, featureIndex: idx, on: slot.device)
            needsRedivertOnNextActivity = !ok
        } else {
            let ok = queryReprogFeatureIndex(on: slot.device)
            needsRedivertOnNextActivity = !ok
        }
    }

    @discardableResult
    private func queryReprogFeatureIndex(on device: IOHIDDevice) -> Bool {
        let hi = UInt8((Self.reprogControlsV4FeatureID >> 8) & 0xFF)
        let lo = UInt8(Self.reprogControlsV4FeatureID & 0xFF)
        return sendHIDPP(featureIndex: 0x00, function: 0x00, params: [hi, lo], on: device)
    }

    @discardableResult
    private func setTopButtonDiverted(_ divert: Bool, featureIndex: UInt8, on device: IOHIDDevice) -> Bool {
        let cidHi = UInt8((Self.topCustomButtonCID >> 8) & 0xFF)
        let cidLo = UInt8(Self.topCustomButtonCID & 0xFF)
        let flags: UInt8 = divert ? 0x03 : 0x02
        let ok = sendHIDPP(featureIndex: featureIndex, function: 0x03, params: [cidHi, cidLo, flags], on: device)
        if ok {
            logger.info("Logi POP Mouse top button (0x0108) divert=\(divert, privacy: .public)")
        }
        return ok
    }

    @discardableResult
    private func sendHIDPP(featureIndex: UInt8, function: UInt8, params: [UInt8], on device: IOHIDDevice) -> Bool {
        var report = [UInt8](repeating: 0, count: 20)
        report[0] = Self.hidppLongReportID
        report[1] = Self.bleDeviceIndex
        report[2] = featureIndex
        report[3] = ((function & 0x0F) << 4) | (Self.softwareID & 0x0F)
        for (i, b) in params.prefix(16).enumerated() {
            report[4 + i] = b
        }
        let res = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(Self.hidppLongReportID), report, report.count)
        return res == kIOReturnSuccess
    }

    private func handleInputReport(_ report: [UInt8], fromSlotId slotId: ObjectIdentifier?) {
        let now = ProcessInfo.processInfo.systemUptime
        if (needsRedivertOnNextActivity || needsUndivertOnNextActivity) && (now - lastRetryAt >= 1.0) {
            lastRetryAt = now
            if needsRedivertOnNextActivity, isXiaoyaOSActive, let slot = slotId.flatMap({ slots[$0] }) ?? currentActiveSlot() {
                needsRedivertOnNextActivity = false
                configureSlotForXiaoyaOS(slot)
            } else if needsUndivertOnNextActivity, !isXiaoyaOSActive, let slot = currentActiveSlot(), let idx = slot.reprogFeatureIndex {
                needsUndivertOnNextActivity = !setTopButtonDiverted(false, featureIndex: idx, on: slot.device)
            }
        }

        // 1. Handle IRoot.getFeature(0x1B04) reply and promote this HID++ interface to activeSlotId
        if let discoveredIndex = Self.parseRootFeatureIndex(report: report) {
            let targetSlot = slotId.flatMap { slots[$0] } ?? currentActiveSlot()
            if let targetSlot {
                targetSlot.reprogFeatureIndex = discoveredIndex
                activeSlotId = ObjectIdentifier(targetSlot.device)
                logger.info("Discovered Logi POP Mouse REPROG_CONTROLS_V4 index=0x\(String(discoveredIndex, radix: 16), privacy: .public)")
                if isXiaoyaOSActive && isEnabled {
                    let ok = setTopButtonDiverted(true, featureIndex: discoveredIndex, on: targetSlot.device)
                    needsRedivertOnNextActivity = !ok
                }
                syncPublishedDeviceState()
            }
            return
        }

        // 2. Handle diverted button down/up events
        guard isEnabled,
              let activeSlot = currentActiveSlot(),
              let featIdx = activeSlot.reprogFeatureIndex,
              let pressedCIDs = Self.parseDivertedButtons(report: report, featureIndex: featIdx) else {
            return
        }

        let targetDown = pressedCIDs.contains(Self.topCustomButtonCID)
        if targetDown && !isButtonHeld {
            guard isXiaoyaOSActive else { return }
            isButtonHeld = true
            isTopButtonPressed = true
            lastTestPressedAt = Date()
            onButtonDown?()
        } else if !targetDown && isButtonHeld {
            isButtonHeld = false
            isTopButtonPressed = false
            onButtonUp?()
        }
    }
}
