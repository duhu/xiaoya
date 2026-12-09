import AppKit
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

/// Native Logitech HID++ 2.0 hardware voice-button monitor for **Logi POP Mouse** (`VID 0x046D`, `PID 0xB030`).
///
/// Diverts ONLY the top custom/emoji button behind the scroll wheel (`CID 0x0108`, `REPROG_CONTROLS_V4` `0x1B04`)
/// while a Xiaoya OS application (`XiaoyaLauncher` or `XiaoyaExamCrop`) is active:
/// - Zero third-party software required (no Logi Options+ needed)
/// - Zero interference with other mice (e.g. MX Master 4) or left/right/scroll clicks
/// - Automatically re-applies divert on Bluetooth sleep/wake/reconnect
/// - Cleanly restores factory button behavior when switching away from Xiaoya OS or quitting
@MainActor
final class LogiPopMousePTTMonitor {
    nonisolated static let logitechVendorID: Int = 0x046D
    nonisolated static let popMouseProductID: Int = 0xB030
    nonisolated static let topCustomButtonCID: UInt16 = 0x0108
    nonisolated static let reprogControlsV4FeatureID: UInt16 = 0x1B04

    private nonisolated static let hidppLongReportID: UInt8 = 0x11
    private nonisolated static let bleDeviceIndex: UInt8 = 0xFF
    private nonisolated static let softwareID: UInt8 = 0x0A
    private nonisolated static let examCropBundleId = "cn.pang.xiaoya.exam-crop"

    var onButtonDown: (() -> Void)?
    var onButtonUp: (() -> Void)?
    var onButtonCancel: (() -> Void)?

    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "logi-pop-ptt")
    private var hidManager: IOHIDManager?
    private var activeDevice: IOHIDDevice?
    private let reportBufferBox = HIDReportBufferBox(capacity: 64)
    private var reprogFeatureIndex: UInt8?
    private var isDiverted = false
    private var isButtonHeld = false
    private var isXiaoyaOSActive = false
    private var needsRedivertOnNextActivity = false
    private var needsHIDOpenRetry = false
    private var workspaceObserver: NSObjectProtocol?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        isXiaoyaOSActive = Self.isXiaoyaApp(NSWorkspace.shared.frontmostApplication)
        installWorkspaceActivationObserver()
        startHIDManager()
    }

    func stop() {
        guard started else { return }
        started = false
        if isButtonHeld {
            isButtonHeld = false
            onButtonCancel?()
        }
        if let dev = activeDevice {
            setTopButtonDiverted(false, on: dev)
            unregisterInputReport(on: dev)
        }
        activeDevice = nil
        reprogFeatureIndex = nil
        isDiverted = false
        needsRedivertOnNextActivity = false
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        if let mgr = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    // MARK: - Pure HID++ 2.0 Packet Helpers (Unit-Testable)

    /// Parses `REPROG_CONTROLS_V4` diverted button notifications (`reportID 0x11`, event 0).
    /// Returns the list of currently pressed CIDs if this report is a diverted button event for `featureIndex`.
    nonisolated static func parseDivertedButtons(
        report: [UInt8],
        featureIndex: UInt8
    ) -> [UInt16]? {
        guard report.count >= 6,
              report[0] == hidppLongReportID,
              report[2] == featureIndex,
              (report[3] >> 4) == 0x00 else {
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

    // MARK: - Workspace Activation Sync (Only Divert Inside Xiaoya OS)

    private static func isXiaoyaApp(_ app: NSRunningApplication?) -> Bool {
        guard let bid = app?.bundleIdentifier else { return false }
        return bid == Bundle.main.bundleIdentifier || bid == examCropBundleId
    }

    private func installWorkspaceActivationObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.handleActiveApplicationChanged(app)
            }
        }
    }

    private func handleActiveApplicationChanged(_ app: NSRunningApplication?) {
        let nowXiaoya = Self.isXiaoyaApp(app)
        if nowXiaoya && needsHIDOpenRetry && hidManager == nil {
            startHIDManager()
        }
        guard nowXiaoya != isXiaoyaOSActive else { return }
        isXiaoyaOSActive = nowXiaoya

        if !nowXiaoya && isButtonHeld {
            isButtonHeld = false
            onButtonCancel?()
        }
        guard let dev = activeDevice else { return }
        if nowXiaoya {
            configureDeviceForXiaoyaOS(dev)
        } else {
            setTopButtonDiverted(false, on: dev)
        }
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
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            if res == kIOReturnNotPermitted {
                needsHIDOpenRetry = true
            }
            return
        }
        needsHIDOpenRetry = false
        hidManager = manager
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
        if let prev = activeDevice, prev != device {
            unregisterInputReport(on: prev)
        }
        activeDevice = device
        reprogFeatureIndex = nil
        isDiverted = false
        needsRedivertOnNextActivity = false

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        Self.registerInputReportCallback(
            device: device,
            buffer: reportBufferBox.pointer,
            length: reportBufferBox.capacity,
            context: ctx
        )

        if isXiaoyaOSActive {
            configureDeviceForXiaoyaOS(device)
        } else {
            // Query feature index proactively so switching into Xiaoya OS diverts with zero latency.
            queryReprogFeatureIndex(on: device)
        }
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        guard activeDevice == device else { return }
        if isButtonHeld {
            isButtonHeld = false
            onButtonCancel?()
        }
        unregisterInputReport(on: device)
        activeDevice = nil
        reprogFeatureIndex = nil
        isDiverted = false
        needsRedivertOnNextActivity = false
        logger.info("Logi POP Mouse disconnected")
    }

    private nonisolated static func registerInputReportCallback(
        device: IOHIDDevice,
        buffer: UnsafeMutablePointer<UInt8>,
        length: Int,
        context: UnsafeMutableRawPointer
    ) {
        IOHIDDeviceRegisterInputReportCallback(device, buffer, length, { ctx, _, _, _, _, report, reportLength in
            guard let ctx, reportLength > 0 else { return }
            let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
            let monitor = Unmanaged<LogiPopMousePTTMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.handleInputReport(bytes)
            }
        }, context)
    }

    private func unregisterInputReport(on device: IOHIDDevice) {
        IOHIDDeviceRegisterInputReportCallback(device, reportBufferBox.pointer, reportBufferBox.capacity, nil, nil)
    }

    // MARK: - HID++ 2.0 Commands & Event Dispatch

    private func configureDeviceForXiaoyaOS(_ device: IOHIDDevice) {
        if let idx = reprogFeatureIndex {
            let ok = setTopButtonDiverted(true, featureIndex: idx, on: device)
            needsRedivertOnNextActivity = !ok
        } else {
            let ok = queryReprogFeatureIndex(on: device)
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
    private func setTopButtonDiverted(_ divert: Bool, on device: IOHIDDevice) -> Bool {
        guard let idx = reprogFeatureIndex else { return false }
        return setTopButtonDiverted(divert, featureIndex: idx, on: device)
    }

    @discardableResult
    private func setTopButtonDiverted(_ divert: Bool, featureIndex: UInt8, on device: IOHIDDevice) -> Bool {
        let cidHi = UInt8((Self.topCustomButtonCID >> 8) & 0xFF)
        let cidLo = UInt8(Self.topCustomButtonCID & 0xFF)
        // REPROG_CONTROLS_V4.setCidReporting (func 3):
        // bit 0 = divert (1 = divert to HID++ events, 0 = factory default)
        // bit 1 = dvalid (1 = apply bit 0)
        let flags: UInt8 = divert ? 0x03 : 0x02
        let ok = sendHIDPP(featureIndex: featureIndex, function: 0x03, params: [cidHi, cidLo, flags], on: device)
        if ok {
            isDiverted = divert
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

    private func handleInputReport(_ report: [UInt8]) {
        // Retry divert automatically when the BLE mouse wakes up from sleep and emits its first report.
        if needsRedivertOnNextActivity, isXiaoyaOSActive, let dev = activeDevice {
            needsRedivertOnNextActivity = false
            configureDeviceForXiaoyaOS(dev)
        }

        // 1. Handle IRoot.getFeature(0x1B04) reply
        if let discoveredIndex = Self.parseRootFeatureIndex(report: report) {
            reprogFeatureIndex = discoveredIndex
            logger.info("Discovered Logi POP Mouse REPROG_CONTROLS_V4 index=0x\(String(discoveredIndex, radix: 16), privacy: .public)")
            if isXiaoyaOSActive, let dev = activeDevice {
                _ = setTopButtonDiverted(true, featureIndex: discoveredIndex, on: dev)
            }
            return
        }

        // 2. Handle diverted button down/up events
        guard let featIdx = reprogFeatureIndex,
              let pressedCIDs = Self.parseDivertedButtons(report: report, featureIndex: featIdx) else {
            return
        }

        let targetDown = pressedCIDs.contains(Self.topCustomButtonCID)
        if targetDown && !isButtonHeld {
            guard isXiaoyaOSActive else { return }
            isButtonHeld = true
            onButtonDown?()
        } else if !targetDown && isButtonHeld {
            isButtonHeld = false
            onButtonUp?()
        }
    }
}
