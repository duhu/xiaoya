import Foundation

public extension Notification.Name {
    /// Posted by the helper app delegate when macOS delivers external image file URLs (e.g. from host Cast handoff).
    static let examCropDidReceiveExternalFiles = Notification.Name("cn.pang.xiaoya.exam-crop.didReceiveExternalFiles")
    static let examCropOwnerDidExit = Notification.Name("cn.pang.xiaoya.exam-crop.ownerDidExit")
}

/// Buffers incoming external file URLs so cold-launch `application(_:open:)` calls before SwiftUI subscribes are never lost.
@MainActor
public final class ExamExternalFileInbox {
    public static let shared = ExamExternalFileInbox()
    private var pending: [URL] = []

    public func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pending.append(contentsOf: urls)
        NotificationCenter.default.post(name: .examCropDidReceiveExternalFiles, object: nil)
    }

    public func drain() -> [URL] {
        let items = pending
        pending.removeAll()
        return items
    }
}
