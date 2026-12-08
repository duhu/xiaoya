import AppKit
import Foundation

// MARK: - XiaoyaCast Core Contracts (Independent Casting Module)

/// 支持的投屏输入源类型（遵循开闭原则，后续可直接插拔 UVC 采集棒或 WebRTC 伴侣端）。
enum CastSourceKind: String, CaseIterable, Identifiable, Sendable {
    case airPlay = "airplay"
    case androidLAN = "android-lan"
    case adbScrcpy = "adb-scrcpy"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .airPlay: return "iPad / iPhone"
        case .androidLAN: return "Android 扫码投屏"
        case .adbScrcpy: return "Android 无线镜像"
        }
    }

    var subtitle: String {
        switch self {
        case .airPlay: return "AirPlay 屏幕镜像（免装 App）"
        case .androidLAN: return "局域网扫码秒传画面与作业"
        case .adbScrcpy: return "60fps 整屏镜像与鼠标反控"
        }
    }

    var systemImage: String {
        switch self {
        case .airPlay: return "airplayvideo"
        case .androidLAN: return "qrcode.viewfinder"
        case .adbScrcpy: return "iphone.gen2.radiowaves.left.and.right"
        }
    }
}

/// 外部引擎可用性检测结果。
struct CastEngineAvailability: Equatable, Sendable {
    let isInstalled: Bool
    let binaryPath: String?
    let installCommand: String?
    let summary: String
}

/// 当前正在投屏的会话信息。
struct CastActiveStream: Equatable, Sendable {
    let source: CastSourceKind
    let deviceName: String
    let startedAt: Date
    var resolutionText: String?
    var fps: Int?
}

/// 投屏接收器统一状态机。
enum CastSessionState: Equatable, Sendable {
    case idle
    case listening(endpointHint: String)
    case connecting(deviceName: String)
    case recovering(attempt: Int, maxAttempts: Int)
    case streaming(CastActiveStream)
    case error(String)

    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }

    var isListeningOrActive: Bool {
        switch self {
        case .listening, .connecting, .recovering, .streaming:
            return true
        case .idle, .error:
            return false
        }
    }

    var statusLabel: String {
        switch self {
        case .idle:
            return "未启动"
        case let .listening(hint):
            return "等待连接 · \(hint)"
        case let .connecting(name):
            return "正在连接 \(name)…"
        case let .recovering(attempt, maxAttempts):
            return "正在恢复广播（第 \(attempt)/\(maxAttempts) 次）"
        case let .streaming(stream):
            return "已连接 · \(stream.deviceName)"
        case let .error(msg):
            return msg
        }
    }
}

/// 画面缩放模式。
enum CastAspectMode: String, CaseIterable, Sendable {
    case fit
    case fill

    var title: String {
        self == .fit ? "完整适应" : "铺满窗口"
    }

    var symbol: String {
        self == .fit ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward"
    }
}

/// 协议提供者统一抽象，便于每个投屏协议以独立插件形式演进。
@MainActor
protocol CastProviderProtocol: AnyObject {
    var kind: CastSourceKind { get }
    func checkAvailability() -> CastEngineAvailability
    func startListening()
    func stopListening()
}
