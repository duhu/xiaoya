import Foundation

// MARK: - Shared Microphone Capture Mutex (Prevents Hanzi & Dabing Subprocess Contention)

enum XiaoyaAudioCaptureOwner: String, Equatable, Sendable {
    case hanzi
    case dabing
    case chineseStudy
    case englishStudy
    case englishWord
    case homework
}

@MainActor
final class XiaoyaAudioCaptureCoordinator {
    static let shared = XiaoyaAudioCaptureCoordinator()

    private(set) var activeOwner: XiaoyaAudioCaptureOwner?
    private var activeToken: UUID?

    private init() {}

    func acquire(owner: XiaoyaAudioCaptureOwner) -> UUID? {
        guard activeOwner == nil else { return nil }
        let token = UUID()
        activeOwner = owner
        activeToken = token
        return token
    }

    func release(token: UUID?) {
        guard let token, token == activeToken else { return }
        activeOwner = nil
        activeToken = nil
    }

    func isOccupied(by otherThan: XiaoyaAudioCaptureOwner) -> Bool {
        guard let activeOwner else { return false }
        return activeOwner != otherThan
    }
}
